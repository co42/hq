#!/bin/zsh
# The gate's own flow (T-1042): a run whose snapshot step fails, every other step skipped, ends within 15 s with its
# summary and exit code 1. No test copy starts, so it takes no test lock. Exit code 0 when it does.
set -u
# Inside the gate run it starts: nothing more to start.
[[ -n ${CHECK_LOGS:-} ]] && exit 0
here=${0:A:h:h}
logs=/tmp/HQ-check-flow
out=$logs.out
rm -rf $logs $out
export HQ_LOCK_HELD=$$
CHECK_LOGS=$logs CHECK_FAIL=snap CHECK_SKIP=build,unit,grid-lint,perf-lint,io-lint,code-lint,flow,docs-lint,selftest,uitest \
  $here/tools/check.sh --fast >| $out 2>&1 &
run=$!
for _ in {1..150}; do kill -0 $run 2>/dev/null || break; sleep 0.1; done
if kill -0 $run 2>/dev/null; then
  pkill -P $run; kill $run
  print "FAIL a gate whose snapshot step fails ends: it still ran after 15 s ($out)"
  exit 1
fi
wait $run
code=$?
if [[ $code != 1 ]] || ! grep -q "^TOTAL " $out || ! grep -q "^FAIL  snap" $out; then
  print "FAIL a gate whose snapshot step fails ends with its summary and exit code 1: exit $code ($out)"
  exit 1
fi
print "PASS a gate whose snapshot step fails ends with its summary and exit code 1"
