#!/bin/zsh
# Keeps the docs true to the app: every `hq …` command a doc shows (in backticks or a code block) exists with the
# options it uses (checked against `hq help --json` of the test copy), `hq ls` only gets the filters its kind takes,
# a skill a doc names exists, and no doc uses a retired name.
# Docs: README.md, CLAUDE.md, PLAN.md, DESIGN.md, ITERATION.md, the plugin's skills, `hq help` for every command and
# the hook's start text (Sessions.swift startContext). The HQ section of ~/.claude/CLAUDE.md is read too, as warnings:
# it's the user's file. RELEASE_NOTES.md keeps history and is skipped.
# Usage: tools/docs-lint.sh [files…]      (after ./build.sh --dev, so the help matches this branch)
# Silence one line with a reason: <!-- docs: ok <why> -->. DESIGN.md §19 (Gone) names retired things on purpose: its
# Retired names table is the list.
set -euo pipefail
here=${0:A:h:h}
# HQ_RUN or HQ_APP: the test copy whose hq help it reads (tools/lib.zsh).
source "${0:A:h}/lib.zsh"
bin="${HQ_APP:-$HOME/Library/Developer/HQ/HQ.app}/Contents/MacOS/HQ"
[[ -x $bin ]] || { print "FAIL docs-lint: no test copy at ${bin:h:h:h}: ./build.sh --dev"; exit 1; }
work=$(mktemp -d -t hq-docs)
trap 'rm -rf $work' EXIT
schema=$work/schema
"$bin" help --json >| $work/help.json
jq -r '.commands[] | .name + "\t" + ((.inputSchema.properties // {}) | keys | join(" "))' $work/help.json >| $schema
# What hq ls lists, the filters each kind takes and the statuses: from the CLI's own table.
ls='.commands[] | select(.name == "ls") | .inputSchema.properties'
kinds=$(jq -r "$ls | .kind.enum // [] | join(\" \")" $work/help.json)
only=$(jq -r "$ls | to_entries[] | select(.value.onlyWith) | .key + \"\\t\" + (.value.onlyWith | join(\" \"))" $work/help.json)
moves=$(jq -r '.commands[] | select(.name == "task move") | .inputSchema.properties.status.enum // [] | join(" ")' $work/help.json)
[[ -n $kinds && -n $only && -n $moves ]] || { print "FAIL docs-lint: hq help --json gives no ls kinds, filters or statuses"; exit 1; }

# What sessions read besides the docs: each command's help, and the hook's start text, as code.
files=("$@")
if (( ! $# )); then
  # Its usage and example lines read as code, the rest as prose (its `hq …` in backticks).
  "$bin" help --all \
    | perl -pe 's/^((?:  hq |Example: ).*)$/```\n$1\n```/' >| $work/hq-help
  { print '```'; sed -n '/func startContext/,/^    }/p' "$here/Sources/HQ/Sessions/Sessions.swift" | grep -o '"[^"]*"' | tr -d '"'; print '```' } >| $work/start-text
  files=("$here"/{README,CLAUDE,PLAN,DESIGN,ITERATION}.md "$here"/plugin/skills/*/SKILL.md $work/hq-help $work/start-text)
fi
skills=(${(f)"$(command ls "$here/plugin/skills")"})

# Names the app no longer has, and what replaced them: DESIGN.md §19, Retired names.
retired=$(perl -ne '$in = 1 if /^\*\*Retired names\*\*/; $in = 0 if /^## /; print "$1\t$2\n" if $in && /^\| `(.*)` \| (.*) \|$/' "$here/DESIGN.md")
[[ -n $retired ]] || { print "FAIL docs-lint: no Retired names table in DESIGN.md §19"; exit 1; }

lint='
  BEGIN {
    open my $s, "<", $ENV{SCHEMA} or die;
    while (<$s>) { chomp; my ($n, $o) = split /\t/; $cmd{$n} = { map { $_ => 1 } split / /, ($o // "") }; }
    %two = map { /^(\S+) / ? ($1 => 1) : () } keys %cmd;
    %kinds = map { $_ => 1 } split / /, $ENV{KINDS};
    %moves = map { $_ => 1 } split / /, $ENV{MOVES};
    # The kinds a filter of hq ls goes with; one without a list goes with any.
    for (split /\n/, $ENV{ONLY}) { my ($flag, $with) = split /\t/; $only{$flag} = { map { $_ => 1 } split / /, $with }; }
    %skill = map { $_ => 1 } split / /, $ENV{SKILLS};
    @retired = map { [split /\t/] } split /\n/, $ENV{RETIRED};
    $count = 0;
  }
  sub bad {
    my ($what) = @_; $count++; my $l = $_; $l =~ s/^\s+//; $l = substr($l, 0, 160); chomp $l;
    my $file = $ARGV; $file =~ s{.*/hq-docs[^/]*/}{};
    print(($ENV{WARN} ? "WARN " : "") . "$file:$.: $what: $l\n");
  }
  $fence = !$fence if /^\s*```/;
  $gone = /^## 19\. Gone/ ? 1 : /^## / ? 0 : $gone;
  if (!/docs: ok/ && !$gone) {
    for my $r (@retired) { bad("\"$r->[0]\" is retired, now $r->[1]") if index($_, $r->[0]) >= 0; }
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
          else { for my $flag (@flags) { bad("hq ls $kind takes no --$flag") if $only{$flag} && !$only{$flag}{$kind}; } }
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
export SCHEMA=$schema RETIRED=$retired KINDS=$kinds MOVES=$moves ONLY=$only SKILLS=${(j: :)skills}
# The user's global HQ section: told, never failed on.
global=~/.claude/CLAUDE.md
if (( ! $# )) && [[ -f $global ]]; then
  sed -n '/^# HQ$/,/^# [^H]/p' $global | sed '$d' >| $work/global-CLAUDE.md
  [[ -s $work/global-CLAUDE.md ]] && WARN=1 perl -ne "$lint" $work/global-CLAUDE.md
fi
perl -ne "$lint" "${files[@]}"
