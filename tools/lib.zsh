# What every tool shares: the test lock (lock.zsh) and one run name for a worktree beside the others.
# Usage, at a tool's top: source "${0:A:h}/lib.zsh"
#   HQ_RUN=name: its build folder (build-<name>), test copy (HQ-<name>.app), self-test, UI test, perf and launch files
#   (/tmp/HQ-<name>*) and snapshots (/tmp/HQ-shots-<name>). A variable set on its own still wins.
source "${${(%):-%x}:A:h}/lock.zsh"
if [[ -n ${HQ_RUN:-} ]]; then
  : ${HQ_BUILD_DIR:=$HOME/Library/Developer/HQ/build-$HQ_RUN}
  : ${HQ_APP:=${HQ_DEV_APP:-$HOME/Library/Developer/HQ/HQ-$HQ_RUN.app}}
  : ${HQ_DEV_APP:=$HQ_APP}
  : ${SELFTEST_RUN:=$HQ_RUN} ${UITEST_RUN:=$HQ_RUN} ${PERF_RUN:=perf-$HQ_RUN} ${SNAP_DIR:=/tmp/HQ-shots-$HQ_RUN}
  export HQ_BUILD_DIR HQ_APP HQ_DEV_APP SELFTEST_RUN UITEST_RUN PERF_RUN SNAP_DIR
fi
