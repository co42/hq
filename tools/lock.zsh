# The test lock (T-993): tools/check.sh holds it alone, while every other run that starts or builds a test copy shares
# it, so the gate never shares the machine with them. A run waits, saying for what, while the other kind holds it.
# It is fcntl's: it goes with the process that took it, so none outlives its run.
# Usage, at a tool's top: source "${0:A:h}/lock.zsh"; test_lock shared "tools/uitest.sh"
zmodload zsh/system zsh/datetime

# Takes the lock for this shell's life: shared or exclusive; once per run, the tools it starts inherit it.
test_lock() {
  [[ -n ${HQ_LOCK_HELD:-} ]] && kill -0 $HQ_LOCK_HELD 2>/dev/null && return 0
  local mode=$1 what=$2 dir=/tmp/HQ-lock.d
  mkdir -p $dir && touch $dir/turnstile $dir/runs
  local kind=run; [[ $mode == exclusive ]] && kind=gate
  print -r -- "$kind: $what (pid $$, ${PWD/#$HOME/~}, since $(strftime %H:%M:%S $EPOCHSECONDS))" >| $dir/$$
  zshexit_functions+=(_test_lock_done)
  # A gate first closes the turnstile, so no new run starts, then waits for the runs already going.
  if [[ $mode == exclusive ]]; then
    _test_lock_take $what "" $dir/turnstile
    _test_lock_take $what "" $dir/runs
  else
    _test_lock_take $what gate -r $dir/turnstile
    local turnstile=$REPLY
    _test_lock_take $what gate -r $dir/runs
    zsystem flock -u $turnstile
  fi
  export HQ_LOCK_HELD=$$
}

# Waits for one lock file, saying what holds the test lock whenever that changes; REPLY is the lock's descriptor.
_test_lock_take() {
  local what=$1 only=$2 shown="" others
  shift 2
  until zsystem flock -t 0.2 -i 0.1 -f REPLY "$@" 2>/dev/null; do
    others=$(_test_lock_others $only)
    if [[ $others != $shown ]]; then
      print -u2 -r -- "$what waits for the test lock (tools/lock.zsh), held or awaited by:"$'\n'"${others:-  a run that just ended}"
      shown=$others
    fi
    zsystem flock -t 5 -i 0.2 -f REPLY "$@" 2>/dev/null && return 0
  done
  return 0
}

# The other runs that hold or await the lock (only those of a kind, when given), one line each; a file whose process is
# gone is dropped.
_test_lock_others() {
  local file
  for file in /tmp/HQ-lock.d/<->(N); do
    [[ ${file:t} == $$ ]] && continue
    if ! kill -0 ${file:t} 2>/dev/null; then rm -f $file; continue; fi
    [[ -z ${1:-} || $(<$file) == $1:* ]] && print -r -- "  $(<$file)"
  done
  return 0
}

_test_lock_done() { rm -f /tmp/HQ-lock.d/$$ }
