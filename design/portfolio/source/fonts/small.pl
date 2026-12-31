#!/usr/bin/perl
# Makes a small WOFF of a TrueType font for a page: only the outlines of the characters that a page of Latin text needs (and of what the
# font puts in their place, such as lining figures); kerning and features stay. usage: perl small.pl EBGaramond-SemiBold.ttf out.woff
use strict; use warnings; use Compress::Zlib;
my ($in, $out) = @ARGV; die "usage: perl small.pl in.ttf out.woff\n" unless $out;
open my $h, '<:raw', $in or die "$in: $!\n"; my $d = do { local $/; <$h> }; close $h;
my (%t, @order); for (0 .. unpack('n', substr $d, 4, 2) - 1) { my ($tag, $sum, $o, $l) = unpack 'a4N3', substr $d, 12 + 16 * $_, 16; $t{$tag} = substr $d, $o, $l; push @order, $tag }
sub u16 { unpack 'n', substr $_[0], $_[1], 2 } sub s16 { my $v = u16(@_); $v > 32767 ? $v - 65536 : $v } sub u32 { unpack 'N', substr $_[0], $_[1], 4 }
# characters to glyphs, table format 4
my $c = $t{cmap}; my $s; for (0 .. u16($c, 2) - 1) { my $o = u32($c, 8 + 8 * $_); $s = $o if u16($c, $o) == 4 } die "no cmap 4\n" unless defined $s;
my $n = u16($c, $s + 6); my $glyph = sub { my $code = shift; for (my $i = 0; $i < $n; $i += 2) { next if $code > u16($c, $s + 14 + $i); my $from = u16($c, $s + 16 + $n + $i); return 0 if $code < $from; my $p = $s + 16 + 3 * $n + $i; my ($add, $r) = (u16($c, $s + 16 + 2 * $n + $i), u16($c, $p)); return ($code + $add) & 65535 unless $r; my $g = u16($c, $p + $r + 2 * ($code - $from)); return $g ? ($g + $add) & 65535 : 0 } 0 };
my %keep = (0 => 1); $keep{$glyph->($_)} = 1 for 0x20 .. 0x7e, 0xa0 .. 0xff, 0x2013, 0x2014, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2026, 0xd7;
# what lnum, liga, kern and the like may put in their place: every single and ligature substitution whose input is kept, for a few features
my $G = $t{GSUB}; my ($F, $L) = (u16($G, 6), u16($G, 8)); my %look; for (0 .. u16($G, $F) - 1) { my $tag = substr $G, $F + 2 + 6 * $_, 4; next unless $tag =~ /^(lnum|liga|ccmp|locl)$/; my $f = $F + u16($G, $F + 6 + 6 * $_); $look{u16($G, $f + 4 + 2 * $_)} = 1 for 0 .. u16($G, $f + 2) - 1 }
for my $round (1 .. 2) { for my $l (map { $L + u16($G, $L + 2 + 2 * $_) } keys %look) { for (0 .. u16($G, $l + 4) - 1) { my $p = $l + u16($G, $l + 6 + 2 * $_); my $kind = u16($G, $l); if ($kind == 7) { $kind = u16($G, $p + 2); $p += u32($G, $p + 4) } next unless $kind == 1 || $kind == 4;
  my $q = $p + u16($G, $p + 2); my @in; if (u16($G, $q) == 1) { push @in, u16($G, $q + 4 + 2 * $_) for 0 .. u16($G, $q + 2) - 1 } else { for (0 .. u16($G, $q + 2) - 1) { my $r = $q + 4 + 6 * $_; push @in, u16($G, $r) .. u16($G, $r + 2) } }
  for my $i (0 .. $#in) { next unless $keep{$in[$i]}; if ($kind == 1) { $keep{u16($G, $p) == 1 ? ($in[$i] + s16($G, $p + 4)) & 65535 : u16($G, $p + 6 + 2 * $i)} = 1 } else { my $set = $p + u16($G, $p + 6 + 2 * $i); for (0 .. u16($G, $set) - 1) { my $lig = $set + u16($G, $set + 2 + 2 * $_); my $all = 1; $all &&= $keep{u16($G, $lig + 4 + 2 * $_)} for 0 .. u16($G, $lig + 2) - 2; $keep{u16($G, $lig)} = 1 if $all } } } } } }
# outlines: the others become empty; parts of composite glyphs are kept too
my $long = u16($t{head}, 50); my $many = u16($t{maxp}, 4); my $at = sub { $long ? u32($t{loca}, 4 * $_[0]) : 2 * u16($t{loca}, 2 * $_[0]) };
my @todo = keys %keep; while (defined(my $g = shift @todo)) { my ($a, $b) = ($at->($g), $at->($g + 1)); next if $a == $b || s16($t{glyf}, $a) >= 0; my $p = $a + 10; while (1) { my ($f, $child) = (u16($t{glyf}, $p), u16($t{glyf}, $p + 2)); unless ($keep{$child}++) { push @todo, $child } $p += 4 + ($f & 1 ? 4 : 2) + ($f & 8 ? 2 : $f & 64 ? 4 : $f & 128 ? 8 : 0); last unless $f & 32 } }
my ($glyf, $loca) = ('', ''); for my $g (0 .. $many) { $loca .= pack 'N', length $glyf; next if $g == $many || !$keep{$g}; my $x = substr $t{glyf}, $at->($g), $at->($g + 1) - $at->($g); $glyf .= $x . "\0" x (-length($x) % 4) }
$t{glyf} = $glyf; $t{loca} = $loca; substr($t{head}, 50, 2) = pack 'n', 1; substr($t{post}, 0, 4) = pack 'N', 0x30000; $t{post} = substr $t{post}, 0, 32; @order = sort grep { !/^(STAT|DSIG)$/ } @order;
# WOFF 1.0
sub sum { my $x = $_[0] . "\0" x (-length($_[0]) % 4); my $v = 0; $v = ($v + $_) % 4294967296 for unpack 'N*', $x; $v }
substr($t{head}, 8, 4) = pack 'N', 0; my $k = @order; my $sfnt = 12 + 16 * $k; my $e = 0; $e++ while 2 ** ($e + 1) <= $k; my $file = pack('Nnnnn', 0x10000, $k, 16 * 2 ** $e, $e, 16 * ($k - 2 ** $e)); my ($pos, $dir) = ($sfnt, ''); for (@order) { $dir .= pack 'a4N3', $_, sum($t{$_}), $pos, length $t{$_}; $pos += length($t{$_}) + (-length($t{$_}) % 4) } my $total = sum($file . $dir); $total = ($total + sum($t{$_})) % 4294967296 for @order; substr($t{head}, 8, 4) = pack 'N', (0xB1B0AFBA - $total) % 4294967296;
my ($body, $list, $o) = ('', '', 44 + 20 * $k); for (@order) { my $z = compress($t{$_}, 9); $z = $t{$_} if length $z >= length $t{$_}; my $raw = $t{$_}; my $check = $raw; substr($check, 8, 4) = pack 'N', 0 if $_ eq 'head'; $list .= pack 'a4N4', $_, $o, length $z, length $raw, sum($check); my $pad = -length($z) % 4; $body .= $z . "\0" x $pad; $o += length($z) + $pad }
open $h, '>:raw', $out or die; print $h pack('a4NNnnNnnNNNNN', 'wOFF', 0x10000, 44 + length($list) + length $body, $k, 0, $pos, 1, 0, 0, 0, 0, 0, 0), $list, $body; close $h;
printf "%d of %d glyphs kept; %s %d bytes (from %d)\n", scalar(keys %keep), $many, $out, -s $out, length $d; printf "  %s %d", $_, length $t{$_} for @order; print "\n";
