#!/bin/zsh
# Snapshots of every page in light and dark, at 1504 and 756 pt wide, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages, in six passes side by side
#        APP_SNAPSHOT_PAGES=sessions,settings tools/snap.sh
#        SNAP_PASSES=1 tools/snap.sh   one process for all, one pass after another
#        SNAP_PARTS=3 tools/snap.sh    each width and mode in three passes side by side (two by default)
#        SNAP_ORDER=1 tools/snap.sh    also 1504 light in two halves, each page after the page before it: one drawn otherwise fails,
#                                  its sheet's fields and scroll offsets printed from both runs
# Runs the binary directly: a foreground run (HQ_FOREGROUND=1) captures with screencapture, under your terminal's Screen Recording permission.
# It runs beside your own HQ: a test run opens its window through Window › HQ. Exit code 1 when a page failed.
set -u
# Background jobs at full priority: zsh nices them, and macOS then keeps them on the efficiency cores.
setopt no_bg_nice
tools=${0:A:h}
# HQ_RUN names its test copy and folder (tools/lib.zsh). Not while tools/check.sh runs, which needs the machine to itself
# (tools/lock.zsh).
source $tools/lib.zsh
app="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ"
# SNAP_DIR: another folder for the images, and stores named after it, to run beside another run.
shots=${SNAP_DIR:-/tmp/HQ-shots}
test_lock shared "tools/snap.sh${SNAP_DIR:+ SNAP_DIR=$SNAP_DIR}${APP_SNAPSHOT_PAGES:+ APP_SNAPSHOT_PAGES=$APP_SNAPSHOT_PAGES}"
rm -rf $shots && mkdir -p $shots

# One pass: its own store (seed data only fills an empty store), its widths and modes, and which of its pages.
pass() {
  local name=$1 widths=$2 modes=$3 settings=$4 part=${5:-1/1} dir=${6:-$shots} span=${7:-1/1}
  local store=$shots-$name.store
  rm -f $store $store-shm $store-wal $store.results.tsv
  # Saved window state is ignored, never deleted: it belongs to your own HQ too.
  APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$dir APP_SNAPSHOT_WIDTHS=$widths APP_SNAPSHOT_MODES=$modes APP_SNAPSHOT_SETTINGS=$settings APP_SNAPSHOT_PART=$part APP_SNAPSHOT_SPAN=$span \
    $tools/watchdog.sh $shots-$name.log $store 45 $app -ApplePersistenceIgnoreState YES >| $shots-$name.log 2>&1
}

typeset -a pids names orders
if [[ ${SNAP_PASSES:-} == 1 || -n ${APP_KIT_GALLERY:-} ]]; then
  pass all ${APP_SNAPSHOT_WIDTHS:-1504,756} ${APP_SNAPSHOT_MODES:-light,dark} 1 & pids+=($!); names+=(all)
else
  # APP_SNAPSHOT_WIDTHS=1200,756: a pass per width it names (T-901). Each width and mode in SNAP_PARTS passes, every
  # other page each: a page mostly waits for its sheet to open and its glass to settle, not for the CPU (T-993).
  parts=${SNAP_PARTS:-2}
  widths=(${(s:,:)${APP_SNAPSHOT_WIDTHS:-1504,756}})
  for width in $widths; do
    for mode in light dark; do
      [[ -n ${APP_SNAPSHOT_MODES:-} && ,$APP_SNAPSHOT_MODES, != *,$mode,* ]] && continue
      # No 756 dark: dark has no layout of its own (T-1037, Co 2026-12-03). SNAP_756_DARK=1 draws it.
      [[ $width == 756 && $mode == dark && -z ${SNAP_756_DARK:-} ]] && continue
      for part in {1..$parts}; do
        # Settings in each mode once, with its first pass at the first width.
        pass $width-$mode-$part $width $mode $(( width == widths[1] && part == 1 )) $part/$parts & pids+=($!); names+=($width-$mode-$part)
      done
    done
  done
  # SNAP_ORDER=1: the first width and mode again, its pages in a row in two halves side by side, each in a folder of its own.
  # The second starts on the first's last page, drawn only so the next page follows its own.
  if [[ ${SNAP_ORDER:-} == 1 ]]; then
    for half in 1 2; do
      rm -rf $shots-order-$half && mkdir -p $shots-order-$half
      pass order-$half ${${APP_SNAPSHOT_WIDTHS:-1504}%%,*} ${${APP_SNAPSHOT_MODES:-light}%%,*} 0 1/1 $shots-order-$half $half/2 & pids+=($!); names+=(order-$half); orders+=(order-$half)
    done
  fi
fi
typeset -a copies
for i in {1..${#pids}}; do
  wait ${pids[$i]}
  # A sheet's fields, printed only for a page drawn otherwise (below).
  grep -v "^SNAPSHOT SHEET " $shots-${names[$i]}.log
  [[ ${names[$i]} == order-* ]] || copies+=("snapshot pass ${names[$i]}" $shots-${names[$i]}.store.results.tsv)
done
echo "SNAPSHOT $(command ls $shots/*.png 2>/dev/null | wc -l | tr -d ' ') images in $shots"
# The screen locked: WebKit draws nothing, so those pages show their web page blank, which is no bug.
blank=(${(f)"$(for name in $names; do grep -h "^SNAPSHOT BLANK " $shots-$name.log; done 2>/dev/null | sed -E 's|^SNAPSHOT BLANK .*/([^/]+)\.png:.*|\1|' | sort -u)"})
(( ${#blank} )) && echo "WARN  locked: the screen was locked, asleep or under its screen saver, so ${#blank} snapshots show their web page blank, as WebKit drew it: ${(j:, :)blank}"
if (( ${#orders} )); then
  order=$($tools/shots.sh order $shots-${^orders} $shots)
  print -r -- $order
  # The order pass's pages by names of their own, "snapshot order <page>.png": a page drawn otherwise fails in place of its pass,
  # its FAIL in the first half's file.
  for i in {1..${#orders}}; do
    run=${orders[$i]}
    print -r -- $order | awk -v copy=$shots-$run.store.results.tsv -v first=$(( i == 1 )) '
      BEGIN { FS = OFS = "\t" }
      /^SNAPSHOT FAIL / { page = $0; sub(/^SNAPSHOT FAIL /, "", page); why = page; sub(/ .*/, "", page); sub(/^[^ ]+ /, "", why)
                          otherwise[page ".png"] = why }
      END { while ((getline line < copy) > 0) { split(line, f, "\t"); file = f[2]; sub(/^snapshot /, "", file)
              if (f[1] ~ /^(PASS|FAIL|SKIP)$/) { if (f[1] == "PASS" && file in otherwise) continue; sub(/\tsnapshot /, "\tsnapshot order ", line) }
              print line }
            if (first) for (page in otherwise) print "FAIL", "snapshot order " page, otherwise[page] }' >| $shots-$run.results.tsv
    copies+=("snapshot pass $run" $shots-$run.results.tsv)
  done
  # Where its sheet's fields were in each run: a field drawn otherwise, a form scrolled (T-1043).
  for page in ${(f)"$(print -r -- $order | sed -nE 's/^SNAPSHOT FAIL ([^ ]+) .*/\1/p')"}; do
    grep -h "^SNAPSHOT SHEET .*/$page.png:" $shots-*.log | sed -E "s|^SNAPSHOT SHEET $shots-order-[0-9]+/|  one pass: |; s|^SNAPSHOT SHEET $shots/|  six:      |"
  done
fi
results_gather $shots.results.tsv snap $copies
results_verdict SNAPSHOT $shots.results.tsv
