# 测试页：原型页去掉原来的文字表，换成八种语言的
use strict; my ($dir)=@ARGV; local $/; open my $h,'<:raw',"$dir/src/proto.html" or die; my $t=<$h>; close $h;
$t =~ s{<script src="lang.js"></script>}{<script src="data.js"></script>\n<script src="lang8.js"></script>} or die;
$t =~ s{<link rel="stylesheet" href="proto.css">}{<link rel="stylesheet" href="proto.css">\n<link rel="stylesheet" href="fonts8.css">} or die;
$t =~ s{<script src="page.js"></script>}{<script src="page.js"></script>\n<script>S0=SDM;S0.order.forEach((l)=>{S0.P[l]=S0.P[l]||S0.P.zh;});</script>} or die;
open $h,'>:raw',"$dir/src/test8.html" or die; print $h $t;
