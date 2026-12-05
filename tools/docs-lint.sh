#!/bin/zsh
# Keeps the docs true to the app: every `hq …` command a doc shows (in backticks or a code block) exists with the
# options it uses (checked against `hq help --json` of the test copy), `hq ls` only gets the filters its kind takes,
# a skill a doc names exists, and no doc uses a retired name. And what the docs say of the code: every path, type or
# member in backticks and variable they name exists, every "DESIGN.md §N" or "PLAN.md §N" (docs and code comments) has
# its section, every relative link its file.
# Docs: README.md, CLAUDE.md, PLAN.md, DESIGN.md, ITERATION.md, docs/, the plugin's skills, `hq help` for every command and
# the hook's start text (StartContext.swift). The HQ section of ~/.claude/CLAUDE.md is read too, as warnings:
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
  { print '```'; sed -n '/func startContext/,/^    }/p' "$here/Sources/HQCore/Sessions/StartContext.swift" | grep -o '"[^"]*"' | tr -d '"'; print '```' } >| $work/start-text
  files=("$here"/{README,CLAUDE,PLAN,DESIGN,ITERATION}.md "$here"/docs/**/*.md(N) "$here"/plugin/skills/*/SKILL.md $work/hq-help $work/start-text)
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
  }
'

# What the docs say of the code: a path, a type or member in backticks, a variable, a "DESIGN.md §N" or "PLAN.md §N"
# (in the docs and in the code's comments) and a relative link each exist. DESIGN-HISTORY.md names gone things: links
# and § only there.
structure='
  BEGIN {
    $root = $ENV{ROOT};
    # Sections: DESIGN.md and docs/design/NN-*.md, DESIGN-HISTORY.md for §19; PLAN.md.
    for my $doc (["DESIGN", "DESIGN.md"], ["DESIGN", "docs/DESIGN-HISTORY.md"], ["PLAN", "PLAN.md"]) {
      open my $h, "<", "$root/$doc->[1]" or next;
      while (<$h>) { $sec{$doc->[0]}{$1} = 1 if /^## (\d+)\./ }
    }
    for (glob "$root/docs/design/*.md") { $sec{DESIGN}{$1 + 0} = 1 if m{/(\d+)-[^/]*\.md$} }
    # Every identifier the code, tools and plugin hold; and the § their comments cite.
    for my $f (split /\n/, $ENV{CODE}) {
      open my $h, "<", "$root/$f" or next;
      $id{$_} = 1 for map { s/\.[^.]*$//r } split m{/}, $f;
      while (<$h>) {
        $id{$_} = 1 for /[A-Za-z_][A-Za-z0-9_]*/g;
        while (/\b(DESIGN|PLAN)(?:\.md)? ?§ ?(\d+)/g) { push @cited, [$f, $., $1, $2] }
      }
    }
    # Apple names the code never spells out.
    $id{$_} = 1 for qw(ToolbarSpacer DefaultToolbarItem endUndoGrouping CLAUDE_PLUGIN_ROOT);
    $count = 0;
  }
  sub bad {
    my ($what) = @_; $count++; my $l = $_; $l =~ s/^\s+//; $l = substr($l, 0, 160); chomp $l;
    my $file = $ARGV; $file =~ s{^\Q$root\E/}{};
    print "$file:$.: $what: $l\n";
  }
  sub section {
    my ($doc, $n) = @_;
    bad("no $doc.md §$n") unless $sec{$doc}{$n};
  }
  $gone = /^## 19\. Gone/ ? 1 : /^## / ? 0 : $gone;
  my $history = $gone || $ARGV =~ m{/DESIGN-HISTORY\.md$};
  my $family = $ARGV =~ m{/PLAN\.md$} ? "PLAN" : "DESIGN";
  if (!/docs: ok/) {
    unless ($history) {
      while (m{(?<![\w./~<-])((?:Sources|HQKit|tools|plugin|Vendor|Icon)/[A-Za-z0-9_./+-]*)}g) {
        my $p = $1; $p =~ s/[.,;:]+$//;
        bad("no file $p") unless -e "$root/$p";
      }
      for my $span (/`([^`]+)`/g) {
        next unless $span =~ /^\.?[A-Za-z_]\w*(?:\([^()]*\))?(?:\.[A-Za-z_]\w*(?:\([^()]*\))?)*$/;
        for my $name ($span =~ /([A-Za-z_]\w*)/g) {
          next if length($name) < 4 || $name !~ /[A-Z]/ || $name !~ /[a-z]/ || $name =~ /^(?:NS|UI|CG|CA|WK|UN)[A-Z]/;
          bad("no $name in the code") unless $id{$name};
        }
      }
      while (/\b([A-Z][A-Z0-9]*_[A-Z0-9_]+)\b(?!\.md)/g) { bad("no $1 in the code or tools") unless $id{$1} }
    }
    while (/(?:\b(DESIGN|PLAN)(?:\.md)? ?)?§ ?(\d+)/g) { section($1 // $family, $2) }
    (my $prose = $_) =~ s{`[^`]*`}{}g;
    while ($prose =~ /\]\(([^)\s#]+)(?:#[^)]*)?\)/g) {
      my $link = $1; next if $link =~ /^[a-z]+:/;
      (my $dir = $ARGV) =~ s{/[^/]*$}{};
      bad("no file $link") unless -e "$dir/$link";
    }
  }
  if (eof) { close ARGV; $gone = 0 }
  END {
    for my $c (@cited) {
      my ($f, $line, $doc, $n) = @$c;
      next if $sec{$doc}{$n};
      $count++; print "$f:$line: no $doc.md §$n\n";
    }
    if ($count) { print "FAIL docs-lint: $count names the code no longer has\n"; exit 1 }
  }
'
export SCHEMA=$schema RETIRED=$retired KINDS=$kinds MOVES=$moves ONLY=$only SKILLS=${(j: :)skills}
# The user's global HQ section: told, never failed on.
global=~/.claude/CLAUDE.md
if (( ! $# )) && [[ -f $global ]]; then
  sed -n '/^# HQ$/,/^# [^H]/p' $global | sed '$d' >| $work/global-CLAUDE.md
  [[ -s $work/global-CLAUDE.md ]] && WARN=1 perl -ne "$lint" $work/global-CLAUDE.md
fi
rc=0
perl -ne "$lint" "${files[@]}" || rc=1
docs=(${(M)files:#*.md})
code=$(git -C $here ls-files Sources HQKit tools plugin build.sh Package.swift | grep -v '\.\(png\|svg\|icns\)$')
ROOT=$here CODE=$code perl -ne "$structure" "${docs[@]}" || rc=1
(( rc )) || print "PASS docs-lint"
exit $rc
