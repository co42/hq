#!/bin/zsh
# Every check, in one run, beside your own HQ: the test copy's build, unit tests, lints, self-test, UI test, snapshots
# and their layout, side by side where they can be. Each step's output goes to /tmp/HQ-check/<step>.log.
# Usage: tools/check.sh                 everything, on the release build HQ ships: 2 minutes at most, or it fails
#        tools/check.sh --fast          the same on a debug build: seconds to build after an edit, while working
#        tools/check.sh --release       everything, the perf budgets, then the stamp ./build.sh asks for
#        CHECK_SKIP=uitest,snap tools/check.sh
#        UITEST_ONLY=outlineKeys APP_SNAPSHOT_PAGES=cockpit tools/check.sh --fast
# A failed build stops the run; any other failure is reported and the run goes on. Exit code 1 when any failed.
set -u
# Background jobs at full priority: zsh nices them, and macOS then keeps them on the efficiency cores.
setopt no_bg_nice
here=${0:A:h:h}
logs=/tmp/HQ-check
# The machine to itself: it waits for the test runs and builds going on, and they wait for it (tools/lock.zsh).
source $here/tools/lock.zsh
asked=$SECONDS
test_lock exclusive "tools/check.sh${*:+ $*}"
waited=$(( SECONDS - asked ))
rm -rf $logs && mkdir -p $logs
touch $logs/started
skip=",${CHECK_SKIP:-},"
mode=default
[[ " $* " == *" --fast "* ]] && mode=fast
[[ " $* " == *" --release "* ]] && mode=release
typeset -a order running
started=$SECONDS
# What else runs: every 2 s, the CPU of the processes outside this run's own, in cores; it excuses a slow run (T-993).
# Its own are its children and its test copies, which `open` starts under launchd.
copy="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ"
( while true; do
    ps -A -o pid=,ppid=,%cpu=,comm= | awk -v root=$$ -v copy=$copy '{ parent[$1] = $2; cpu[$1] = $3
        name = $0; sub(/^ *[0-9]+ +[0-9]+ +[0-9.]+ /, "", name); if (name == copy) mine[$1] = 1 }
      END { for (p in cpu) { q = p; while (q > 1 && q != root) q = parent[q]; if (q != root && !mine[p]) sum += cpu[p] } printf "%.2f\n", sum / 100 }'
    sleep 2
  done >| $logs/outside ) &
sampler=$!
trap 'kill $sampler 2>/dev/null' EXIT

# A step runs in the background; its verdict lands in <step>.result. `collect` waits for them, in the order started.
step() {
  local name=$1; shift
  order+=($name)
  if [[ $skip == *",$name,"* ]]; then print "SKIP  $name" >| $logs/$name.result; return 0; fi
  {
    local start=$SECONDS
    if "$@" >| $logs/$name.log 2>&1; then
      print "PASS  $name ($(( SECONDS - start ))s)" >| $logs/$name.result
    else
      print "FAIL  $name ($(( SECONDS - start ))s): $logs/$name.log" >| $logs/$name.result
    fi
  } &
  running+=($!)
}
# The steps started, not the sampler.
collect() { wait $running; running=() }
verdict() { [[ -f $logs/$1.result ]] && grep -q "^PASS\|^SKIP" $logs/$1.result }

cd $here
build=(./build.sh --dev)
[[ $mode == fast ]] && build+=(--debug)
step build $build
step unit swift test --package-path HQKit --scratch-path ~/Library/Developer/HQ/kit-build
step grid-lint tools/grid-lint.sh
step perf-lint tools/perf-lint.sh
step io-lint tools/io-lint.sh
step code-lint tools/code-lint.sh
collect
if ! verdict build; then
  cat $logs/build.result; tail -20 $logs/build.log; exit 1
fi
# docs-lint reads `hq help` from the test copy the build just installed.
step docs-lint tools/docs-lint.sh
step selftest tools/selftest.sh
# Beside the self-test and the snapshots, the UI test's timing budgets get half again (UITEST_BESIDE).
step uitest env UITEST_BESIDE=1 tools/uitest.sh
step snap tools/snap.sh
# The perf budgets measure the CPU of a test copy at rest: its own, so the runs beside it change it little.
[[ $mode == release ]] && step perf tools/perf.sh --check
collect
verdict snap && step layout zsh -c 'swift tools/check-layout.swift /tmp/HQ-shots/*-layout.json'
collect

# A line in outline.log is a defect found at run time, from any test copy: it fails the run. A check that makes one on purpose
# names it in AppLog.expected, and it prints as "expected log".
repairs=$(grep -h "^  log outline.log: " $logs/uitest.log $logs/snap.log $logs/selftest.log 2>/dev/null | sed 's/^  log outline.log: //' | sort | uniq -c | sort -rn)

