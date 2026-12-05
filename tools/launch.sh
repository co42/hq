#!/bin/zsh
# A test copy's launch on copies of your store and vault (or the seed, PERF_SEED=1): its memory every half second,
# and when its window first showed the page. It runs beside your own HQ.
# Usage: tools/launch.sh [seconds, 15]
set -u
zmodload zsh/datetime
# Not while tools/check.sh runs, which needs the machine to itself (tools/lock.zsh); HQ_RUN names its files (tools/lib.zsh).
source "${0:A:h}/lib.zsh"
test_lock shared "tools/launch.sh${*:+ $*}"
seconds=${1:-15}
app="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}"
# Its own store, vault and log, never perf.sh's: the two may run side by side.
store=/tmp/HQ-launch${HQ_RUN:+-$HQ_RUN}.store
vault=/tmp/HQ-launch${HQ_RUN:+-$HQ_RUN}-vault
log=/tmp/HQ-launch${HQ_RUN:+-$HQ_RUN}.log
notes="$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Notes"
store_reset $store
rm -f $log
rm -rf $vault && mkdir -p $vault
env=(--env APP_STORE=$store --env HQ_VAULT=$vault --env HQ_GITHUB=fixtures --env HQ_LAUNCH_LOG=1)
if [[ ${PERF_SEED:-0} == 1 ]]; then
  mkdir -p $vault/hq/tasks $vault/hq/files
  env+=(--env APP_SEED=1)
else
  copy_store $store
  cp -R "$notes/hq" $vault/
fi
before=(${(f)"$(pgrep -f "$app/Contents/MacOS/HQ")"})
start=$EPOCHREALTIME
open -g -n "$app" $env --stdout $log --stderr $log --args -ApplePersistenceIgnoreState YES
pid=""
# Ended or interrupted: the test copy goes with the run (T-715).
trap '[[ -n $pid ]] && kill $pid 2>/dev/null' EXIT
trap 'exit 130' INT TERM HUP
# The copy's pid, polled for 10 s at most.
for _ in {1..100}; do
  for p in ${(f)"$(pgrep -f "$app/Contents/MacOS/HQ")"}; do (( ${before[(Ie)$p]} )) || pid=$p; done
  [[ -n $pid ]] && break
  sleep 0.1
done
[[ -n $pid ]] || { print "FAIL launch: no test copy started in 10 s ($log)"; exit 1 }
for _ in {1..$(( seconds * 2 ))}; do
  printf '%5.1f s  %s  graphics %s\n' $(( EPOCHREALTIME - start )) \
    "$(footprint $pid 2>/dev/null | grep -oE 'Footprint: [0-9.]+ [KMG]B')" \
    "$(footprint $pid 2>/dev/null | grep 'unmapped) (graphics)' | awk '{print $1, $2}')"
  sleep 0.5
done
# launch <step> <seconds since 1970> <millions of main-thread instructions> (LaunchLog).
grep "^launch " $log | while read -r _ step at work; do printf "%-9s %5.2f s  %6d M instructions\n" $step $(( at - start )) $work; done
kill $pid
