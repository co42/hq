#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
# It starts through LaunchServices (open -n), so it also runs while your own HQ is open.
set -u
# Not while tools/check.sh runs, which needs the machine to itself (tools/lock.zsh); HQ_RUN names its files (tools/lib.zsh).
source "${0:A:h}/lib.zsh"
test_lock shared "tools/selftest.sh${SELFTEST_RUN:+ SELFTEST_RUN=$SELFTEST_RUN}"
# SELFTEST_RUN=name: its own store, log and results, to run beside another. SELFTEST_ONLY=a,b: those sections alone, on the seed.
# HQ_OLD_STORE=<a copy of v21's HQ.store>: the oldStore section imports it.
store=/tmp/HQ-${SELFTEST_RUN:-self}.store
log=/tmp/HQ-${SELFTEST_RUN:-self}.log
results=/tmp/HQ-${SELFTEST_RUN:-self}.results.tsv
store_reset $store
rm -f $log
"${0:A:h}/watchdog.sh" $log $store 45 open -g -n -W "${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}" --env APP_STORE=$store --env HQ_FOREGROUND=${HQ_FOREGROUND:-0} --env SELFTEST_ONLY=${SELFTEST_ONLY:-} --env HQ_OLD_STORE=${HQ_OLD_STORE:-} --stdout $log --stderr $log --args --selftest
cat $log
results_gather $results selftest "the self-test copy" $store.results.tsv
results_verdict SELFTEST $results
