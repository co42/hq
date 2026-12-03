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

# Budgets for --check: loose enough for any machine, tight enough to catch a redraw loop or SwiftUI's GPU renderer.
budget_rest_cpu=3        # % at rest, faces swaying and cards breathing (0.1 alone; 1.0 beside the tests, 2026-11-11)
budget_memory=200        # MB at rest (about 90)
budget_peak=200          # MB at any time since launch (about 90; 380 to 540 before 2026-11-06)
budget_gpu=20            # MB of GPU memory at rest (3; 260 to 420 before)
budget_busy_cpu=5        # % with tool calls coming in at 10 a second (1.5; 28 before)
budget_launch=5          # s from opening HQ to its window with the tasks shown, a loose bound (0.4 on the user's store and vault, 2026-11-16)
budget_launch_work=5500  # millions of the main thread's instructions to that window, which load doesn't change (T-993)
budget_store=5           # MB of the store and its log after the busy run (the user's held 161 MB of history before it was pruned, 2026-11-16)
budget_redraws=0         # page, toolbar, PR and file row bodies and task row layouts per 30 tool calls (T-891: were 30, 30, 6, 10 and 9 each)
budget_update=100        # ms a tool call holds the main thread, the median of 30, a loose bound (10 to 14 on the user's data, 2026-12-01, T-891)
budget_update_work=65    # millions of the main thread's instructions a tool call runs, the median of 30 (T-993)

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

# One run: sets launch, cpu, memory, peak, gpu, store_size and events.
measure() {
  local measure=$1 settle=$2
  rm -f $store $store-shm $store-wal $store.sock $log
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
  local opened=$EPOCHREALTIME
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
  [[ -n $pid ]] || { print "perf: the test copy didn't start"; exit 1 }
  sleep $settle
  # The window with the tasks shown, from the launch marks HQ prints (LaunchLog).
  local shown=$(awk '$1 == "launch" && ($2 == "window" || $2 == "tasks") {n++; if ($3 > t) t = $3} END {if (n == 2) printf "%.3f", t}' $log)
  launch=$(( ${shown:-0} > 0 ? shown - opened : 999 ))
  launch_work=$(awk '$1 == "launch" && ($2 == "window" || $2 == "tasks") && $4 > w {w = $4} END {print (w > 0 ? w : 999999)}' $log)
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
  cpu=$(top -l 2 -s $measure -pid $pid -stats pid,cpu | awk '/^PID/{n++} n==2 && $1 ~ /^[0-9]+$/ {print $2}')
  [[ -n $sampler ]] && wait $sampler
  [[ -n $cpu ]] || { print "FAIL perf: the test copy ($pid) quit while measured: $log"; exit 1 }
  events=0
  if [[ -n $busy ]]; then
    kill $busy
    local sent=$(cat /tmp/HQ-$run.busy 2>/dev/null)
    events=$(( ${sent:-0} * 2 ))
  fi
  if [[ ${PERF_SEED:-0} == 1 ]]; then
    # The seed's tasks outlive the vault's scans (T-563).
    local seeded=$(APP_AGENT_SOCKET=$store.sock "$app/Contents/MacOS/HQ" ls tasks --all --json 2>/dev/null | jq '.tasks | length' 2>/dev/null)
    (( ${seeded:-0} > 0 )) || { print "FAIL perf: the seed's tasks are gone once the vault was read ($log)"; kill $pid; exit 1 }
  fi
  local summary=$(vmmap --summary $pid 2>/dev/null)
  memory=$(megabytes "$(print -r -- $summary | awk -F: '/^Physical footprint:/ {print $2}')")
  peak=$(megabytes "$(print -r -- $summary | awk -F: '/^Physical footprint \(peak\):/ {print $2}')")
  local graphics=$(footprint $pid 2>/dev/null | awk '/unmapped\) \(graphics\)/ {print $1, $2; exit}')
  gpu=$(megabytes "${graphics:-0 KB}")
  kill $pid
  sleep 0.5
  store_size=$(( ($(stat -f %z $store) + $(stat -f %z $store-wal 2>/dev/null || print 0)) / 1048576.0 ))
}

