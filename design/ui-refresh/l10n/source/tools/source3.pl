use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; my ($f) = @ARGV; my $o = OJ::parse(OJ::slurp($f));
$o->{en}{word}{stopped} eq 'Keys stopped' && $o->{en}{bright}{lapDark} eq 'Off, brightness kept' or die; $o->{en}{word}{stopped} = 'No keys'; $o->{en}{bright}{lapDark} = 'Off, keeps level';
my $txt = "\x{FEFF}" . OJ::dump_($o) . "\n"; utf8::encode($txt); open my $h, '>:raw', $f or die; print $h $txt; close $h; print "ok\n";
