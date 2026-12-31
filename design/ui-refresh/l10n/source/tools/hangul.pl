# 只看文件里的 cmap：有没有“다시꽂기”这几个字。只读，不加载字体
use strict; use warnings; my @want=map{hex}qw(B2E4 C2DC AF42 AE30 D55C); 
sub has { my ($h,$off)=@_; seek $h,$off,0; read $h,my $b,12; my ($n)=unpack 'x4n',$b; my $c; for(1..$n){ read $h,my $r,16; my ($t,undef,$o,$l)=unpack 'a4NNN',$r; $c=[$o,$l] if $t eq 'cmap' } return 0 unless $c;
  seek $h,$c->[0],0; read $h,my $m,$c->[1]; my ($k)=unpack 'x2n',$m; my %ok; for my $i (0..$k-1){ my (undef,undef,$so)=unpack 'nnN',substr($m,4+8*$i,8); my $f=unpack 'n',substr($m,$so,2);
    if($f==4){ my $x2=unpack 'n',substr($m,$so+6,2); for my $s (0..$x2/2-1){ my $e=unpack 'n',substr($m,$so+14+2*$s,2); my $a=unpack 'n',substr($m,$so+16+$x2+2*$s,2); $_>=$a&&$_<=$e and $ok{$_}=1 for @want } }
    elsif($f==12){ my $g=unpack 'N',substr($m,$so+12,4); for my $s (0..$g-1){ my ($a,$e)=unpack 'NN',substr($m,$so+16+12*$s,8); $_>=$a&&$_<=$e and $ok{$_}=1 for @want } } } return keys(%ok)==@want }
for my $f (@ARGV){ open my $h,'<:raw',$f or next; read $h,my $s,4; my @o=(0); if($s eq 'ttcf'){ read $h,my $x,8; my ($v,$n)=unpack 'NN',$x; read $h,my $y,4*$n; @o=(unpack "N$n",$y)[0] } elsif($s!~/^(\x00\x01\x00\x00|OTTO|true)$/){ next } my $r=eval{has($h,$o[0])}; print "$f\t".int((-s $f)/1024)." KB\n" if $r }
