#!/bin/zsh
# Drives test copies of HQ with real key and mouse events (Sources/HQ/UITest.swift), each on a fresh store and vault in
# /tmp. Exit code 0 when every check passed. It runs beside your own HQ, behind your windows.
# Usage: tools/uitest.sh                        every group, in six test copies side by side, packed by their last times
#        UITEST_ONLY=outlineKeys,modal tools/uitest.sh    those groups, in one test copy
#        UITEST_REPEAT=5 UITEST_ONLY=modal tools/uitest.sh    five runs in a row under load, to the first failure
#        UITEST_SHARDS=1 tools/uitest.sh        every group in one test copy, one after the other; =5 in five shards
#        UITEST_RUN=mine tools/uitest.sh        every group, its copies' files named /tmp/HQ-mine-<n>.*: beside another run
#        HQ_FOREGROUND=1 tools/uitest.sh        in front, for the real clicks: one test copy (only one app can be in front)
set -u
# Background jobs at full priority: zsh nices them, and macOS then keeps them on the efficiency cores.
setopt no_bg_nice
tools=${0:A:h}
# HQ_RUN names its test copy and files (tools/lib.zsh); the test lock is lock.zsh's.
source $tools/lib.zsh
app=${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}
# A foreground run is launched active: on macOS 26 an app can't take the focus once it runs.
# Behind a locked screen its real clicks reach nothing, so it would only report them as failed.
if [[ ${HQ_FOREGROUND:-0} == 1 ]] && ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q '<true/>'; then
  echo "UITEST FAIL the screen is locked: a front run needs it unlocked, and the user away from the keyboard"
  exit 1
fi
# Not while tools/check.sh runs, which needs the machine to itself (tools/lock.zsh).
test_lock shared "tools/uitest.sh${UITEST_RUN:+ UITEST_RUN=$UITEST_RUN}${UITEST_ONLY:+ UITEST_ONLY=$UITEST_ONLY}"

# One test copy: its store, vault and log (/tmp/HQ-<run>.*), the groups it runs (or all but some), a slowdown for its waits.
one() {
  local run=$1 only=$2 except=$3 slowdown=$4
  local store=/tmp/HQ-$run.store vault=/tmp/HQ-$run-vault log=/tmp/HQ-$run.log
  rm -f $store $store-shm $store-wal $store.sock $log
  rm -rf $vault && mkdir -p $vault/hq/tasks $vault/hq/files
  # slowVault: a launch on 40 task notes, each read taking a quarter second, as notes iCloud evicted.
  local slow=()
  if [[ $only == slowVault ]]; then
    for n in {1..40}; do printf '%s\n' '---' "title: Task $n" 'list: overview' '---' >| $vault/hq/tasks/T-$n.md; done
    slow=(--env HQ_SLOW_NOTES=0.25)
  fi
  local flags=(-n -W)
  [[ ${HQ_FOREGROUND:-0} == 1 ]] || flags=(-g $flags)
  $tools/watchdog.sh $log $store 45 open $flags $app --env APP_STORE=$store --env HQ_VAULT=$vault --env UITEST_VERBOSE=${UITEST_VERBOSE:-0} \
    --env HQ_FOREGROUND=${HQ_FOREGROUND:-0} --env HQ_ONE_SCREEN=${HQ_ONE_SCREEN:-0} --env UITEST_ONLY=$only --env UITEST_EXCEPT=$except --env UITEST_SLOWDOWN=$slowdown \
    --env UITEST_TIMES=${UITEST_TIMES:-0} --env UITEST_BESIDE=${UITEST_BESIDE:-0} --env HQ_MOTION=${HQ_MOTION:-0} $slow --stdout $log --stderr $log --args --uitest -ApplePersistenceIgnoreState YES
}

if [[ -n ${UITEST_ONLY:-} || ${UITEST_SHARDS:-6} == 1 || ${HQ_FOREGROUND:-0} == 1 ]]; then
  # UITEST_RUN=name: its own store, vault and log (/tmp/HQ-<name>.*), to run beside another.
  run=${UITEST_RUN:-ui}
  # UITEST_REPEAT=5: that many runs in a row, each beside busy loops on half the cores, with the gate's slowdown and clock
  # bounds, to the first failure: how a new or changed check shows it holds under load before it merges (ITERATION.md).
  repeat=${UITEST_REPEAT:-1} slowdown=1
  if (( repeat > 1 )); then
    typeset -a load
    for _ in {1..$(( $(sysctl -n hw.ncpu) / 2 ))}; do yes >/dev/null & load+=($!); done
    trap 'kill $load 2>/dev/null' EXIT
    export UITEST_BESIDE=1
    slowdown=1.5
  fi
  for i in {1..$repeat}; do
    one $run "${UITEST_ONLY:-}" "" $slowdown
    if (( repeat == 1 )); then
      cat /tmp/HQ-$run.log
      grep -q "^UITEST PASS" /tmp/HQ-$run.log
      exit $?
    fi
    if ! grep -q "^UITEST PASS" /tmp/HQ-$run.log; then
      cat /tmp/HQ-$run.log
      print "UITEST FAIL in run $i of $repeat under load (load average $(sysctl -n vm.loadavg | awk '{print $2}'))"
      exit 1
    fi
    print "run $i of $repeat: $(grep -h "^UITEST PASS" /tmp/HQ-$run.log)"
  done
  print "UITEST PASS $repeat runs in a row under load"
  exit 0
fi

