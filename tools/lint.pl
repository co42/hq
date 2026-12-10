#!/usr/bin/perl
# HQ's code rules, one table over one walk of Sources. Four lints, each with its own silencer:
# - code: views use DesignKit's tokens and parts, and the house rules review held by hand (CLAUDE.md, Rules; DESIGN.md §9, §12);
# - grid: spacing on the 4 pt grid, no view nudged with offset or position (DESIGN.md, Layout);
# - perf: nothing that redraws every frame, draws through SwiftUI's GPU renderer or makes a formatter per call (DESIGN.md §12, Motion);
# - io: no disk read, wait on a process or question to macOS on the main thread (DESIGN.md, Loading).
# Usage: tools/lint.pl [code|grid|perf|io ...]      (default: all four)
# Silence one line with a reason: // lint: ok <why>, // grid: ok <why>, // perf: ok <why>, // io: ok <why>
use strict;
use warnings;
use File::Find;
use FindBin;

my $root = "$FindBin::Bin/..";
my $src = "Sources";
# Test code: the self-test, the UI test, snapshots, the seed, perf runs and galleries, all in HQTesting, and HQDev, the test copy's main.
my $test = qr{^Sources/HQ(?:Testing|Dev)/};
my $kit = qr{/DesignKit/};
# The model's folders: no view type named there.
my $domain = qr{^Sources/HQCore/(?:Model|Sessions|Notes|GitHub|Agent)/};
# The token files and the faces' own 40-unit art draw on their own grid.
my $ownGrid = qr{/(?:Theme|GridProbes|Ink|Metric|Motion|Scale)\.swift$|Art\.swift$};
my $never = qr{^$};
# Where a spacing or a size goes: padding, spacing, width, height and corner radius arguments.
my $label = qr/(?:\.padding\((?:\.\w+|\[[^\]]*\])?,?\s*|(?<![\w.])(?:spacing|(?:min|max|ideal)(?:Width|Height)|width|height|cornerRadius):\s*)/;
our %c;
# Each file's @FocusState names, for the focus rule.
my %focusNames;
# The views' types, read from Views/ before the walk: Views, view modifiers, AppKit views and their coordinators.
my %viewTypes;

