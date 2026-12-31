# Writes the texts of the program from those of the design. The design still shows a repair that asks for the lid; the program
# does not ask for it any more (2026-12-31), so these five texts stay behind. usage: program.pl <design folder> <out folder> <repository>
use strict; my ($d, $o, $r) = @ARGV; my @f = (["$d/strings.json", "StudioDisplayPanel.strings.json"], map { ["$o/strings.$_.json", "StudioDisplayPanel.strings.$_.json"] } qw(de es fr ja ko zh-Hant));
for (@f) { open my $h, "<:raw", $_->[0] or die $_->[0]; my $n = 0; my @l = grep { s/\r//g; !(/^\s*"lid": / && ++$n) } <$h>; close $h; open my $w, ">:raw", "$r/$_->[1]" or die; print $w @l; close $w; print "$_->[1]: $n left out\n"; }