# Every group in shards of about the same length, side by side: a timing check judges the work, which they don't change
# (T-993). The last shard takes every group the others don't name, new ones included.
shards=(
  outlineKeys,grid,modal,menuBar,singleSessionFace,prFaces
  storyFlow,typingKeepsRows,pageSelection,lateChecks
  slackLinks,rowControls,foldedParentOpens,outlineDrops,sessionDrags
  pageFixes,taskLinks,copyAndRemind,severalTasks
  performance,archiveWindow,headerHandOvers,outlineHeight
)
# With the group times of the last green run (check.sh saves them), the groups are packed longest first, each into the
# shard with the least time so far (T-711). hoverPlates' drag never ends in a test copy and holds back alerts: it and
# the groups after it run in the last shard, where new groups land too. Pairs kept apart, "last" for that shard:
# severalTasks and storyFlow run after hoverPlates in it; groups after storyFlow find rows outside their outline under load
# (T-807); sessionDrags after markdownEditing, and severalTasks after sessionDrags, find the menu bar not yet redrawn (T-825).
apart=(severalTasks:last storyFlow:last storyFlow:severalTasks markdownEditing:sessionDrags sessionDrags:severalTasks)
times=$HOME/Library/Developer/HQ/uitest-times
count=${UITEST_SHARDS:-6}
last=(hoverPlates pointerPlates textInView)
typeset -A cost
# Without the last run's times, the groups above at one second each, packed into UITEST_SHARDS when it asks another count.
if [[ -s $times ]]; then while read -r name secs; do cost[$name]=$secs; done < $times
elif (( count != ${#shards} + 1 )); then for name in ${(s:,:)${(j:,:)shards}}; do cost[$name]=1; done; fi
(( count == 1 )) && shards=()
if (( ${#cost} )) && (( count > 1 )); then
  # Whether group $1 may join shard $2.
  fits() {
    local pair other
    for pair in $apart; do
      if [[ $1 == ${pair%%:*} ]]; then other=${pair##*:}; elif [[ $1 == ${pair##*:} ]]; then other=${pair%%:*}; else continue; fi
      [[ $other == last ]] && (( $2 == count )) && return 1
      [[ ",${bins[$2]}," == *",$other,"* ]] && return 1
    done
    return 0
  }
  typeset -a bins loads
  for i in {1..$count}; do bins[$i]=""; loads[$i]=0; done
  for name in $last; do loads[$count]=$(( loads[count] + ${cost[$name]:-0} )); done
  for name in ${(f)"$(for k v in ${(kv)cost}; do print -r -- "$v $k"; done | sort -rn | awk '{print $2}')"}; do
    (( ${last[(Ie)$name]} )) && continue
    best=0
    for i in {1..$count}; do
      fits $name $i || continue
      (( best == 0 || loads[i] < loads[best] )) && best=$i
    done
    bins[$best]+="${bins[$best]:+,}$name"
    loads[$best]=$(( loads[best] + cost[$name] ))
  done
  shards=(${bins[1,count-1]})
  for i in {1..$count}; do printf 'SHARD %d %.1fs %s\n' $i $loads[$i] "${bins[$i]}$( (( i == count )) && print -n " + ${(j:,:)last}, and new groups")"; done
fi
# UITEST_RUN=name: the copies' stores, vaults and logs are /tmp/HQ-<name>-<n>.*, to run beside another run.
prefix=${UITEST_RUN:-ui}
typeset -a runs pids
for (( i = 1; i <= ${#shards}; i++ )); do
  one $prefix-$i ${shards[$i]} "" 1.5 & pids+=($!); runs+=($prefix-$i)
done
one $prefix-$(( ${#shards} + 1 )) "" ${(j:,:)shards} 1.5 & pids+=($!); runs+=($prefix-$(( ${#shards} + 1 )))
# The launch on a slow vault, in a copy of its own.
one $prefix-slow slowVault "" 1 & pids+=($!); runs+=($prefix-slow)
wait $pids

checks=0 failures=0 skips=0 missing=0
for run in $runs; do
  log=/tmp/HQ-$run.log
  print "== $run"
  cat $log
  verdict=$(grep -E "^UITEST (PASS|FAIL) " $log | tail -1)
  if [[ -z $verdict ]]; then
    missing=1
    print "UITEST $run ended without its verdict"
    continue
  fi
  # "UITEST PASS 120 checks, 3 skipped" or "UITEST FAIL 2 of 120 checks, 3 skipped"
  words=(${=verdict})
  if [[ ${words[2]} == PASS ]]; then checks=$(( checks + words[3] )); else failures=$(( failures + words[3] )); checks=$(( checks + words[5] )); fi
  [[ $verdict =~ '([0-9]+) skipped' ]] && skips=$(( skips + match[1] ))
done
# A shard much longer than the others makes the run as long as it: its groups' times are off (T-711).
typeset -A ran
for run in $runs; do
  [[ $run == $prefix-slow ]] && continue
  ran[$run]=$(grep -h "^GROUP " /tmp/HQ-$run.log | awk '{ sub(/s,$/, "", $3); t += $3 } END { printf "%.1f", t }')
done
if (( ${#ran} > 1 )); then
  total=0
  for secs in ${(v)ran}; do total=$(( total + secs )); done
  mean=$(( total / ${#ran}.0 ))
  for run secs in ${(kv)ran}; do
    (( secs > 1.3 * mean )) && printf 'WARN  shard %s ran %.1f s of groups, over 1.3 times the mean of %.1f s\n' $run $secs $mean
  done
fi
skipped=""
(( skips )) && skipped=", $skips skipped"
if (( failures || missing )); then
  print "UITEST FAIL $failures of $checks checks$skipped$( (( missing )) && print -n ', a test copy ended without its verdict')"
  exit 1
fi
print "UITEST PASS $checks checks$skipped"
