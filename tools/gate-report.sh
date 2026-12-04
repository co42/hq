#!/bin/zsh
# The gate's summary, from what tools/check.sh left in its logs folder: each step's verdict, the time and CPU the run took,
# the build's warnings, the test copies' results (every failed check by name, the defects the outline logged, how many
# checks judged), crash reports, the checks gone since the last green run, the flakes, the test processes left over.
# Usage: tools/gate-report.sh <logs>     exit code 1 when anything failed
# <logs>/run says how the gate ran (mode, elapsed, waited, full, copy); a full run also keeps the check names, the UI
# test's group times and the tally of failures in ~/Library/Developer/HQ.
set -u
here=${0:A:h:h}
source $here/tools/lib.zsh
logs=$1
mode=default elapsed=0 waited=0 full=0 copy=""
source $logs/run
failed=0
typeset -a tally
# Results of the tools that run test copies, each from its HQ_RESULTS file.
tests=(selftest uitest snap perf)
typeset -A label=(selftest SELFTEST uitest UITEST snap SNAPSHOT perf PERF)

# Each step's verdict, in the order started; what failed, by name, for the tally: each check its results name, else the step.
for name in ${(f)"$(<$logs/order)"}; do
  cat $logs/$name.result
  grep -q "^FAIL" $logs/$name.result || continue
  failed=1
  named=(${(f)"$(awk -F'\t' '$1 == "FAIL" { print $2 }' $logs/$name.tsv(N) /dev/null | sort -u)"})
  if (( ${#named} )); then tally+=($named); else tally+=("step $name"); fi
done

# Every run, build included, takes 2 minutes at most: a slower one fails, and the step times above say which grew. With a
# quarter of the cores busy outside it, on average, the machine was lent elsewhere: a warning that says so.
budget=120
busy=$(awk '{ s += $1; n++ } END { printf "%.1f", n ? s / n : 0 }' $logs/outside(N) /dev/null)
cores=$(sysctl -n hw.ncpu)
if (( elapsed > budget )); then
  load="$busy of $cores cores busy outside the run on average, load average $(sysctl -n vm.loadavg | awk '{print $2}')"
  if (( busy >= cores / 4.0 )); then print "WARN  time: ${elapsed}s, over the ${budget}s budget, with $load"
  else print "FAIL  time: ${elapsed}s, over the ${budget}s budget ($load)"; failed=1; tally+=(time); fi
fi
# The run's own CPU (T-1037): its children's, from check.sh's rusage (`times`), and its test copies' last sampled times.
# Over a quarter of the cores on average, it warns.
own=$(tail -1 $logs/times 2>/dev/null | awk '{ for (i = 1; i <= 2; i++) { split($i, t, "m"); sub(/s$/, "", t[2]); s += t[1] * 60 + t[2] } print s + 0 }')
copies=$(awk '{ n = split($2, t, ":"); s = n == 3 ? t[1] * 3600 + t[2] * 60 + t[3] : t[1] * 60 + t[2]; if (s > m[$1]) m[$1] = s }
  END { for (p in m) sum += m[p]; print sum + 0 }' $logs/copies(N) /dev/null)
used=$(( (${own:-0} + copies) / (elapsed > 0 ? elapsed : 1.0) ))
(( used > cores / 4.0 )) && printf 'WARN  cpu: %.1f of %d cores on average (%.0f CPU-s in %ds), over a quarter of them\n' $used $cores $(( ${own:-0} + copies )) $elapsed

# The build's compiler warnings fail the run, each once by its file and line (not their source excerpts, nor build.sh's own).
warnings=$(sed $'s/\e\\[[0-9;]*m//g' $logs/build.log 2>/dev/null | grep -E "^/.*: warning:" | sort -u)
[[ -n $warnings ]] && { print "FAIL  warnings: $(print -r -- $warnings | wc -l | tr -d ' ') in the build ($logs/build.log):"; print -r -- $warnings | head -8 | sed 's/^/        /'; failed=1; tally+=("build warnings") }
# A line in outline.log is a defect found at run time, from any test copy: it fails the run. A check that makes one on
# purpose names it in AppLog.expected, which keeps it out of the results.
repairs=$(awk -F'\t' '$1 == "LOG" && $2 == "outline.log" { print $3 }' $logs/{selftest,uitest,snap}.tsv(N) /dev/null | sort | uniq -c | sort -rn)
[[ -n $repairs ]] && { print "FAIL  the outline found $(print -r -- $repairs | awk '{n+=$1} END {print n}') defects at run time (outline.log):"; print -r -- $repairs | head -8 | sed 's/^/        /'; failed=1; tally+=("outline.log defects") }

# Each test tool's verdict, then every failed check by name with what it found (a test copy that crashed is one), then how
# many checks judged: a background run skips those that need the active app or the screen.
for name in $tests; do [[ -f $logs/$name.tsv ]] && results_verdict $label[$name] $logs/$name.tsv; done
awk -F'\t' '$1 == "FAIL" { print "  FAIL " $2 ($3 == "" ? "" : ": " $3) }' $logs/${^tests}.tsv(N) /dev/null | head -30
awk -F'\t' '$1 == "PASS" { p++ } $1 == "FAIL" { f++ } $1 == "SKIP" { s++ }
  END { if (p + f + s) printf "CHECKS %d judged (%d failed), %d skipped\n", p + f, f, s }' $logs/${^tests}.tsv(N) /dev/null
$here/tools/crash.sh $logs/started
# The design skills CLAUDE.md and DESIGN.md §17 rely on, installed for this checkout (they once stayed with an old path).
jq -e --arg path "$here" '(.plugins["bama@bama"] // []) | any(.projectPath == $path or .scope == "user")' ~/.claude/plugins/installed_plugins.json >/dev/null 2>&1 \
  || print "WARN  bama's skills aren't installed for $here: claude plugin install bama@bama --scope local"
grep -h "^WARN  shard " $logs/uitest.log(N) /dev/null
grep -h "^WARN  locked" $logs/snap.log(N) /dev/null

# A full run: checks don't vanish unseen (those the last green full run had and this one hasn't), the UI test's group
# times for uitest.sh to pack its shards, and the tally.
if (( full )); then
  names=$HOME/Library/Developer/HQ/check-names
  awk -F'\t' '$1 ~ /^(PASS|FAIL|SKIP)$/ { sub(/ \([0-9]+\)$/, "", $2); print $2 }' $logs/{selftest,uitest,snap}.tsv(N) /dev/null | sort -u >| $logs/names
  if [[ -f $names ]]; then
    gone=$(comm -23 $names $logs/names)
    [[ -n $gone ]] && { print "WARN  $(print -r -- $gone | wc -l | tr -d ' ') checks of the last green run are gone:"; print -r -- $gone | head -10 | sed 's/^/        /' }
  fi
  (( failed )) || cp $logs/names $names
  # Kept from any run whose UI test passed, a slow one too.
  grep -q "^PASS" $logs/uitest.result 2>/dev/null && awk -F'\t' '$1 == "GROUP" { print $2, $3 }' $logs/uitest.tsv >| $HOME/Library/Developer/HQ/uitest-times
  # The tally (T-993): a line per full run with what failed in it; a check that failed in two of the last 20 is named,
  # the day a flake starts. Its digits don't count: a budget or a task's key in a name stays the same check.
  failures=$HOME/Library/Developer/HQ/gate-failures.tsv
  tab=$'\t'
  [[ -f $failures ]] || print -r -- "date${tab}commit${tab}mode${tab}failed, one a column" >| $failures
  row="$(date '+%Y-%m-%d %H:%M')$tab$(git -C $here rev-parse --short HEAD)$(git -C $here diff --quiet HEAD 2>/dev/null || print +)$tab$mode"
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

# Every tool quits its test copy, even on a failure: one still running is a leak to fix (T-715). A hook a test left waiting
# goes a moment after its copy: what still runs 2 s later is named, with its parent, age and command.
if [[ -n $copy ]]; then
  left=(${(f)"$(pgrep -f $copy 2>/dev/null)"})
  if (( ${#left} )); then
    sleep 2
    now=(${(f)"$(pgrep -f $copy 2>/dev/null)"})
    left=(${left:*now})
    (( ${#left} )) && { print "WARN  test processes still run 2 s after the checks (${#left}):"
      ps -o pid=,ppid=,etime=,command= -p ${(j:,:)left} | awk '{ printf "        pid %s, parent %s, running %s: ", $1, $2, $3; $1 = $2 = $3 = ""; sub(/^ +/, ""); print substr($0, 1, 160) }' }
  fi
fi
# The time budget starts once the lock is held: a wait for other runs isn't the gate's.
print "TOTAL ${elapsed}s ($mode), $(printf '%.1f' $used) cores$( (( waited )) && print -n ", after ${waited}s waiting for the test lock")"
exit $failed
