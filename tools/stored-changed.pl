#!/usr/bin/perl
# The stored members and enum cases added, removed or changed between two copies of a sources folder, a line each:
# "File.swift: Type.member". An incremental build leaves a file that only names such a type on its old layout (T-1079).
# A member is a var or let one level inside a struct, class, actor or enum, not static, and stored: no body, or one that
# follows an `=` or only observes (didSet, willSet); a case one level inside an enum.
# Usage: tools/stored-changed.pl <old folder> <new folder>     exit code 0 when it found one, 1 when none
use strict;
use warnings;
use File::Find;

my ($old, $new) = @ARGV;
die "usage: tools/stored-changed.pl <old folder> <new folder>\n" unless $old && $new && -d $old && -d $new;

my @found;
find({ no_chdir => 1, wanted => sub {
    return unless /\.swift$/;
    my $file = $File::Find::name;
    (my $rel = $file) =~ s/^\Q$new\E\/?//;
    my $before = "$old/$rel";
    return unless -f $before;
    my @diff = `diff -U0 "$before" "$file"`;
    return unless @diff;
    my @was = lines($before);
    my @is = lines($file);
    for (@diff) {
        next unless /^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/;
        my ($a, $b, $c, $d) = ($1, $2 // 1, $3, $4 // 1);
        push @found, member(\@was, $_ - 1, $rel) for $a .. $a + $b - 1;
        push @found, member(\@is, $_ - 1, $rel) for $c .. $c + $d - 1;
    }
}}, $new);

my %seen;
print "$_\n" for grep { !$seen{$_}++ } grep { defined } @found;
exit(@found ? 0 : 1);

sub lines { open my $f, '<', $_[0] or return (); my @l = <$f>; return @l }

# "File.swift: Type.name" when line $i of @$lines declares a stored member or a case, else undef.
sub member {
    my ($lines, $i, $rel) = @_;
    my $line = $lines->[$i] // return undef;
    (my $file = $rel) =~ s/.*\///;
    # An enum with its cases on its own line: `enum Kind: String { case session, reminder }`.
    return "$file: $1 (its cases)" if $line =~ /\benum\s+(\w+)[^{]*\{\s*case\b/;
    my $mods = qr/(?:@\w+(?:\([^)]*\))?\s+|(?:private|fileprivate|internal|public|package|nonisolated|weak|unowned|lazy|final|override)(?:\([a-z]+\))?\s+)*/;
    $line =~ /^(\s*)$mods(var|let|case)\s+`?(\w+)/ or return undef;
    my ($indent, $kind, $name) = (length $1, $2, $3);
    if ($kind ne 'case') {
        my $brace = index($line, '{');
        return undef if $brace >= 0 && !(index($line, '=') >= 0 && index($line, '=') < $brace) && substr($line, $brace) !~ /^\{\s*(didSet|willSet)\b/;
    }
    # The nearest line above with less indentation: the declaration this one is inside.
    for (my $j = $i - 1; $j >= 0; $j--) {
        my $up = $lines->[$j];
        next if $up =~ /^\s*$/ || $up =~ /^\s*(\/\/|\*|\/\*)/;
        $up =~ /^(\s*)/;
        next if length $1 >= $indent;
        return undef unless $up =~ /\b(struct|class|actor|enum)\s+(\w+)/;
        my ($type, $owner) = ($1, $2);
        return undef if $kind eq 'case' && $type ne 'enum';
        return "$file: $owner.$name";
    }
    return undef;
}
