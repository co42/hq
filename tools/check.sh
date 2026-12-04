#!/bin/zsh
# Every check, in one run, beside your own HQ: the test copy's build, unit tests, lints, self-test, UI test, snapshots
# and their layout, side by side where they can be. Each step's output goes to /tmp/HQ-check/<step>.log, a test tool's
# results to <step>.tsv; tools/gate-report.sh reads that folder for the summary.
# Usage: tools/check.sh                 everything, on the release build HQ ships: 2 minutes at most, or it fails
#        tools/check.sh --fast          the same on a debug build: seconds to build after an edit, while working
#        tools/check.sh --release       everything, the perf budgets, then the stamp ./build.sh asks for
#        UITEST_ONLY=outlineKeys APP_SNAPSHOT_PAGES=cockpit tools/check.sh --fast
# A failed build stops the run; any other failure is reported and the run goes on. Exit code 1 when any failed.
set -u
# Background jobs at full priority: zsh nices them, and macOS then keeps them on the efficiency cores.
setopt no_bg_nice
here=${0:A:h:h}
logs=/tmp/HQ-check
# The machine to itself: it waits for the test runs and builds going on, and they wait for it (tools/lock.zsh).
source $here/tools/lib.zsh
asked=$SECONDS
test_lock exclusive "tools/check.sh${*:+ $*}"
waited=$(( SECONDS - asked ))
rm -rf $logs && mkdir -p $logs
touch $logs/started
mode=default
[[ " $* " == *" --fast "* ]] && mode=fast
[[ " $* " == *" --release "* ]] && mode=release
typeset -a order running
started=$SECONDS
# What else runs: every 2 s, the CPU of the processes outside this run's own, in cores; it excuses a slow run (T-993).
# Its own are its children and its test copies, which `open` starts under launchd. The path goes in the environment: on
# awk's command line, the leftover check below would find it.
copy="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ"
# The test copies `open` starts aren't this run's children: their CPU time so far goes to `copies`, for the run's own CPU.
( while true; do
    ps -A -o pid=,ppid=,%cpu=,time=,comm= | COPY=$copy COPIES=$logs/copies awk -v root=$$ '{ parent[$1] = $2; cpu[$1] = $3; time[$1] = $4
        name = $0; sub(/^ *[0-9]+ +[0-9]+ +[0-9.]+ +[0-9:.]+ /, "", name); if (name == ENVIRON["COPY"]) mine[$1] = 1 }
      END { for (p in cpu) { q = p; while (q > 1 && q != root) q = parent[q]
              if (q != root && !mine[p]) sum += cpu[p]
              if (q != root && mine[p]) print p, time[p] >> ENVIRON["COPIES"] }
            printf "%.2f\n", sum / 100 }'
    sleep 2
  done >| $logs/outside ) &
sampler=$!
trap 'kill $sampler 2>/dev/null' EXIT

# A step runs in the background; its verdict lands in <step>.result. `collect` waits for them, in the order started.
step() {
  local name=$1; shift
  order+=($name)
  {
    local start=$SECONDS
    # A tool that runs test copies gathers their results into HQ_RESULTS.
    if HQ_RESULTS=$logs/$name.tsv "$@" >| $logs/$name.log 2>&1; then
      print "PASS  $name ($(( SECONDS - start ))s)" >| $logs/$name.result
    else
      print "FAIL  $name ($(( SECONDS - start ))s): $logs/$name.log" >| $logs/$name.result
    fi
  } &
  running+=($!)
}
# The steps started, not the sampler: with none, a bare `wait` would wait for the sampler for ever (T-1042).
collect() { (( ${#running} )) && wait $running; running=() }
verdict() { grep -q "^PASS" $logs/$1.result 2>/dev/null }

cd $here
build=(./build.sh --dev)
[[ $mode == fast ]] && build+=(--debug)
# The tree as built and checked: the stamp is for it, not for an edit made during the run.
tools/stamp.sh hash >| $logs/hash
# An incremental build leaves a file that only names a type on its old layout when one of its stored members or cases
# comes or goes (T-1079). Such a change since the sources of the gate's last build, or no record of them, builds the app's
# module from scratch: its objects go, and the run says why.
scratch=${HQ_BUILD_DIR:-$HOME/Library/Developer/HQ/$( [[ $mode == fast ]] && print build || print gate-build )}
objects=$scratch/arm64-apple-macosx/$( [[ $mode == fast ]] && print debug || print release )
built=$scratch/gate-sources
cp -cR Sources $logs/sources
if [[ -d $built ]]; then changed=(${(f)"$(tools/stored-changed.pl $built $logs/sources)"}); else changed=("no record of the sources it last built"); fi
if (( ${#changed} )); then
  print "CLEAN build of the app's module, since its last build: ${(j:, :)changed[1,6]}$( (( ${#changed} > 6 )) && print -n ", and $(( ${#changed} - 6 )) more")"
  rm -f $objects/HQ{Core,Testing}.build/*.o(N)
fi
step build $build
step unit nice -n 10 swift test --package-path HQKit --scratch-path ~/Library/Developer/HQ/kit-build
step lint tools/lint.pl
collect
if ! verdict build; then
  cat $logs/build.result; tail -20 $logs/build.log; exit 1
fi
# The sources this build compiled, for the next run to compare.
rm -rf $built && cp -cR $logs/sources $built
# docs-lint reads `hq help` from the test copy the build just installed.
step docs-lint tools/docs-lint.sh
step selftest tools/selftest.sh
# Its shards side by side, beside the self-test and the snapshots: their waits and clock bounds get half again (uitest.sh).
step uitest tools/uitest.sh
# The order pass (each page after the page before it, in one pass) at release only; every run checks each page's leaks.
step snap env SNAP_ORDER=$( [[ $mode == release ]] && print 1 ) tools/snap.sh
# The perf budgets measure the CPU of a test copy at rest: its own, so the runs beside it change it little.
[[ $mode == release ]] && step perf tools/perf.sh --check
collect
# The layout of this run's snapshots, in SNAP_DIR: never judged on an older run's.
verdict snap && step layout zsh -c 'tools/shots.sh layout ${SNAP_DIR:-/tmp/HQ-shots}/*-layout.json'
collect

# The summary is tools/gate-report.sh's, from this folder: how the run went, then each step's own files.
kill $sampler 2>/dev/null
times >| $logs/times
print -l $order >| $logs/order
full=0
[[ -z ${UITEST_ONLY:-}${APP_SNAPSHOT_PAGES:-} ]] && full=1
print -l "mode=$mode" "elapsed=$(( SECONDS - started ))" "waited=$waited" "full=$full" "copy=${(q)copy}" >| $logs/run
tools/gate-report.sh $logs
failed=$?

if (( ! failed )) && [[ $mode == release ]]; then
  tools/stamp.sh write $(<$logs/hash)
  print "STAMP the release gate passed: ./build.sh may install this tree"
fi
exit $failed
