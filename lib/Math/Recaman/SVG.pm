package Math::Recaman::SVG;

use 5.010;
use strict;
use warnings;

use Carp qw(croak);

our $VERSION = '1.7';

our %COLORS = map { split ' ' } <DATA>; # standard SVG named colors from the DATA section
close DATA;

our %DEFAULTS = (
  'animation'    => 'static',
  'stride'       => 15,
  'first-color'  => 'black',
  'second-color' => 'blue',
  'color-mode'   => 'alternate',
  'stroke-width' => 3,
  'side-choice'  => 'over-under',
  'arc-style'    => 'semicircle',
  'max-width'    => 1_000_000,
  'duration'     => 500,
  'pause'        => 0,
);
my %ANIMATION_ONLY = map { $_ => 1 } qw(duration pause);

=encoding utf8

=head1 NAME

Math::Recaman::SVG - draw a number sequence as arcs over a number line in SVG

=head1 SYNOPSIS

    use Math::Recaman qw(recaman);
    use Math::Recaman::SVG;

    my $svg = Math::Recaman::SVG->render(
        sequence => \&recaman,
        target   => 60,
        flags    => { animation => 'animated', 'side-choice' => 'alternate', duration => '250ms' },
    );

=head1 DESCRIPTION

Draws each step of a sequence as an arc from the number it starts at to the number it ends at,
over a number line, in the style of the well known pictures of Recamán's sequence.

Needs the L<SVG> module from CPAN.

=head1 METHODS

=head2 render %options

Returns the SVG document as a string. Takes these options:

=over 4

=item sequence

A code reference to a sequence function which takes a target and a callback, such as
L<Math::Recaman/recaman> or L<Math::Recaman/recaman_a008336>. Required.

=item target

How many numbers of the sequence to draw. Required.

=item comment

Optional text to put in a comment at the top of the SVG.

=item flags

A hash reference of drawing options, as documented under C<FLAGS> in L<recaman>:
C<animation>, C<stride>, C<first-color>, C<second-color>, C<color-mode>,
C<stroke-width>, C<side-choice>, C<arc-style> and C<max-width>, plus
C<duration> and C<pause> when C<animation> is C<animated>.
An unknown flag, or one with an invalid value, is an error.

C<animation> is C<static> (the default), or C<animated> to have each arc draw itself in turn,
from its origin to its destination.

=back

=cut

sub render {
  my $class = shift;
  my %opts  = @_;
  my $func     = $opts{sequence} or croak "No sequence given";
  my $target   = $opts{target};
  my %given    = %{ $opts{flags} || {} };

  require SVG;
  SVG->import(); # SVG only sets up its element methods (line, circle, path...) on import

  for my $flag (sort keys %given) {
    croak "Unknown flag '$flag'" unless exists $DEFAULTS{$flag};
  }
  my %flags    = (%DEFAULTS, %given);
  my $animated = _choice('animation', $flags{animation}, qw(static animated)) eq 'animated';
  for my $flag (sort keys %given) {
    croak "The '$flag' flag only applies with animation=animated" if $ANIMATION_ONLY{$flag} && !$animated;
  }

  my $stride       = _positive('stride',       $flags{stride});
  my $stroke_width = _positive('stroke-width', $flags{'stroke-width'});
  my $max_width    = _positive('max-width',    $flags{'max-width'});
  my $side_choice  = _side_choice($flags{'side-choice'});
  my $streamlined  = _choice('arc-style',  $flags{'arc-style'},  qw(semicircle streamlined)) eq 'streamlined';
  my $gradient     = _choice('color-mode', $flags{'color-mode'}, qw(alternate gradient))    eq 'gradient';
  my $duration     = _parse_ms('duration', $flags{duration});
  my $pause        = _parse_ms('pause',    $flags{pause}, 1);

  my $first_color  = _color($flags{'first-color'},  $gradient);
  my $second_color = _color($flags{'second-color'}, $gradient);

  # Collect each step of the sequence as an arc from the previous number to this one
  my $arcs    = arcs($func, $target);
  my $max_num = 0;
  for my $arc (@$arcs) {
    $max_num = $arc->{to} if $arc->{to} > $max_num;
  }

  # Create Canvas
  my $max_radius = 0;
  for my $arc (@$arcs) {
    $arc->{radius} = abs($arc->{to}-$arc->{from})*$stride/2;
    $max_radius    = $arc->{radius} if $arc->{radius} > $max_radius;
  }
  my $width  = ($max_num+2)*$stride;
  my $height = ($max_radius+$stride)*2;
  croak "The SVG would be $width pixels wide, more than the max-width of $max_width: "
       ."draw fewer numbers, use a smaller stride or raise max-width"
    if $width > $max_width;

  my $y   = $height/2;
  my $svg = SVG->new(width => $width, height => $height);
  $svg->comment($opts{comment}) if defined $opts{comment};

  # Draw main line
  $svg->line(
      id => 'mainline',
      x1 => $stride,
      y1 => $y,
      x2 => $width-$stride,
      y2 => $y,
      stroke => 'black',
      fill   => 'none',
      'stroke-width' => 2,
  );

  # Draw a dot for every number up to the largest one we reached
  $svg->circle(
      id => "circle_$_",
      cx => ($_+1)*$stride,
      cy => $y,
      r  => 2
  ) for (0..$max_num);

  # Draw the arcs, each one starting at the previous number and ending at the next
  my $count = 0;
  foreach my $arc (@$arcs) {
    my $from    = ($arc->{from}+1)*$stride;
    my $to      = ($arc->{to}+1)*$stride;
    my $radius  = $arc->{radius};
    my $up      = $arc->{to} > $arc->{from};
    my $over    = ($side_choice eq 'alternate') ? ($count % 2 == 0) : $up;

    my $path;
    if ($streamlined) {
      my $top = ($over) ? $y-$radius : $y+$radius;
      my $mid = ($from+$to)/2;
      $path   = "M $from,$y C $from,$y $mid,$top $to,$y";
    } else {
      # In SVG's y-down coordinates a sweep flag of 1 goes clockwise,
      # which is over the top when heading right and underneath when heading left.
      my $sweep = ($over xor !$up) ? 1 : 0;
      $path     = "M $from,$y A $radius,$radius 0 0 $sweep $to,$y";
    }

    my $color = ($up) ? $second_color : $first_color;
    $color    = _gradient_color($first_color, $second_color, $radius/$y) if $gradient;

    my %style = (
        stroke         => $color,
        fill           => 'none',
        'stroke-width' => $stroke_width,
    );
    # Normalise the path length to 1 so that a dash offset of 1 hides the arc
    # and animating the offset to 0 draws it from its origin to its destination.
    %style = (%style, pathLength => 1, 'stroke-dasharray' => 1, 'stroke-dashoffset' => 1) if $animated;

    my $p = $svg->path(id => "arc_$count", d => $path, %style);
    $p->tag('animate',
      attributeName => 'stroke-dashoffset',
      from  => 1,
      to    => 0,
      begin => ($count*($duration+$pause)).'ms',
      dur   => $duration.'ms',
      fill  => 'freeze',
    ) if $animated;
    $count++;
  }
  return $svg->xmlify;
}

