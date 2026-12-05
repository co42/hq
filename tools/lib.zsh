# What every tool shares: the test lock (lock.zsh) and one run name for a worktree beside the others.
# Usage, at a tool's top: source "${0:A:h}/lib.zsh"
#   HQ_RUN=name: its build folder (build-<name>), test copy (HQ-<name>.app), self-test, UI test, perf and launch files
#   (/tmp/HQ-<name>*) and snapshots (/tmp/HQ-shots-<name>). A variable set on its own still wins.
source "${${(%):-%x}:A:h}/lock.zsh"
if [[ -n ${HQ_RUN:-} ]]; then
  : ${HQ_BUILD_DIR:=$HOME/Library/Developer/HQ/build-$HQ_RUN}
  : ${HQ_APP:=${HQ_DEV_APP:-$HOME/Library/Developer/HQ/HQ-$HQ_RUN.app}}
  : ${HQ_DEV_APP:=$HQ_APP}
  : ${SELFTEST_RUN:=self-$HQ_RUN} ${UITEST_RUN:=ui-$HQ_RUN} ${PERF_RUN:=perf-$HQ_RUN} ${SNAP_DIR:=/tmp/HQ-shots-$HQ_RUN}
  export HQ_BUILD_DIR HQ_APP HQ_DEV_APP SELFTEST_RUN UITEST_RUN PERF_RUN SNAP_DIR
fi

# Result files (Sources/HQCore/Probes/TestResults.swift): a test copy writes $store.results.tsv, a line each, tab-separated:
# PASS|FAIL|SKIP name detail, GROUP name seconds, METRIC name value unit, LOG file line, END harness.
# results_gather <out> <harness> <copy> <file> [<copy> <file>…]: a tool's copies' files as one; a copy whose file has no END
# line ended early, and one whose END names another harness judged another run's checks: each fails by name. With
# HQ_RESULTS (check.sh names one per step), the whole goes there too.
results_gather() {
  local out=$1 harness=$2 copy file ends; shift 2
  : >| $out
  for copy file in "$@"; do
    ends=$(awk -F'\t' '$1 == "END" { printf "%s%s", n++ ? "," : "", $2 }' $file 2>/dev/null)
    if [[ -z $ends ]]; then
      [[ -f $file ]] && cat $file >> $out
      printf 'FAIL\t%s\tended without its last line\n' $copy >> $out
    elif [[ $ends != $harness ]]; then
      # Another run's lines, from a copy on the same store: none of them is this run's.
      printf 'FAIL\t%s\tits results file holds another run'"'"'s checks (END %s, not %s): two runs share its store\n' $copy $ends $harness >> $out
    else
      cat $file >> $out
    fi
  done
  [[ -n ${HQ_RESULTS:-} ]] && cp $out $HQ_RESULTS
  return 0
}

# results_verdict <label> <file>: "UITEST PASS 120 checks, 3 skipped", "UITEST FAIL 2 of 120 checks"; exit code 1 when a
# check failed or none judged.
results_verdict() {
  awk -F'\t' -v label=$1 '$1 == "PASS" { n++ } $1 == "FAIL" { n++; f++ } $1 == "SKIP" { s++ }
    END { if (!n) { print label " FAIL no check judged"; exit 1 }
          printf "%s %s%d checks%s\n", label, f ? "FAIL " f " of " : "PASS ", n, s ? ", " s " skipped" : ""; exit f > 0 }' $2
}

# store_reset <store>: a test copy's store emptied before its run: its files in <store>.d (JSON, hang reports, the hook
# spool), v21's SQLite store beside it, its socket and results.
store_reset() {
  rm -f $1 $1-shm $1-wal $1.sock $1.results.tsv
  rm -rf $1.d
}

# copy_store <store>: copies of your HQ's store for a test copy's, in <store>.d: its JSON files, and v21's HQ.store at <store>
# while there's no sessions.json yet, which the test copy imports.
copy_store() {
  local support="$HOME/Library/Application Support/HQ" file
  mkdir -p $1.d
  for file in sessions.json artifacts.json seen.json reminders.json github.json; do
    [[ -f $support/$file ]] && cp $support/$file $1.d/
  done
  [[ -f $support/sessions.json ]] || sqlite3 $support/HQ.store ".backup $1"
}
