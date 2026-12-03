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
# CHECK_LOGS: another folder for the logs, for tools/check-flow.sh's run of the gate itself.
logs=${CHECK_LOGS:-/tmp/HQ-check}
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
  if [[ $skip == *",$name,"* ]]; then print "SKIP  $name" >| $logs/$name.result; return 0; fi
  # CHECK_FAIL=snap: that step fails at once, for tools/check-flow.sh.
  [[ ",${CHECK_FAIL:-}," == *",$name,"* ]] && set -- false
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
# The steps started, not the sampler: with none, a bare `wait` would wait for the sampler for ever (T-1042).
collect() { (( ${#running} )) && wait $running; running=() }
verdict() { [[ -f $logs/$1.result ]] && grep -q "^PASS\|^SKIP" $logs/$1.result }
# The checks a step's log names as failed, a line each: "FAIL name: detail" up to its first ": ", a snapshot's page, a test
# copy that ended early. Nothing for a step whose log names none (a lint, the build).
failed_in() {
  case $1 in
    uitest|selftest|perf)
      grep -h "^FAIL " $logs/$1.log 2>/dev/null | grep -v "^FAIL perf: over budget" | sed -E 's/^FAIL //; s/: .*//'
      grep -h -E "^UITEST .* ended without" $logs/$1.log 2>/dev/null | sed -E 's/^UITEST [^ ]+ /a UI test copy /' ;;
    snap)
      sed -nE 's/^SNAPSHOT FAIL [^ ]*\/([^/ ]+\.png): .*/snapshot \1/p; s/^SNAPSHOT FAIL (pass [^ ]+ ended without its last line).*/snapshot \1/p' $logs/snap.log 2>/dev/null ;;
  esac
  return 0
}
# Each full run's failures, for the tally at the end.
failures=$HOME/Library/Developer/HQ/gate-failures.tsv

cd $here
build=(./build.sh --dev)
[[ $mode == fast ]] && build+=(--debug)
# The tree as built and checked: the stamp is for it, not for an edit made during the run.
tools/stamp.sh hash >| $logs/hash
step build $build
step unit nice -n 10 swift test --package-path HQKit --scratch-path ~/Library/Developer/HQ/kit-build
step grid-lint tools/grid-lint.sh
step perf-lint tools/perf-lint.sh
step io-lint tools/io-lint.sh
step code-lint tools/code-lint.sh
step flow tools/check-flow.sh
collect
if ! verdict build; then
  cat $logs/build.result; tail -20 $logs/build.log; exit 1
fi
# docs-lint reads `hq help` from the test copy the build just installed.
step docs-lint tools/docs-lint.sh
step selftest tools/selftest.sh
# Beside the self-test and the snapshots, the UI test's timing budgets get half again (UITEST_BESIDE).
step uitest env UITEST_BESIDE=1 tools/uitest.sh
step snap env SNAP_ORDER=1 tools/snap.sh
# The perf budgets measure the CPU of a test copy at rest: its own, so the runs beside it change it little.
[[ $mode == release ]] && step perf tools/perf.sh --check
collect
# The layout of this run's snapshots, in SNAP_DIR: skipped with them, never judged on an older run's.
[[ $skip == *",snap,"* ]] && skip+="layout,"
verdict snap && step layout zsh -c 'swift tools/check-layout.swift ${SNAP_DIR:-/tmp/HQ-shots}/*-layout.json'
collect

# A line in outline.log is a defect found at run time, from any test copy: it fails the run. A check that makes one on purpose
# names it in AppLog.expected, and it prints as "expected log".
repairs=$(grep -h "^  log outline.log: " $logs/uitest.log $logs/snap.log $logs/selftest.log 2>/dev/null | sed 's/^  log outline.log: //' | sort | uniq -c | sort -rn)

failed=0
# What failed, by name, for the tally: a step, or each check its log names (`failed_in`).
typeset -a tally
for name in $order; do
  cat $logs/$name.result
  grep -q "^FAIL" $logs/$name.result || continue
  failed=1
  named=(${(f)"$(failed_in $name)"})
  if (( ${#named} )); then tally+=($named); else tally+=("step $name"); fi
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
  else print "FAIL  time: $(( SECONDS - started ))s, over the ${budget}s budget ($load)"; failed=1; tally+=(time); fi
fi
# The run's own CPU (T-1037): its children's, from this shell's rusage, and its test copies' last sampled times. Over a
# quarter of the cores on average, it warns.
times >| $logs/times
own=$(tail -1 $logs/times | awk '{ for (i = 1; i <= 2; i++) { split($i, t, "m"); sub(/s$/, "", t[2]); s += t[1] * 60 + t[2] } print s }')
copies=$(awk '{ n = split($2, t, ":"); s = n == 3 ? t[1] * 3600 + t[2] * 60 + t[3] : t[1] * 60 + t[2]; if (s > m[$1]) m[$1] = s }
  END { for (p in m) sum += m[p]; print sum + 0 }' $logs/copies 2>/dev/null || print 0)
elapsed=$(( SECONDS - started ))
used=$(( (own + copies) / (elapsed > 0 ? elapsed : 1.0) ))
(( used > cores / 4.0 )) && printf 'WARN  cpu: %.1f of %d cores on average (%.0f CPU-s in %ds), over a quarter of them\n' $used $cores $(( own + copies )) $elapsed
# The build's compiler warnings fail the run, each once by its file and line (not their source excerpts, nor build.sh's own).
warnings=$(sed $'s/\e\\[[0-9;]*m//g' $logs/build.log 2>/dev/null | grep -E "^/.*: warning:" | sort -u)
[[ -n $warnings ]] && { print "FAIL  warnings: $(print -r -- $warnings | wc -l | tr -d ' ') in the build ($logs/build.log):"; print -r -- $warnings | head -8 | sed 's/^/        /'; failed=1; tally+=("build warnings") }
[[ -n $repairs ]] && { print "FAIL  the outline found $(print -r -- $repairs | awk '{n+=$1} END {print n}') defects at run time (outline.log):"; print -r -- $repairs | head -8 | sed 's/^/        /'; failed=1; tally+=("outline.log defects") }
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
  # The tally (T-993): a line per full run with what failed in it; a check that failed in two of the last 20 is named,
  # the day a flake starts. Its digits don't count: a budget or a task's key in a name stays the same check.
  tab=$'\t'
  [[ -f $failures ]] || print -r -- "date${tab}commit${tab}mode${tab}failed, one a column" >| $failures
  row="$(date '+%Y-%m-%d %H:%M')$tab$(git rev-parse --short HEAD)$(git diff --quiet HEAD 2>/dev/null || print +)$tab$mode"
  for check in ${(u)tally}; do row+="$tab$check"; done
  print -r -- $row >> $failures
  runs=$(( $(wc -l < $failures) - 1 ))
  (( runs > 20 )) && runs=20
  tail -n $runs $failures | awk -F'\t' '
    { for (i = 4; i <= NF; i++) { k = $i; gsub(/[0-9]+/, "#", k); if (!((NR, k) in seen)) { seen[NR, k] = 1; n[k]++; last[k] = $i } } }
    END { for (k in n) if (n[k] > 1) printf "%d\t%s\n", n[k], last[k] }' | sort -rn | while IFS=$tab read -r count check; do
    print -r -- "WARN  flaky: \"$check\" failed in $count of the last $runs full runs ($failures)"
  done
fi
grep -h "^WARN  shard " $logs/uitest.log 2>/dev/null
grep -h "^WARN  locked" $logs/snap.log 2>/dev/null
# Every tool quits its test copy, even on a failure: one still running is a leak to fix (T-715). A hook a test left waiting
# goes a moment after its copy: what still runs 2 s later is named, with its parent, age and command.
left=(${(f)"$(pgrep -f $copy 2>/dev/null)"})
if (( ${#left} )); then
  sleep 2
  now=(${(f)"$(pgrep -f $copy 2>/dev/null)"})
  left=(${left:*now})
  (( ${#left} )) && { print "WARN  test processes still run 2 s after the checks (${#left}):"
    ps -o pid=,ppid=,etime=,command= -p ${(j:,:)left} | awk '{ printf "        pid %s, parent %s, running %s: ", $1, $2, $3; $1 = $2 = $3 = ""; sub(/^ +/, ""); print substr($0, 1, 160) }' }
fi
# The time budget starts once the lock is held: a wait for other runs isn't the gate's.
print "TOTAL $(( SECONDS - started ))s ($mode), $(printf '%.1f' $used) cores$( (( waited )) && print -n ", after ${waited}s waiting for the test lock")"

if (( ! failed )) && [[ $mode == release ]]; then
  tools/stamp.sh write $(<$logs/hash)
  print "STAMP the release gate passed: ./build.sh may install this tree"
fi
exit $failed
