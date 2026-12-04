#!/bin/zsh
# Keeps the docs true to the app: every `hq …` command a doc shows (in backticks or a code block) exists with the
# options it uses (checked against `hq help --json` of the test copy), `hq ls` only gets the filters its kind takes,
# a skill a doc names exists, and no doc uses a retired name.
# Docs: README.md, CLAUDE.md, PLAN.md, DESIGN.md, ITERATION.md, the plugin's skills, `hq help` for every command and
# the hook's start text (Sessions.swift startContext). The HQ section of ~/.claude/CLAUDE.md is read too, as warnings:
# it's the user's file. RELEASE_NOTES.md keeps history and is skipped.
# Usage: tools/docs-lint.sh [files…]      (after ./build.sh --dev, so the help matches this branch)
# Silence one line with a reason: <!-- docs: ok <why> -->. DESIGN.md §19 (Gone) names retired things on purpose.
set -euo pipefail
here=${0:A:h:h}
# HQ_RUN or HQ_APP: the test copy whose hq help it reads (tools/lib.zsh).
source "${0:A:h}/lib.zsh"
bin="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ"
[[ -x $bin ]] || { print "FAIL docs-lint: no test copy at ${bin:h:h:h}: ./build.sh --dev"; exit 1; }
work=$(mktemp -d -t hq-docs)
trap 'rm -rf $work' EXIT
schema=$work/schema
"$bin" help --json | jq -r '.commands[] | .name + "\t" + ((.inputSchema.properties // {}) | keys | join(" "))' >| $schema

