# 改译稿里的一条：perl set.pl tr/fr.json < 改动.txt    每行：段.键 空格 JSON 值（字符串或数组）
use strict; use warnings; my ($file)=@ARGV; my $src=do{local $/; open my $f,'<:raw',$file or die "$file: $!"; <$f>}; my $n=0; my $bad=0;
while (my $l=<STDIN>) { $l=~s/\r?\n$//; next if $l=~/^\s*(#|$)/; my ($path,$val)=$l=~/^(\S+)\s+(.+)$/ or die "看不懂：$l\n"; my ($sec,$key)=$path=~/^(\w+)(?:\.(\w+))?$/ or die "看不懂：$path\n";
  my $v=qr/"(?:[^"\\]|\\.)*"|\[(?:[^\[\]"]|"(?:[^"\\]|\\.)*")*\]/; $val=~/^(?:$v)$/ or die "值不对：$l\n";
  if (defined $key) { my $ok=0; $src=~s/(\n  "\Q$sec\E"\s*:\s*\{)(.*?)(\n?\s*\}(?:,?\n))/my ($a,$b,$c)=($1,$2,$3); $ok=($b=~s!("\Q$key\E"\s*:\s*)$v!$1$val!) ? 1 : 0; "$a$b$c"/se; if ($ok) { $n++ } else { print STDERR "没找到 $path\n"; $bad++ } }
  else { if ($src=~s/(\n  "\Q$sec\E"\s*:\s*)$v/$1$val/) { $n++ } else { print STDERR "没找到 $path\n"; $bad++ } } }
open my $o,'>:raw',$file or die $!; print $o $src; close $o; print "$file 改了 $n 条，没找到 $bad 条\n";
