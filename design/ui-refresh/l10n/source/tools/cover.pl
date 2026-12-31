#!/usr/bin/perl
# 只读字体文件的 cmap，看每一款盖得住哪些字。比 WPF 快得多
use strict; use warnings;
my %probe = (hangul=>0xAC00, hangul2=>0xD604, kana=>0x3042, choon=>0x30FC, tw_wan=>0x7063, tw_xian=>0x986F, jp_ho=>0x6B69, sc_liang=>0x4EAE, sc_xian=>0x663E, eszett=>0xDF, oe=>0x153, lowquote=>0x201E, nnbsp=>0x202F, iexcl=>0xBF, lguil=>0xAB);
my @order = qw(hangul hangul2 kana choon tw_wan tw_xian jp_ho sc_liang sc_xian eszett oe lowquote nnbsp iexcl lguil);
my $only = shift @ARGV;   # 只列带这个字的
for my $f (@ARGV) {
  open my $h, '<:raw', $f or next; local $/; my $d = <$h>; close $h; next if length $d < 12;
  my @off = substr($d,0,4) eq 'ttcf' ? unpack("x12 N".unpack("x8 N",$d), $d) : (0);
  my $face = 0;
  for my $o (@off) {
    my $n = unpack("n", substr($d,$o+4,2)); my ($cm,$nm);
    for my $i (0..$n-1) { my ($t,$c,$p,$l) = unpack("a4 N N N", substr($d,$o+12+16*$i,16)); $cm=$p if $t eq 'cmap'; $nm=$p if $t eq 'name'; }
    next unless $cm;
    my $name = '';
    if ($nm) { my ($fmt,$cnt,$so) = unpack("n3", substr($d,$nm,6)); for my $i (0..$cnt-1) { my ($p,$e,$la,$id,$l,$of)=unpack("n6", substr($d,$nm+6+12*$i,12)); if ($p==3 && $la==0x409 && $id==4) { my $s=substr($d,$nm+$so+$of,$l); $name=join '',map { $_<128?chr$_:'?' } unpack("n*",$s); last } } }
    my $nt = unpack("n", substr($d,$cm+2,2)); my (@s4,@s12);
    for my $i (0..$nt-1) { my ($p,$e,$of)=unpack("n n N", substr($d,$cm+4+8*$i,8)); my $fmt=unpack("n",substr($d,$cm+$of,2)); push @s12,$cm+$of if $fmt==12; push @s4,$cm+$of if $fmt==4 && $p!=1; }
    my $has = sub { my $u=shift;
      for my $t (@s12) { my $g=unpack("N",substr($d,$t+12,4)); my ($lo,$hi)=(0,$g-1); while($lo<=$hi){ my $m=int(($lo+$hi)/2); my($a,$b,$s)=unpack("N3",substr($d,$t+16+12*$m,12)); if($u<$a){$hi=$m-1}elsif($u>$b){$lo=$m+1}else{return 1 if $s+$u-$a} last if 0; if($u>=$a&&$u<=$b){last} } }
      for my $t (@s4) { my $sc=unpack("n",substr($d,$t+6,2))/2; my @e=unpack("n$sc",substr($d,$t+14,2*$sc)); my ($k)=grep{$e[$_]>=$u}0..$#e; next unless defined $k; my $st=unpack("n",substr($d,$t+16+2*$sc+2*$k,2)); next if $st>$u; my $dl=unpack("n",substr($d,$t+16+4*$sc+2*$k,2)); my $rp=$t+16+6*$sc+2*$k; my $ro=unpack("n",substr($d,$rp,2)); my $g=$ro==0?($u+$dl)&0xFFFF:unpack("n",substr($d,$rp+$ro+2*($u-$st),2)); return 1 if $g }
      return 0 };
    my @h = grep { $has->($probe{$_}) } @order; my %h = map { $_=>1 } @h;
    if ($only eq '-' || $h{$only}) { (my $b=$f)=~s{.*/}{}; printf "%-28s %-38s missing: %s\n", $b."#$face", $name, join(' ',grep{!$h{$_}}@order)||'none'; }
    $face++;
  }
}
