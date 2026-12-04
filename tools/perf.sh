#!/bin/zsh
# Measures a test copy of HQ: CPU, memory and GPU memory, on copies of your store, notifications, preferences and vault
# (read only: the originals stay untouched) or on the seed. It runs beside your own HQ.
# Usage: tools/perf.sh [seconds measured, 30] [seconds to settle first, 20]
#          PERF_SEED=1          the seed data
#          PERF_ARCHIVE=10000   with the seed, an Archive of that many tasks (T-471): --check runs with 10,000
#          PERF_BUSY=10         a session's tool calls come in meanwhile, 10 hook events a second
#          PERF_STATES=1        each tool call a question: the session goes from working to waiting and back
#          PERF_SAMPLE=<file>   a call tree of the measured seconds, from sample(1)
#          PERF_OPEN=<title>    opens that note, scrolls it to its end and back, closes it, round after round; prints
#                               each round's times (perf open lines);
#                               PERF_OPEN=@page: session updates, a scroll and a resize from half the screen to all of
#                               it, every project shown then one alone, with what ran in each (perf page lines, T-891)
#          HQ_FOREGROUND=1      the test copy in front: only while you are away, its window moves on your screen
#        tools/perf.sh --check  the budgets below, on the seed: at rest, with tool calls coming in, and the page's redraws
#                               per tool call, three test copies side by side. Exit code 1 over any. Each run adds a
#                               line to ~/Library/Developer/HQ/perf-history.tsv.
set -u
zmodload zsh/datetime
# Not while tools/check.sh runs, which needs the machine to itself (tools/lock.zsh); HQ_RUN names its files (tools/lib.zsh).
source "${0:A:h}/lib.zsh"
test_lock shared "tools/perf.sh${*:+ $*}${PERF_RUN:+ PERF_RUN=$PERF_RUN}"
app="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}"
# PERF_RUN=name: its own store, vault and log (/tmp/HQ-<name>.*), to run beside another.
run=${PERF_RUN:-perf}
store=/tmp/HQ-$run.store
vault=/tmp/HQ-$run-vault
log=/tmp/HQ-$run.log
notes="$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Notes"
perf_history="$HOME/Library/Developer/HQ/perf-history.tsv"
# Ended, failed or interrupted: no test copy outlives the run (T-715).
trap 'for p in ${(f)"$(lsof -t $store 2>/dev/null)"}; do kill $p 2>/dev/null; done' EXIT
trap 'exit 130' INT TERM HUP

# Budgets for --check: loose enough for any machine, tight enough to catch a redraw loop or SwiftUI's GPU renderer. A line
# each: the run that measures it, its metric in that run's results, at most (max) or at least (min), the budget, the unit,
# and the check's name.
budgets=(
  # From the process's start to its window with the tasks shown, a loose bound (0.4 on the user's store and vault, 2026-11-16).
  "rest launch max 5 s launch to the window with its tasks, 10,000 archived"
  # The main thread's instructions to that window, which load doesn't change (T-993).
  "rest launch-work max 5500 M-instructions launch's main-thread work to that window"
  # Faces swaying and cards breathing (0.1 alone; 1.0 beside the tests, 2026-11-11).
  "rest cpu max 3 % CPU at rest"
  "rest memory max 200 MB memory at rest"
  # About 90; 380 to 540 before 2026-11-06.
  "rest peak max 200 MB memory peak since launch"
  # 3; 260 to 420 before.
  "rest gpu max 20 MB GPU memory at rest"
  # 1.5; 28 before.
  "busy cpu max 5 % CPU with tool calls coming in, 10 a second"
  # The store and its log (the user's held 161 MB of history before it was pruned, 2026-11-16).
  "busy store max 5 MB store size after the busy run"
  # Under 20, the page took no update: the redraws below judged nothing.
  "page refreshes min 20 refreshes the page's outline refreshes per 30 tool calls"
  # Page, toolbar, PR and file row bodies and task row layouts (T-891: were 30, 30, 6, 10 and 9 each).
  "page redraws max 0 redraws page, toolbar and row redraws per 30 tool calls"
  # A loose bound (10 to 14 on the user's data, 2026-12-01, T-891).
  "page hold max 100 ms a tool call's main-thread hold (median of 30)"
  "page work max 65 M-instructions a tool call's main-thread work (median of 30)"
)

