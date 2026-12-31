# 每条文字一行：键<TAB>文字。给回译的人用
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; my ($in,$tag,$out)=@ARGV;
my $o=OJ::parse(OJ::slurp($in))->{$tag}; open my $h,'>:encoding(UTF-8)',$out or die $!; my $n=0;
for (@{OJ::flat($o)}) { my ($k,$v)=@$_; next if ref $v; next if $k=~/^(cjk|tag)$/; $v=~s/\x{A0}/ /g; print $h "$k\t$v\n"; $n++ } close $h; print "$tag $n\n";
