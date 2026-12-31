# 韩文界面用到哪些字；向 Google Fonts 问「只含这些字」的字体有多大。只取 CSS 文本和文件头，不下载字体
use strict; use warnings; use utf8; use open qw(:std :utf8); use Encode;
my %h; for my $f ('out/strings.ko.json','measure/src/lang8.js'){ open my $i,'<:utf8',$f or die $f; local $/; my $t=<$i>; $h{$_}++ for $t=~/[\x{AC00}-\x{D7A3}]/g }
$h{$_}++ for "사용자 계정 컨트롤 이 앱이 디바이스를 변경할 수 있도록 허용하시겠어요 확인된 게시자 예 아니요 시작 한국어"=~/[\x{AC00}-\x{D7A3}]/g;
my @c=sort keys %h; print "不同的韩文字: ".@c."\n"; my $q=join '',map{ sprintf '%%%02X',$_ } unpack 'C*',encode('UTF-8',join '',@c);
for my $r (@ARGV){ my ($n,$w)=split /:/,$r; (my $fam=$n)=~s/ /+/g; my $css=`curl -s --max-time 25 -A curl "https://fonts.googleapis.com/css2?family=$fam:wght\@$w&text=$q"`;
  my ($u)=$css=~/url\(([^)]+)\)/; if(!$u){ printf "%-18s %s  没有回应: %s\n",$n,$w,substr($css,0,120)=~s/\s+/ /gr; next } my ($fmt)=$css=~/format\('([^']+)'\)/;
  my $hd=`curl -s --max-time 25 -A curl -r 0-0 --max-filesize 1 -D - -o /dev/null "$u"`; my ($s)=$hd=~m!content-range:\s*bytes 0-0/(\d+)!i; ($s)=$hd=~/content-length:\s*(\d+)/i unless $s; my ($st)=$hd=~m!^HTTP/\S+ (\d+)!; printf "%-18s %s  %s  状态 %s  %s 字节\n",$n,$w,$fmt//'?',$st//'?',$s//'?' }