=head2 arcs <sequence> <target>

Returns an array reference of the steps of the sequence which move, each a hash reference
with C<from> and C<to> keys. The numbers are plain Perl numbers even if the sequence
produced L<Math::BigInt> objects.

=cut

sub arcs {
  my $func   = shift;
  my $target = shift;
  my @arcs;
  my $prev;
  $func->($target, sub {
    my $num = shift;
    $num = $num->numify if ref $num; # e.g. Math::BigInt, which SVG can't use
    push @arcs, { from => $prev, to => $num } if defined $prev && $num != $prev;
    $prev = $num;
  });
  return \@arcs;
}

sub _choice {
  my $name   = shift;
  my $value  = lc shift;
  my @values = @_;
  return $value if grep { $_ eq $value } @values;
  croak "Unknown $name '$value': use ".join(' or ', map { "'$_'" } @values);
}

sub _side_choice {
  my $choice = lc shift;
  return 'over-under' if $choice eq 'over-under' || $choice eq 'backwards';
  return 'alternate'  if $choice eq 'alternate'  || $choice eq 'mod';
  croak "Unknown side-choice '$choice': use 'over-under' or 'alternate'";
}

sub _positive {
  my $name  = shift;
  my $value = shift;
  croak "Invalid $name '$value': it must be a number greater than 0"
    unless $value =~ m!^\s*(?:\d+(?:\.\d*)?|\.\d+)\s*$! && $value > 0;
  return 0+$value;
}

sub _parse_ms {
  my $name     = shift;
  my $value    = shift;
  my $can_be_0 = shift;
  my ($num, $unit) = ($value =~ m!^\s*(\d+(?:\.\d*)?|\.\d+)\s*(ms|s)?\s*$!i)
    or croak "Invalid $name '$value': give a time such as 500, 500ms or 0.5s";
  my $ms = (lc($unit || 'ms') eq 's') ? $num*1000 : 0+$num;
  croak "Invalid $name '$value': it must be more than 0" unless $ms > 0 || $can_be_0;
  return $ms;
}

