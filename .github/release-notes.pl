#!perl
# Used by the release workflow. Given the tag being released, checks it matches the
# version in every module and the newest entry in Changes, which must have a date,
# then prints that entry's notes (without the version line) for the GitHub release.
#
#   perl .github/release-notes.pl 1.7
use strict;
use warnings;

my $tag = shift // die "Usage: $0 <tag>\n";
my @problems;

for my $module (qw(lib/Math/Recaman.pm lib/Math/Recaman/SVG.pm lib/Math/Recaman/MIDI.pm)) {
  open(my $fh, '<', $module) or die "Can't read $module: $!\n";
  my ($version) = map { /our \$VERSION = '([^']+)'/ ? $1 : () } <$fh>;
  push @problems, "$module has version " . ($version // 'none') . ", not $tag"
    unless defined $version && $version eq $tag;
}

open(my $fh, '<', 'Changes') or die "Can't read Changes: $!\n";
my ($heading, @notes);
while (my $line = <$fh>) {
  if ($line =~ /^\d/) {
    last if defined $heading;
    $heading = $line;
    next;
  }
  push @notes, $line if defined $heading;
}
if (!defined $heading) {
  push @problems, "Changes has no version entries";
} elsif ($heading !~ /^\Q$tag\E\s+\d{4}-\d\d-\d\d\s*$/) {
  chomp $heading;
  push @problems, "The newest entry in Changes is '$heading', not $tag with a date";
}

die map { "$_\n" } "Not releasing $tag:", @problems if @problems;

pop @notes while @notes && $notes[-1] =~ /^\s*$/;
s/^ {8}// for @notes;
print @notes;
