# 读字体文件里的名字：家族、字重、许可、出处。只读
use strict; use warnings; use Encode; binmode STDOUT,':utf8';
for my $f (@ARGV){ open my $h,'<:raw',$f or next; read $h,my $b,12; my ($n)=unpack 'x4n',$b; my ($o,$l,$wo); for(1..$n){ read $h,my $r,16; my ($t,undef,$a,$c)=unpack 'a4NNN',$r; ($o,$l)=($a,$c) if $t eq 'name'; $wo=$a if $t eq 'OS/2' } next unless $o;
  seek $h,$o,0; read $h,my $m,$l; my ($c,$so)=unpack 'x2nn',$m; my %v; for my $i (0..$c-1){ my ($p,$e,$la,$id,$len,$off)=unpack 'n6',substr($m,6+12*$i,12); next unless $p==3; my $s=decode('UTF-16BE',substr($m,$so+$off,$len)); $v{$id}=$s if $la==0x409 or !defined $v{$id} }
  my $sh; my $w='?'; if($wo){ seek $h,$wo,0; read $h,my $x,8; $w=unpack 'x4n',$x } ($sh=$f)=~s!.*/!!; print join("\t",$sh,$v{16}//$v{1}//'',$v{17}//$v{2}//'',$w,substr($v{4}//'',0,40),substr($v{13}//$v{14}//'',0,70)),"\n" }