if [[ ${1:-} == --check ]]; then
  failed=0
  verdict() {   # name, value, budget, unit
    if (( $2 > $3 )); then failed=1; printf 'FAIL %s: %.1f %s, over %s\n' $1 $2 $4 $3
    else printf 'PASS %s: %.1f %s (budget %s)\n' $1 $2 $4 $3; fi
  }
  export PERF_SEED=1 PERF_ARCHIVE=10000
  unset PERF_BUSY PERF_STATES PERF_SAMPLE
  # The three runs side by side, a test copy each (/tmp/HQ-<run>-<name>.*): what each measures is its own (T-993).
  typeset -a pids
  for name in rest busy page; do
    rm -f /tmp/HQ-$run-$name.vars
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
      typeset -p launch launch_work cpu memory peak gpu store_size events >| /tmp/HQ-$run.vars
    ) >| /tmp/HQ-$run-$name.out 2>&1 &
    pids+=($!)
  done
  wait $pids
  for name in rest busy page; do
    [[ -s /tmp/HQ-$run-$name.vars ]] && continue
    print "FAIL perf: the $name run ended early: $(cat /tmp/HQ-$run-$name.out) (/tmp/HQ-$run-$name.log)"
    exit 1
  done
  source /tmp/HQ-$run-rest.vars
  rest_cpu=$cpu rest_memory=$memory rest_peak=$peak rest_gpu=$gpu
  verdict "launch to the window with its tasks, 10,000 archived" $launch $budget_launch s
  verdict "launch's main-thread work to that window" $launch_work $budget_launch_work "M instructions"
  verdict "CPU at rest" $rest_cpu $budget_rest_cpu %
  verdict "memory at rest" $rest_memory $budget_memory MB
  verdict "memory peak since launch" $rest_peak $budget_peak MB
  verdict "GPU memory at rest" $rest_gpu $budget_gpu MB
  source /tmp/HQ-$run-busy.vars
  verdict "CPU with tool calls coming in ($(( events / 15 )) a second)" $cpu $budget_busy_cpu %
  verdict "store size after the busy run" $store_size $budget_store MB
  updates=$(grep -m1 "perf page round 1, every project, session updates" /tmp/HQ-$run-page.log)
  counted() { local n=$(print -r -- $updates | grep -oE "$1 [0-9]+×" | grep -oE "[0-9]+"); print ${n:-0} }
  if (( $(counted "outline refresh") < 20 )); then
    failed=1; print "FAIL tool calls: the page took no update (\"${updates:-no perf page line}\")"
  else
    verdict "page, toolbar and row redraws per 30 tool calls" \
      $(( $(counted "page body") + $(counted "toolbar body") + $(counted "PR row body") + $(counted "item row body") + $(counted "row layout") )) $budget_redraws redraws
    # The clock's median, "median 12, 0 of 30 over 34 ms": the line goes on with the instructions' (T-989).
    hold=$(print -r -- $updates | sed -nE 's/.*, median ([0-9]+), [0-9]+ of [0-9]+ over .*/\1/p')
    if [[ -z $hold ]]; then failed=1; print "FAIL a tool call's main-thread hold: no median in \"$updates\""
    else verdict "a tool call's main-thread hold (median of 30)" $hold $budget_update ms; fi
    work=$(print -r -- $updates | sed -nE 's/.*; work worst [0-9.]+M, median ([0-9.]+)M instructions.*/\1/p')
    if [[ -z $work ]]; then failed=1; print "FAIL a tool call's main-thread work: no median in \"$updates\""
    else verdict "a tool call's main-thread work (median of 30)" $work $budget_update_work "M instructions"; fi
  fi
  mkdir -p ${perf_history:h}
  [[ -f $perf_history ]] || print "date\tcommit\trest cpu %\tmemory MB\tpeak MB\tgpu MB\tbusy cpu %" >| $perf_history
  commit=$(git -C ${0:A:h:h} rev-parse --short HEAD 2>/dev/null)$(git -C ${0:A:h:h} diff --quiet 2>/dev/null || print +)
  printf '%s\t%s\t%.1f\t%.0f\t%.0f\t%.1f\t%.1f\n' "$(date '+%Y-%m-%d %H:%M')" $commit $rest_cpu $rest_memory $rest_peak $rest_gpu $cpu >> $perf_history
  (( failed )) && { print "FAIL perf: over budget (history: $perf_history)"; exit 1 }
  print "PASS perf (history: $perf_history)"
  exit 0
fi

measure ${1:-30} ${2:-20}
printf 'launch %.2f s  cpu %s%%  memory %.0f MB (peak %.0f MB)  GPU memory %.1f MB  store %.1f MB' $launch $cpu $memory $peak $gpu $store_size
(( events )) && printf '  busy: %s hook events sent' $events
print