failed=0
for name in $order; do
  cat $logs/$name.result
  grep -q "^FAIL" $logs/$name.result && failed=1
done
# Every run, build included, takes 2 minutes at most: a slower one fails, and the step times above say which grew. With a
# quarter of the cores busy outside it, on average, the machine was lent elsewhere: a warning that says so.
budget=120
kill $sampler 2>/dev/null
busy=$(awk '{ s += $1; n++ } END { printf "%.1f", n ? s / n : 0 }' $logs/outside)
cores=$(sysctl -n hw.ncpu)
if (( SECONDS - started > budget )); then
  load="$busy of $cores cores busy outside the run on average, load average $(sysctl -n vm.loadavg | awk '{print $2}')"
  if (( busy >= cores / 4.0 )); then print "WARN  time: $(( SECONDS - started ))s, over the ${budget}s budget, with $load"
  else print "FAIL  time: $(( SECONDS - started ))s, over the ${budget}s budget ($load)"; failed=1; fi
fi
# The build's compiler warnings fail the run, each once by its file and line (not their source excerpts, nor build.sh's own).
warnings=$(sed $'s/\e\\[[0-9;]*m//g' $logs/build.log | grep -E "^/.*: warning:" | sort -u)
[[ -n $warnings ]] && { print "FAIL  warnings: $(print -r -- $warnings | wc -l | tr -d ' ') in the build ($logs/build.log):"; print -r -- $warnings | head -8 | sed 's/^/        /'; failed=1 }
[[ -n $repairs ]] && { print "FAIL  the outline found $(print -r -- $repairs | awk '{n+=$1} END {print n}') defects at run time (outline.log):"; print -r -- $repairs | head -8 | sed 's/^/        /'; failed=1 }
for log in uitest selftest snap; do grep -h -E "^(UITEST|SELFTEST|SNAPSHOT) (PASS|FAIL|[0-9]+ images)" $logs/$log.log 2>/dev/null | tail -1; done
# Every failed check by name, and what a test copy that crashed left.
grep -h -E "^(FAIL|SNAPSHOT FAIL|UITEST .* ended without)" $logs/uitest.log $logs/selftest.log $logs/snap.log 2>/dev/null | head -30 | sed 's/^/  /'
tools/crash.sh $logs/started
# The design skills CLAUDE.md and DESIGN.md §17 rely on, installed for this checkout (they once stayed with an old path).
jq -e --arg path "$here" '(.plugins["bama@bama"] // []) | any(.projectPath == $path or .scope == "user")' ~/.claude/plugins/installed_plugins.json >/dev/null 2>&1 \
  || print "WARN  bama's skills aren't installed for $here: claude plugin install bama@bama --scope local"
# Checks don't vanish unseen: a full run lists those the last green full run had and this one hasn't.
names=$HOME/Library/Developer/HQ/check-names
if [[ -z ${UITEST_ONLY:-}${APP_SNAPSHOT_PAGES:-} && $skip == ",," ]]; then
  grep -h -E "^(PASS|FAIL|SKIP) " $logs/uitest.log $logs/selftest.log 2>/dev/null | sed -E 's/^(PASS|FAIL|SKIP) //; s/: .*//; s/ \([0-9]+\)$//' | sort -u >| $logs/names
  if [[ -f $names ]]; then
    gone=$(comm -23 $names $logs/names)
    [[ -n $gone ]] && { print "WARN  $(print -r -- $gone | wc -l | tr -d ' ') checks of the last green run are gone:"; print -r -- $gone | head -10 | sed 's/^/        /' }
  fi
  (( failed )) || cp $logs/names $names
  # Each group's time, for uitest.sh to pack its shards: kept from any run whose UI test passed, a slow one too.
  verdict uitest && grep -h "^GROUP " $logs/uitest.log | awk '{ sub(/s,$/, "", $3); print $2, $3 }' >| $HOME/Library/Developer/HQ/uitest-times
fi
grep -h "^WARN  shard " $logs/uitest.log 2>/dev/null
# Every tool quits its test copy, even on a failure: one still running is a leak to fix (T-715).
left=(${(f)"$(pgrep -f "${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ" 2>/dev/null)"})
(( ${#left} )) && print "WARN  ${#left} test copies still run after the checks: pid ${left[*]}"
# The time budget starts once the lock is held: a wait for other runs isn't the gate's.
print "TOTAL $(( SECONDS - started ))s ($mode)$( (( waited )) && print -n ", after ${waited}s waiting for the test lock")"

if (( ! failed )) && [[ $mode == release ]]; then
  tools/stamp.sh write
  print "STAMP the release gate passed: ./build.sh may install this tree"
fi
exit $failed