# "88.9M", "3136 KB", "1.2 GB": megabytes.
megabytes() {
  local value=${1//[^0-9.]/} unit=${1//[0-9. ]/}
  [[ -z $value ]] && value=0
  case $unit in
    K*) print $(( value / 1024.0 ));;
    G*) print $(( value * 1024.0 ));;
    *) print $(( value * 1.0 ));;
  esac
}

# A measure in this run's results, beside the test copy's own (its launch, the page's redraws): METRIC name value unit.
metric() { printf "METRIC\t%s\t%.3f\t%s\n" $1 $2 $3 >> $store.results.tsv }
# A run that measured nothing: it fails by name, and the run stops.
run_fail() { print "FAIL perf: $1 ($log)"; printf "FAIL\tperf run\t%s\n" "$1 ($log)" >> $store.results.tsv; exit 1 }

# One run: its measures in $store.results.tsv, ended by an END line.
measure() {
  local measure=$1 settle=$2
  rm -f $store $store-shm $store-wal $store.sock $store.results.tsv $log
  rm -rf $vault $store.d && mkdir -p $vault $store.d
  local env=(--env APP_STORE=$store --env HQ_VAULT=$vault --env HQ_GITHUB=fixtures --env HQ_LAUNCH_LOG=1)
  [[ -n ${PERF_OPEN:-} ]] && env+=(--env "HQ_PERF_OPEN=$PERF_OPEN")
  [[ ${HQ_FOREGROUND:-0} == 1 ]] && env+=(--env HQ_FOREGROUND=1)
  if [[ ${PERF_SEED:-0} == 1 ]]; then
    mkdir -p $vault/hq/tasks $vault/hq/files
    env+=(--env APP_SEED=1)
    if [[ -n ${PERF_ARCHIVE:-} ]]; then
      # An Archive of PERF_ARCHIVE tasks, stories of five (T-471): launch reads none of them.
      mkdir -p $vault/hq/tasks/archive
      perl -e 'for my $i (1..$ARGV[0]) { my $n = 100000 + $i; my $story = 100000 + $i - ($i % 5 || 5) + 1;
        my $up = $n == $story ? "archived: 2026-11-01T10:00" : "parent: T-$story";
        open my $f, ">", "$ARGV[1]/T-$n.md" or die;
        print $f "---\ntitle: Archived task $i\nstatus: done\n$up\norder: $i\ndone: 2026-10-20T10:00\n---\nA description.\n"; close $f }' $PERF_ARCHIVE $vault/hq/tasks/archive
    fi
  else
    sqlite3 "$HOME/Library/Application Support/HQ/HQ.store" ".backup $store"
    cp -R "$notes/hq" $vault/
    # Its notifications and preferences too, as your HQ has them: the projects it hides among them (T-867).
    cp "$HOME/Library/Application Support/HQ/notifications.json" $store.d/ 2>/dev/null
    # GitHub's last answer, as your HQ shows it; never asked again.
    cp "$HOME/Library/Application Support/HQ/github.json" $store.d/ 2>/dev/null
    env[${env[(i)HQ_GITHUB=fixtures]}]=HQ_GITHUB=cache
    env+=(--env HQ_PREFS=copy)
  fi
  local front=(-g)
  [[ ${HQ_FOREGROUND:-0} == 1 ]] && front=()
  open $front -n "$app" $env --stdout $log --stderr $log --args -ApplePersistenceIgnoreState YES
  # The test copy is the process with its store open: other test copies may start beside it.
  local pid=""
  for _ in {1..50}; do
    pid=$(lsof -t $store 2>/dev/null | head -1)
    [[ -n $pid ]] && break
    sleep 0.2
  done
  [[ -n $pid ]] || run_fail "the test copy didn't start"
  sleep $settle
  local busy=""
  if [[ -n ${PERF_BUSY:-} ]]; then
    hook() { print -r -- "{\"hook_event_name\":\"$1\",\"session_id\":\"perf-busy\",\"cwd\":\"/tmp\"$2}" | APP_AGENT_SOCKET=$store.sock "$app/Contents/MacOS/HQ" hook >/dev/null 2>&1 }
    hook SessionStart ',"source":"startup"'
    hook UserPromptSubmit ',"prompt":"Busy"'
    local tool=Bash
    [[ ${PERF_STATES:-0} == 1 ]] && tool=AskUserQuestion
    print 0 >| /tmp/HQ-$run.busy
    ( n=0; while true; do
        n=$((n + 1))
        hook PreToolUse ",\"tool_name\":\"$tool\",\"tool_input\":{\"command\":\"echo $n\"}"
        print $n >| /tmp/HQ-$run.busy.new && mv /tmp/HQ-$run.busy.new /tmp/HQ-$run.busy; sleep $(( 1.0 / PERF_BUSY ))
        hook PostToolUse ",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"echo $n\"}"
        print $n >| /tmp/HQ-$run.busy.new && mv /tmp/HQ-$run.busy.new /tmp/HQ-$run.busy; sleep $(( 1.0 / PERF_BUSY ))
      done ) &
    busy=$!
  fi
  local sampler=""
  if [[ -n ${PERF_SAMPLE:-} ]]; then sample $pid $measure -file $PERF_SAMPLE >/dev/null 2>&1 & sampler=$!; fi
  # top's second sample covers the measured seconds.
  local cpu=$(top -l 2 -s $measure -pid $pid -stats pid,cpu | awk '/^PID/{n++} n==2 && $1 ~ /^[0-9]+$/ {print $2}')
  [[ -n $sampler ]] && wait $sampler
  [[ -n $cpu ]] || run_fail "the test copy ($pid) quit while measured"
  local events=0
  if [[ -n $busy ]]; then
    kill $busy
    local sent=$(cat /tmp/HQ-$run.busy 2>/dev/null)
    events=$(( ${sent:-0} * 2 ))
  fi
  if [[ ${PERF_SEED:-0} == 1 ]]; then
    # The seed's tasks outlive the vault's scans (T-563).
    local seeded=$(APP_AGENT_SOCKET=$store.sock "$app/Contents/MacOS/HQ" ls tasks --all --json 2>/dev/null | jq '.tasks | length' 2>/dev/null)
    (( ${seeded:-0} > 0 )) || { kill $pid; run_fail "the seed's tasks are gone once the vault was read" }
  fi
  local summary=$(vmmap --summary $pid 2>/dev/null)
  local memory=$(megabytes "$(print -r -- $summary | awk -F: '/^Physical footprint:/ {print $2}')")
  local peak=$(megabytes "$(print -r -- $summary | awk -F: '/^Physical footprint \(peak\):/ {print $2}')")
  local graphics=$(footprint $pid 2>/dev/null | awk '/unmapped\) \(graphics\)/ {print $1, $2; exit}')
  local gpu=$(megabytes "${graphics:-0 KB}")
  kill $pid
  sleep 0.5
  metric cpu $cpu %
  metric memory $memory MB
  metric peak $peak MB
  metric gpu $gpu MB
  metric store $(( ($(stat -f %z $store) + $(stat -f %z $store-wal 2>/dev/null || print 0)) / 1048576.0 )) MB
  metric events $events events
  printf "END\tperf\n" >> $store.results.tsv
}