# What sessions read besides the docs: each command's help, and the hook's start text, as code.
files=("$@")
if (( ! $# )); then
  # Its usage and example lines read as code, the rest as prose (its `hq …` in backticks).
  jq -r '.commands[].name' < <("$bin" help --json) | while read -r name; do "$bin" help ${=name}; done \
    | perl -pe 's/^((?:  hq |Example: ).*)$/```\n$1\n```/' >| $work/hq-help
  { print '```'; sed -n '/func startContext/,/^    }/p' "$here/Sources/HQ/Sessions.swift" | grep -o '"[^"]*"' | tr -d '"'; print '```' } >| $work/start-text
  files=("$here"/{README,CLAUDE,PLAN,DESIGN,ITERATION}.md "$here"/plugin/skills/*/SKILL.md $work/hq-help $work/start-text)
fi
skills=(${(f)"$(command ls "$here/plugin/skills")"})

# Names the app no longer has, and what replaced them.
retired=(
  'Review Next' 'Next Review'
  'Mark All Seen' 'nothing: a PR row counts its new comments (T-893)'
  'Show Reviewed' 'the Reviews filter'
  'Unfiled' 'projects'
  'hq ls folders' 'hq ls projects'
  'blue dot' 'nothing: v9 removed them'
  'second accent ring' 'nothing: the focus has the hover fill (T-708)'
  '--reason' 'hq ping'
  'Open in Ghostty' 'Focus'
  'red edge' 'nothing: the red glyph of a Blocked task says it (T-1005)'
  'red chip' 'a quiet chip: blocked-by chips are neutral (T-1005)'
  'Answered from HQ' 'nothing: answers go in the terminal (T-975)'
  'Folder and GitHub…' 'Edit Project…'
  'Not Dismissed' 'Active (the inbox)'
  'Show Drafts in Reviews' 'Show Drafts'
  'Waiting for You' 'the Review group'
  'big card' "a story's header, bare on its tray (T-991)"
  'day line' 'the counts on the section bar (T-963)'
  'A quiet day' 'nothing: the section bar shows what waits (T-963)'
  'Glass background' 'nothing: removed after trying it (T-642)'
  'Start in Ghostty' 'Start'
  'Hidden and Closed' 'Closed Sessions'
  'Mark All Read' 'nothing: there is no notification center (T-893)'
  'the next morning' 'nothing: no task moves on its own (T-345)'
  'Done rule' 'nothing: no task moves on its own (T-345)'
  'claude attach' 'nothing: HQ never attaches a background session (T-327)'
  '--type' 'nothing: tasks have no type (T-220)'
  'Copy Key and Title' 'Copy: the kind, key and title of an item (T-358)'
  'Read in place' 'a row moves at once (T-365)'
  'its grip moves' 'a drag from anywhere on the card (T-372)'
  'progress ring' 'a block'"'"'s small bar, a story'"'"'s progress line (T-372)'
  'Quick Look' 'Space opens the task; its description button shows a description (T-372)'
  'hq-tasks' 'the hq skill: plugin 0.10.0 merged them'
  'under the task'"'"'s row' 'on the task'"'"'s card (v13)'
  'Exit code 4' 'nothing: hq opens HQ, sessions never met it'
  'in New and Reminders'"'"' glass' 'each on its own glass (T-927)'
  'notification center' 'who waits, the Reminders popover, a PR'"'"'s new comments (T-893)'
  'Needs You' 'who waits (T-893)'
  'Go › Notifications' 'Go › Reminders (T-893)'
  'hq ls notifications' 'hq ls reminders (T-893)'
  'hq notify "' 'hq ping (T-893)'
  'In the notifications' 'nothing: Settings › Keys lists no notification keys (T-1067)'
  'hq notify --important' 'hq ping (T-1073)'
  'hq notification done' 'hq reminder done (T-1073)'
  'hq notification delete' 'hq reminder delete (T-1073)'
  'hq link ' 'hq task link (T-1073)'
  'hq task ls' 'hq ls tasks (T-1073)'
  'hq task list' 'hq ls tasks (T-1073)'
  'hq task note' 'hq task edit --section, hq task tick (T-1073)'
  'hq tag ' 'hq task edit --add-tag (T-1073)'
  '--overview' 'hq ls tasks (T-1073)'
  '--now' 'nothing: a new task goes to the end of Tasks (T-1073)'
  'NotificationCenterView' 'RemindersPopover (T-893)'
  'snail' 'the skunk, in its place among the animals (T-903)'
  'Fork Session' 'Start Session from Its History… (T-408)'
  'accent bar between' 'a line with a ring where it lands (T-437)'
  'Only Blocking and Doing' 'Only Blocked and Doing (T-442)'
  'chevron.compact.down' 'a chevron that shows or hides, a story filter button (T-442)'
  'Show Subtasks ›' 'Hide Subtasks or Show Subtasks (T-442)'
  'Hide Done in Tasks' 'View › Show Done or Hide Done: the Done toggle (T-471)'
  'Archive done stories after' 'Archive All Done…: nothing goes on its own (T-537)'
  'archive.delayDays' 'nothing: Archive All Done… (T-537)'
  'remind --important' 'hq remind: every due reminder gives a banner (T-921)'
  'important reminder' 'a due reminder: every one gives a banner (T-921)'
  'adds it important' 'Return adds it (T-921)'
  'an important one is due' 'one is due (T-921)'
  'due when important' 'once due (T-921)'
  'Descriptions in Tasks' 'Show Description on a task or its selected rows (⇧Return) (T-538)'
  'On the overview' 'nothing: one list, the glyph says the status (T-471)'
  'In the Backlog' 'the backlog status (T-471)'
  'top of the Backlog' 'first in the list, the backlog a status (T-471, T-772)'
  'quick-add' 'New Task… from the + in the Tasks header (T-772)'
  'Quick add' 'New Task… from the + in the Tasks header (T-772)'
  'New Task line' 'New Task… from the + in the Tasks header (T-772)'
  "new task's card" 'New Task… from the + in the Tasks header (T-772)'
  'Search Backlog' 'Search Tasks: one list (T-471)'
  'Move to Tasks' 'Move Out of the Backlog (T-471)'
  'Mark Reviewed' 'Dismiss (T-540)'
  'Copy Text' 'Copy (T-540)'
  'Show Details' 'Open (T-540)'
  'clickable()' 'nothing: the arrow over controls, the hand over text links only (T-601)'
  'handCursors()' 'nothing: the arrow over controls, the hand over text links only (T-601)'
  'trackHandCursor' 'nothing: the arrow over controls, the hand over text links only (T-601)'
  'HandTrackingView' 'nothing: the arrow over controls, the hand over text links only (T-601)'
  'PullRequestArt' 'git-pull-request, a Phosphor icon (T-869)'
  'an SF Symbol' 'a Phosphor icon (T-869)'
  'Tasks indigo' 'one quiet gray tile for every section (T-906)'
  'No Sessions Shown' 'the header line, Their projects are hidden · Show All (T-902)'
  'Nothing open. Add a task' 'the header line, Nothing open · Show the backlog (T-902)'
  'tools/code-lint.sh' 'tools/lint.pl code'
  'tools/grid-lint.sh' 'tools/lint.pl grid'
  'tools/perf-lint.sh' 'tools/lint.pl perf'
  'tools/io-lint.sh' 'tools/lint.pl io'
)

lint='
  BEGIN {
    open my $s, "<", $ENV{SCHEMA} or die;
    while (<$s>) { chomp; my ($n, $o) = split /\t/; $cmd{$n} = { map { $_ => 1 } split / /, ($o // "") }; }
    %two = map { $_ => 1 } qw(task project file artifact reminder notification session role);
    %kinds = map { $_ => 1 } qw(sessions tasks prs files artifacts projects reminders roles);
    %moves = map { $_ => 1 } qw(todo doing done backlog);
    %skill = map { $_ => 1 } split / /, $ENV{SKILLS};
    # The filters each kind of hq ls takes; --limit and --offset go with any.
    %filters = (sessions => "all here tree", tasks => "backlog search archived parent project tag all", prs => "all", reminders => "all");
    @retired = split /\t/, $ENV{RETIRED};
    $count = 0;
  }
  sub bad {
    my ($what) = @_; $count++; my $l = $_; $l =~ s/^\s+//; $l = substr($l, 0, 160); chomp $l;
    my $file = $ARGV; $file =~ s{.*/hq-docs[^/]*/}{};
    print(($ENV{WARN} ? "WARN " : "") . "$file:$.: $what: $l\n");
  }
  $fence = !$fence if /^\s*```/;
  $gone = /^## 19\. Gone/ ? 1 : /^## / ? 0 : $gone;
  if (!/docs: ok/) {
    for (my $i = 0; !$gone && $i < @retired; $i += 2) { bad("\"$retired[$i]\" is retired, now $retired[$i+1]") if index($_, $retired[$i]) >= 0; }
    while (/`?\b(hq(?:-[a-z]+)*)`?\s+skills?\b/g) { bad("no skill $1") unless $skill{$1} }
    my @spans = $fence ? (s/\s#\s.*//r) : (/`([^`]*)`/g);
    for my $span (@spans) {
      while ($span =~ /(?:^|[\s(|;&:])hq\s+([a-z][a-z-]*)(?:\s+([a-z][a-z-]*))?((?:\s+(?!hq\s)\S+)*)/g) {
        my ($w1, $w2, $rest) = ($1, $2 // "", $3 // "");
        next if $w1 =~ /^(help|plugin|skill|skills|app|command)$/;
        my $name = $two{$w1} ? "$w1 $w2" : $w1;
        $rest = " $w2$rest" unless $two{$w1};
        if (!$cmd{$name}) { bad("hq $name is no command") unless $two{$w1} && $w2 eq ""; next; }
        my @flags = $rest =~ /(?:^|[\s\[|])--([a-z][a-z-]*)/g;
        for my $flag (@flags) { bad("hq $name has no --$flag") unless $cmd{$name}{$flag} || $flag eq "json"; }
        if ($name eq "ls" && $rest =~ /^\s+([a-z]+)\b/) {
          my $kind = $1;
          if (!$kinds{$kind}) { bad("hq ls lists no $kind") }
          else {
            my %takes = map { $_ => 1 } (split(/ /, $filters{$kind} // ""), "limit", "offset", "json");
            for my $flag (@flags) { bad("hq ls $kind takes no --$flag") if $cmd{ls}{$flag} && !$takes{$flag}; }
          }
        }
        if ($name eq "task move" && $rest =~ /^\s+\S+\s+([a-z]+)\b/ && !$moves{$1}) { bad("hq task move takes no $1") }
      }
    }
  }
  if (eof) { close ARGV; $fence = 0; $gone = 0; }
  END {
    exit 0 if $ENV{WARN};
    if ($count) { print "FAIL docs-lint: $count lines out of date\n"; exit 1 }
    print "PASS docs-lint\n";
  }
'
(( ${#retired} % 2 == 0 )) || { print "FAIL docs-lint: the retired list has ${#retired} names, not pairs"; exit 1; }
export SCHEMA=$schema RETIRED=${(pj:\t:)retired} SKILLS=${(j: :)skills}
# The user's global HQ section: told, never failed on.
global=~/.claude/CLAUDE.md
if (( ! $# )) && [[ -f $global ]]; then
  sed -n '/^# HQ$/,/^# [^H]/p' $global | sed '$d' >| $work/global-CLAUDE.md
  [[ -s $work/global-CLAUDE.md ]] && WARN=1 perl -ne "$lint" $work/global-CLAUDE.md
fi
perl -ne "$lint" "${files[@]}"