# Each rule: [lint, include, exclude, test, message]. A test reads $_ (the line without its comment) and %c: `code`, the
# same with its strings emptied, `path`, and `main`, true where the line runs on the main thread. It returns the hits'
# details, or a true value with no detail.
my @rules = (
  [code => qr//, $never, sub { /override var isFlipped/ && !/nonisolated/ }, "isFlipped must be nonisolated"],
  [code => qr//, $never, sub { /\b(?:addCursorRect|resetCursorRects)\b/ }, "a cursor rect: use a tracking area"],
  [code => qr//, qr{/(?:LinkText|MarkdownTable)\.swift$|$test}, sub { /\bpointingHand\b|\.pointerStyle\(/ }, "a pointing hand outside a text link"],
  [code => qr//, qr{/Views/Markdown/Markdown(?:Surface|View|Editor)\.swift$|$test}, sub { /\b(?:MarkdownView|MarkdownEditor)\(/ }, "markdown outside MarkdownSurface"],
  [code => qr//, qr{/Views/Markdown/Markdown(?:Surface|View|Editor)\.swift$|$test}, sub { /axis:\s*\.vertical/ }, "a multi-line field: use MarkdownField"],
  [code => qr//, qr{/Setup\.swift$}, sub { /\b(?:CGRequestPostEventAccess|CGRequestListenEventAccess|CGRequestScreenCaptureAccess|kAXTrustedCheckOptionPrompt|AXIsProcessTrustedWithOptions)\b|\.post\(tap:|\.postToPid\(/ }, "a call that can prompt for a permission outside Setup"],
  [code => qr//, $never, sub {
    # A file's @FocusState names, as the walk meets them: its properties come before the body that sets them.
    $focusNames{$c{path}}{$1} = 1 if /\@FocusState\b.*?\bvar (\w+)/;
    my $names = join '|', '[a-z]*[Ff]ocus(?:ed)?', keys %{$focusNames{$c{path}} // {}};
    /\.(?:onAppear|task) \{[^}]*\b(?:$names)(?:\.wrappedValue)? = /
  }, "focus set on appear: use .onInWindow, SwiftUI drops it before the field is in its window"],
  [code => qr//, $never, sub { /\bNSPasteboard\.general\b/ }, "the system pasteboard: use Pasteboard.board"],
  [code => qr//, qr{/(?:World|Terminal|Ghostty)\.swift$|$test}, sub { $c{code} =~ /\bGhostty\.((?:focus|focusedTTY|newTab|type|press|close|terminals|waitForPrompt)\(|access\(ask:)/ ? ($1 =~ s{\(.*}{}r) : () }, "a Ghostty call outside the world: only World and TerminalAction's run take it off the main thread"],
  [code => qr//, qr{/World\.swift$|$test}, sub { $c{code} =~ /\bNSWorkspace\.shared\.(open\w*|activateFileViewerSelecting|selectFile)\(/ ? $1 : () }, "an app opened outside the world: a link, an app or a file goes through world.open or world.reveal, which a test copy records"],
  [code => qr//, qr{$kit|$test}, sub { /\bNSHostingView\(/ }, "a hosted SwiftUI root outside DesignKit: use HostedRoot"],
  [code => qr//, qr{/(?:HoverPlate|Ink)\.swift$}, sub { /\bInk\.plate(?:Pressed)?\b/ }, "the plate color outside HoverPlate"],
  [code => qr//, qr{$kit|$test}, sub { /\b(?:NS)?Color\((?:red|white|hue|srgbRed|calibratedRed):/ }, "a raw color"],
  [code => qr//, qr{/DesignKit/Theme/|Art\.swift$|$test}, sub { $c{code} =~ /\b0x[0-9A-Fa-f]{6}\b|\bSRGB\((?:hex: *\d|red: *[\d.])|srgbRed: *[\d.]|\bFont\.custom\(|\bNSFont\(name:|\bfamily: *"/ }, "a color or a face named outside its theme: add it to ThemeSpec, in DesignKit/Theme/"],
  [code => qr//, qr{$kit|$test}, sub { /\.(?:system|monospacedSystemFont)\((?:size|ofSize):/ }, "a raw font size"],
  [code => qr//, qr{$kit|$test|/App/Commands\.swift$}, sub { $c{code} =~ /(?<![\w.])Picker\(/ }, "a pop-up in a window: use PopUp, in the text color (a menu's Picker: // lint: ok menu)"],
  [code => qr//, qr{$kit|$test}, sub { $c{code} =~ /\.buttonStyle\(\.(?:bordered|borderedProminent|borderless|glass|glassProminent)\)/ }, "a system button style in a window: use pushButton(), groupAction(), mainButton() or RowIconButton, in the text color"],
  [code => qr//, qr{$kit|$test}, sub { $c{code} =~ /\bNSTextField(?:Cell)?\(|\b(?:class|struct)\s+\w+\s*:\s*NSTextField(?:Cell)?\b|\.draw\((?:at|with):/ }, "AppKit text outside DesignKit's text parts: use KitField, or TextLine.draw"],
  [code => qr//, qr{$kit|$test}, sub { $c{code} =~ /\[\.font:|^\s*\.font:\s|(?<![\w.])\w+\.font\s*=(?!=)|addAttributes?\(\.font\b/ && $c{code} !~ /\bTextLine\./ }, "an AppKit font outside DesignKit's text parts: set it through TextLine.attributes or a KitField's kitType"],
  [code => qr//, qr{$kit|$test}, sub { /\.monospacedDigit\(\)|\bmonospacedDigitSystemFont\b/ }, "digits alone in mono: numbers take the mono face, KitType.meta or Text(numbers:in:)"],
  [code => qr//, $test, sub { /\b(?:Text|Button|Label|Section|Menu|Toggle|LabeledContent)\((?:[^"]*\?\s*)?"[^"]*(?:T-|#)\\\((?!String\()/ }, "an identifier in localized text: a key or a PR's number groups its digits (5 849); use Text(numbers:in:) or String(n)"],
  [code => qr//, qr{$kit|$test}, sub { /(?:systemName|systemSymbolName):\s*"/ }, "an SF Symbol by name"],
  [code => qr//, qr{$kit|$test}, sub { /\.(?:easeIn|easeOut|easeInOut|linear|spring|smooth)\(duration:/ }, "a raw animation"],
  [code => qr//, qr{$kit|$test}, sub { /onTapGesture\(count:\s*2/ }, "a double-click outside SelectOpen: use opensOnDoubleClick"],
  [code => qr//, qr{$kit|$test}, sub { /\bInk\.hover\b(?!\.ns)/ && !/Radius\.row/ }, "a hover fill on a control: use .hoverPlate"],
  [code => $kit, $never, sub { $c{code} =~ /\b(AppModel|SessionItem|RoleItem|WaitingItem)\b|\b((?:Store|Prefs)\.)/ ? ($1 // $2) : () }, "the model in DesignKit: a part takes values"],
  [code => $domain, $never, sub { my @v = grep { $viewTypes{$_} } $c{code} =~ /\b([A-Z]\w+)\b/g; @v ? @v : () }, "a view type in the model's folders"],
  [code => qr//, qr{/Probes/|$test}, sub { $c{code} =~ /\b(UITest|SelfTest|Snapshot|SeedData|PerfOpen|PerfPage|KitGallery|TestHooks)\b/ ? $1 : () }, "test code in the app: it joins through Probes/"],
  [code => qr//, $never, sub { $c{code} =~ /\b(?:NS|set|is)?[Aa]ccessibility(?!DisplayShouldIncreaseContrast|HighContrast)\w*/ }, "VoiceOver code: HQ has none (DESIGN.md §19)"],
  [code => $test, qr{/TestWindow\.swift$}, sub { /\bNS(?:Window|Panel)\(/ }, "a window a test makes: use TestWindow, which the window check leaves out"],
  [code => qr//, qr{/(?:ItemMenus|DropMenu)\.swift$|$test}, sub { /\.popUp\(positioning:|\bpopUpContextMenu\(/ }, "a menu popped up on its own: use FaceMenu.show, which the UI test captures"],
  [code => $test, qr{/Support/(?:UITest\+)?Driver\.swift$}, sub { /\b(?:outline|table)\.(?:rightMouseDown|mouseDown)\(with:/ }, "a press handed to an outline: use ui.press, which fails by name when it lands off its target"],
  [code => qr//, $test, sub { /"(SessionStart|UserPromptSubmit|PreToolUse|PostToolUse|PostToolUseFailure|PermissionRequest|Elicitation|Notification|Stop|StopFailure|PreCompact|PostCompact|SessionEnd)"/ ? $1 : () }, "a hook event's name as text: use HookEvent.Name"],
  [grid => qr//, $ownGrid, \&Lint::offGrid, "off grid"],
  [grid => qr//, $ownGrid, \&Lint::offScale, "off the spacing scale"],
  [grid => qr//, $ownGrid, sub { $c{code} =~ /\.offset\(/ }, "offset"],
  [grid => qr//, $ownGrid, sub { $c{code} =~ /\.position\(/ }, "position"],
  [perf => qr//, $never, sub { grep { $c{code} =~ /\b$_\b/ } qw(TimelineView Canvas MeshGradient phaseAnimator keyframeAnimator repeatForever drawingGroup displayLink CADisplayLink ImageRenderer) }, "redraws on its own or draws on the GPU"],
  [perf => qr//, $test, sub { $c{code} =~ /\b(\w+Formatter)\(\)/ && !/\bstatic let\b/ ? $1 : () }, "a formatter made on each call, as once per row: keep one in a static let"],
  # io: a disk read or a wait on the main thread, HQFiles' readers by name (Claude Code's files and processes, git, a page's title).
  [io => qr//, $test, sub { $c{main} && $c{code} =~ /(String\(contentsOf|Data\(contentsOf|contentsOfFile|contentsOfDirectory|waitUntilExit|readDataToEndOfFile|AEDeterminePermissionToAutomateTarget|Ghostty\.access\(|pluginInstalled\(\)|Vault\.body\(|enumerator\(at|ClaudeModel\.(?:usage\(|defaults\(settings)|GitInfo\.(?:describe|origin)\(|TranscriptTitle\.(?:read|lastRename)\(|TranscriptInterrupt\.read\(|ClaudeSessionFile\.(?:sessionID|status)\(|ClaudeVersion\.installed\(|title\(ofPage)/ ? $1 : () }, "reads the disk or waits on the main thread"],
);
my %silencer = (code => "lint", grid => "grid", perf => "perf", io => "io");
my %about = (code => "lines break a house rule", grid => "lines off the grid", perf => "lines redraw on their own, draw on the GPU or make a formatter per call", io => "lines read the disk or wait on the main thread");

my @lints = @ARGV ? @ARGV : qw(code grid perf io);
for (@lints) { die "lint.pl: no lint named $_ (code, grid, perf, io)\n" unless $silencer{$_} }
my %on = map { $_ => 1 } @lints;
my %count = map { $_ => 0 } @lints;

my @files;
find({ no_chdir => 1, wanted => sub { push @files, $_ if /\.swift$/ } }, "$root/$src");
for my $file (grep { m{/Views/} } @files) {
  open my $in, "<", $file or die "lint.pl: $file: $!\n";
  while (<$in>) {
    next unless /^\s*(?:(?:private|fileprivate|final)\s+)*(?:struct|class)\s+(\w+)(?:<[^>]*>)?\s*:\s*([^{]*)/;
    my ($name, $conforms) = ($1, $2);
    $viewTypes{$name} = 1 if $conforms =~ /\b(?:View|ViewModifier|NSViewRepresentable|NS\w*View|NSViewController)\b/ || $name =~ /Coordinator$/;
  }
  close $in;
}
for my $file (sort @files) {
  (my $path = $file) =~ s{^\Q$root\E/}{};
  my @mine = grep { $on{$_->[0]} && $path =~ $_->[1] && $path !~ $_->[2] } @rules;
  next unless @mine;
  open my $in, "<", $file or die "lint.pl: $file: $!\n";
  my $main = Lint::MainThread->new;
  while (my $line = <$in>) {
    (my $text = $line) =~ s{("(?:[^"\\]|\\.)*")|//.*}{$1 // ""}ge;
    (my $code = $text) =~ s/"(?:[^"\\]|\\.)*"/""/g;
    local %c = (code => $code, path => $path, main => $main->line($code));
    my %hits;
    for my $rule (@mine) {
      my ($lint, undef, undef, $check, $message) = @$rule;
      next if $line =~ /\Q$silencer{$lint}\E: ok/;
      local $_ = $text;
      my @found = $check->();
      next unless @found && $found[0];
      my @detail = grep { $_ ne "1" } @found;
      push @{$hits{$lint}}, @detail ? "$message [" . join(", ", @detail) . "]" : $message;
    }
    for my $lint (sort keys %hits) {
      $count{$lint}++;
      (my $shown = $line) =~ s/^\s+//;
      print "$path:$.: $lint: ", join(", ", @{$hits{$lint}}), ": $shown";
    }
  }
  close $in;
}
my $failed = 0;
for (@lints) {
  if ($count{$_}) { print "FAIL $_: $count{$_} $about{$_}\n"; $failed = 1 } else { print "PASS $_\n" }
}
exit $failed;

package Lint;

# Spacing and size numbers off the 4 pt grid: 0, 1, 2 and multiples of 4 pass.
sub offGrid {
  my @bad;
  my $code = $main::c{code};
  while ($code =~ /$label(-?\d+(?:\.\d+)?)\b/g) {
    my $n = $1;
    push @bad, $n unless $n == 0 || $n == 1 || $n == 2 || ($n == int($n) && $n % 4 == 0);
  }
  return @bad;
}

# A spacing token moved off the scale: Space.xs + 2 is no step of it, Space.xs + 4 is. Metric sizes are tokens of their own.
sub offScale {
  my @bad;
  my $code = $main::c{code};
  while ($code =~ /$label([^,()]*)/g) {
    my $argument = $1;
    while ($argument =~ /(Space\.\w+\s*[-+]\s*(\d+(?:\.\d+)?))\b/g) {
      push @bad, $1 unless $2 == int($2) && $2 % 4 == 0;
    }
  }
  return @bad;
}

package Lint::MainThread;

# Where a file's lines run: a block off the main thread (nonisolated, Task.detached, a queue) or back on it inside one
# (DispatchQueue.main, MainActor), until its braces close. An attribute before its brace (@MainActor, then the func on
# the next lines) holds until the brace opens, or until a line ends its declaration without one.
sub new { bless { depth => 0, blocks => [], line => 0 }, shift }

sub line {
  my ($self, $code) = @_;
  my $blocks = $self->{blocks};
  my $n = ++$self->{line};
  my $parens = (() = $code =~ /\(/g) - (() = $code =~ /\)/g);
  # [depth, off main, opened, line, parens open since]
  if (@$blocks && !$blocks->[-1][2] && $blocks->[-1][3] < $n) {
    $blocks->[-1][4] += $parens;
    pop @$blocks if $code !~ /\{/ && $blocks->[-1][4] <= 0;
  }
  if ($code =~ /DispatchQueue\.main\.async|MainActor\.(?:run|assumeIsolated)|\@MainActor/) { push @$blocks, [$self->{depth}, 0, 0, $n, $parens] }
  elsif ($code =~ /\bnonisolated\b|Task\.detached|readDiskText|\.async(?:After)?\s*(?:\(|\{)|NoteWriter\.run/) { push @$blocks, [$self->{depth}, 1, 0, $n, $parens] }
  my $main = !(@$blocks && $blocks->[-1][1]);
  $self->{depth} += () = $code =~ /\{/g;
  $self->{depth} -= () = $code =~ /\}/g;
  $blocks->[-1][2] = 1 if @$blocks && $code =~ /\{/;
  pop @$blocks while @$blocks && $blocks->[-1][2] && $self->{depth} <= $blocks->[-1][0];
  return $main;
}
