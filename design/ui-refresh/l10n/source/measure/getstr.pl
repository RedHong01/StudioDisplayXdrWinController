use utf8; use strict; use warnings;
my ($in, $out) = @ARGV; open my $f, '<:raw:encoding(UTF-8)', $in or die; local $/; my $t = <$f>; $t =~ s/\r//g;
my ($j) = $t =~ /<<<\n(.*?)\n>>>/s or die 'none'; open my $o, '>:raw:encoding(UTF-8)', $out or die; print $o "\x{FEFF}$j\n"; close $o; print length($j), "\n";
