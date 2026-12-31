# 数键：一个数组算一个键；再看给定的几条中英文现在怎么写
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; binmode STDOUT,':utf8';
my $o=OJ::parse(OJ::slurp($ARGV[0])); sub cnt { my $v=shift; my $n=0; for (@{$v->{__k}}) { $n += ref $v->{$_} eq 'HASH' ? cnt($v->{$_}) : 1 } $n }
for my $l ('zh-CN','en') { my $t=$o->{$l}; print "$l ",cnt($t)," 个键\n"; for my $p (qw(word.multi word.stopped word.turnon line.turnon val.still need.turnon sw.only note.turnon a11y.open a11y.shut)) { my ($a,$b)=split /\./,$p; my $v=$t->{$a}{$b}; print "  $p = ",(ref $v eq 'ARRAY' ? join(' / ',@$v) : $v),"\n" } }
