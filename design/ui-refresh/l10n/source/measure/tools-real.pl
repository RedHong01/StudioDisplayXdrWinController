# 只给自己量字用：把真的 EB Garamond、Courier Prime 塞进测试页（字体文件只读，不改）
use strict; use MIME::Base64; my $d="../../../../portfolio/source/fonts"; my %b; local $/;
for my $n (qw(EBGaramond-Regular EBGaramond-SemiBold CourierPrime-Regular)) { open my $h,"<:raw","$d/$n.ttf" or die $!; $b{$n}="url(data:font/ttf;base64,".encode_base64(<$h>,"").")" }
open my $i,"<:raw","src/tokens.css" or die; my $t=<$i>; my $n=0;
$t =~ s!src: local\("(EBGaramond-Regular|EBGaramond-SemiBold|CourierPrime-Regular)"\)!$n++; "src: $b{$1}"!ge; print "替换 $n 处\n"; open my $o,">:raw","src/tokens-real.css" or die; print $o $t; close $o;
open my $m,"<:raw","src/m8.html" or die; my $p=<$m>; $p =~ s/tokens\.css/tokens-real.css/ or die; open my $q,">:raw","src/m8r.html" or die; print $q $p; close $q;
