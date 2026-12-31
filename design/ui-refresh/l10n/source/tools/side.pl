# perl side.pl strings.json out section[,section] tag... : the texts of some sections side by side
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; binmode STDOUT, ':utf8'; my ($src, $dir, $sec, @t) = @ARGV; my $o = OJ::parse(OJ::slurp($src)); my %x;
for my $t (@t) { my $r = $t =~ /^(zh-CN|en)$/ ? $o->{$t} : OJ::parse(OJ::slurp("$dir/strings.$t.json"))->{$t}; $x{$t} = { map { $_->[0] => $_->[1] } @{OJ::flat($r)} } }
for my $e (@{OJ::flat($o->{en})}) { my ($k, $v) = @$e; next if ref $v; next unless grep { $k =~ /^\Q$_\E(\.|\[|$)/ } split /,/, $sec; print join(' | ', $k, map { ($x{$_}{$k} // '?') =~ s/\x{A0}/ /gr } @t), "\n" }