# Turn a color name or hex color into #rrggbb.
# Anything else is passed through as is, unless we need to work out a gradient from it.
sub _color {
  my $color    = shift;
  my $gradient = shift;
  return $COLORS{lc $color} if $COLORS{lc $color};
  return "#$1" if $color =~ m!^#?([[:xdigit:]]{6})$!;
  return "#".join('', map { $_ x 2 } split //, $1) if $color =~ m!^#([[:xdigit:]]{3})$!;
  if ($color =~ m!^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$!i && $1 < 256 && $2 < 256 && $3 < 256) {
    return sprintf("#%.2x%.2x%.2x", $1, $2, $3);
  }
  croak "Can't make a gradient from the color '$color': use a named color, #rgb, #rrggbb or rgb(r, g, b)"
    if $gradient;
  return $color;
}

sub _gradient_color {
  my $start = shift;
  my $end   = shift;
  my $frac  = shift;

  my @start = map { hex } ($start =~ m!^#(..)(..)(..)$!);
  my @end   = map { hex } ($end   =~ m!^#(..)(..)(..)$!);

  return sprintf("#%.2x%.2x%.2x", map { int($start[$_]+(($end[$_]-$start[$_])*$frac)+0.5) } 0..2);
}

=head1 AUTHOR

Simon Wistow, C<< <simon at thegestalt.org> >>

=head1 LICENSE AND COPYRIGHT

This software is Copyright (c) 2024 by Simon Wistow.

This is free software, licensed under:

  The Artistic License 2.0 (GPL Compatible)

=cut

1;

__DATA__
aliceblue #F0F8FF
antiquewhite #FAEBD7
aqua #00FFFF
aquamarine #7FFFD4
azure #F0FFFF
beige #F5F5DC
bisque #FFE4C4
black #000000
blanchedalmond #FFEBCD
blue #0000FF
blueviolet #8A2BE2
brown #A52A2A
burlywood #DEB887
cadetblue #5F9EA0
chartreuse #7FFF00
chocolate #D2691E
coral #FF7F50
cornflowerblue #6495ED
cornsilk #FFF8DC
crimson #DC143C
cyan #00FFFF
darkblue #00008B
darkcyan #008B8B
darkgoldenrod #B8860B
darkgray #A9A9A9
darkgreen #006400
darkgrey #A9A9A9
darkkhaki #BDB76B
darkmagenta #8B008B
darkolivegreen #556B2F
darkorange #FF8C00
darkorchid #9932CC
darkred #8B0000
darksalmon #E9967A
darkseagreen #8FBC8F
darkslateblue #483D8B
darkslategray #2F4F4F
darkslategrey #2F4F4F
darkturquoise #00CED1
darkviolet #9400D3
deeppink #FF1493
deepskyblue #00BFFF
dimgray #696969
dimgrey #696969
dodgerblue #1E90FF
firebrick #B22222
floralwhite #FFFAF0
forestgreen #228B22
fuchsia #FF00FF
gainsboro #DCDCDC
ghostwhite #F8F8FF
gold #FFD700
goldenrod #DAA520
gray #808080
green #008000
greenyellow #ADFF2F
grey #808080
honeydew #F0FFF0
hotpink #FF69B4
indianred #CD5C5C
indigo #4B0082
ivory #FFFFF0
khaki #F0E68C
lavender #E6E6FA
lavenderblush #FFF0F5
lawngreen #7CFC00
lemonchiffon #FFFACD
lightblue #ADD8E6
lightcoral #F08080
lightcyan #E0FFFF
lightgoldenrodyellow #FAFAD2
lightgray #D3D3D3
lightgreen #90EE90
lightgrey #D3D3D3
lightpink #FFB6C1
lightsalmon #FFA07A
lightseagreen #20B2AA
lightskyblue #87CEFA
lightslategray #778899
lightslategrey #778899
lightsteelblue #B0C4DE
lightyellow #FFFFE0
lime #00FF00
limegreen #32CD32
linen #FAF0E6
magenta #FF00FF
maroon #800000
mediumaquamarine #66CDAA
mediumblue #0000CD
mediumorchid #BA55D3
mediumpurple #9370DB
mediumseagreen #3CB371
mediumslateblue #7B68EE
mediumspringgreen #00FA9A
mediumturquoise #48D1CC
mediumvioletred #C71585
midnightblue #191970
mintcream #F5FFFA
mistyrose #FFE4E1
moccasin #FFE4B5
navajowhite #FFDEAD
navy #000080
oldlace #FDF5E6
olive #808000
olivedrab #6B8E23
orange #FFA500
orangered #FF4500
orchid #DA70D6
palegoldenrod #EEE8AA
palegreen #98FB98
paleturquoise #AFEEEE
palevioletred #DB7093
papayawhip #FFEFD5
peachpuff #FFDAB9
peru #CD853F
pink #FFC0CB
plum #DDA0DD
powderblue #B0E0E6
purple #800080
red #FF0000
rosybrown #BC8F8F
royalblue #4169E1
saddlebrown #8B4513
salmon #FA8072
sandybrown #F4A460
seagreen #2E8B57
seashell #FFF5EE
sienna #A0522D
silver #C0C0C0
skyblue #87CEEB
slateblue #6A5ACD
slategray #708090
slategrey #708090
snow #FFFAFA
springgreen #00FF7F
steelblue #4682B4
tan #D2B48C
teal #008080
thistle #D8BFD8
tomato #FF6347
turquoise #40E0D0
violet #EE82EE
wheat #F5DEB3
white #FFFFFF
whitesmoke #F5F5F5
yellow #FFFF00
yellowgreen #9ACD32