if [[ ${1:-} == --check ]]; then
  export PERF_SEED=1 PERF_ARCHIVE=10000
  unset PERF_BUSY PERF_STATES PERF_SAMPLE
  # The three runs side by side, a test copy each (/tmp/HQ-<run>-<name>.*): what each measures is its own (T-993).
  typeset -a pids copies
  for name in rest busy page; do
    (
      run=$run-$name
      store=/tmp/HQ-$run.store vault=/tmp/HQ-$run-vault log=/tmp/HQ-$run.log
      trap 'for p in ${(f)"$(lsof -t $store 2>/dev/null)"}; do kill $p 2>/dev/null; done' EXIT
      case $name in
        rest) measure 15 10;;
        busy) PERF_BUSY=10 measure 15 10;;
        # A session's tool calls (PERF_OPEN=@page): they redraw no page, toolbar or row (T-891).
        page) PERF_OPEN=@page:updates:all measure 8 16;;
      esac
    ) &
    pids+=($!)
    copies+=("the perf $name run" /tmp/HQ-$run-$name.store.results.tsv)
  done
  wait $pids
  results=/tmp/HQ-$run.results.tsv
  HQ_RESULTS= results_gather $results $copies
  # Each budget against its run's metric, a check each; the history keeps a line per run.
  mkdir -p ${perf_history:h}
  [[ -f $perf_history ]] || print "date\tcommit\trest cpu %\tmemory MB\tpeak MB\tgpu MB\tbusy cpu %" >| $perf_history
  commit=$(git -C ${0:A:h:h} rev-parse --short HEAD 2>/dev/null)$(git -C ${0:A:h:h} diff --quiet 2>/dev/null || print +)
  awk -F'\t' -v budgets="${(j:|:)budgets}" -v results=$results -v history=$perf_history -v row="$(date '+%Y-%m-%d %H:%M')\t$commit" '
    FNR == 1 { run = FILENAME; sub(/\.store\.results\.tsv$/, "", run); sub(/.*-/, "", run) }
    $1 == "METRIC" { value[run, $2] = $3 }
    END {
      n = split(budgets, lines, "|")
      for (i = 1; i <= n; i++) {
        split(lines[i], f, " "); unit = f[5]; gsub(/-/, " ", unit)
        what = lines[i]; for (k = 1; k <= 5; k++) sub(/^[^ ]+ /, "", what)
        if (!((f[1], f[2]) in value)) { verdict = "FAIL"; detail = "not measured: the " f[1] " run has no " f[2] }
        else {
          v = value[f[1], f[2]]; over = f[3] == "max" ? v > f[4] + 0 : v < f[4] + 0
          verdict = over ? "FAIL" : "PASS"
          detail = sprintf("%.1f %s", v, unit) (over ? sprintf(", %s %s", f[3] == "max" ? "over" : "under", f[4]) : sprintf(" (budget %s)", f[4]))
        }
        print verdict " " what ": " detail
        print verdict "\t" what "\t" detail >> results
      }
      printf "%s\t%.1f\t%.0f\t%.0f\t%.1f\t%.1f\n", row, value["rest", "cpu"], value["rest", "memory"], value["rest", "peak"], value["rest", "gpu"], value["busy", "cpu"] >> history
    }' /tmp/HQ-$run-{rest,busy,page}.store.results.tsv(N) /dev/null
  [[ -n ${HQ_RESULTS:-} ]] && cp $results $HQ_RESULTS
  print "history: $perf_history"
  results_verdict PERF $results
  exit
fi

measure ${1:-30} ${2:-20}
awk -F'\t' '$1 == "METRIC" { v[$2] = $3 } $1 == "FAIL" { print "FAIL " $2 ": " $3 }
  END { printf "launch %.2f s  cpu %.1f%%  memory %.0f MB (peak %.0f MB)  GPU memory %.1f MB  store %.1f MB", v["launch"], v["cpu"], v["memory"], v["peak"], v["gpu"], v["store"]
        if (v["events"]) printf "  busy: %d hook events sent", v["events"]; print "" }' $store.results.tsv
