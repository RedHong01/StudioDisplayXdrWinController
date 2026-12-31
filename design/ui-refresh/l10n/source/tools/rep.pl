# 精确替换：每一处都要正好出现一次。用法：perl rep.pl 目录 < 说明
use strict; use warnings; my ($dir) = @ARGV; local $/; my $s = <STDIN>; my $n = 0; my $f = '';
while ($s =~ /\G(?:@@ (\S+)\n|<<<<\n(.*?)\n====\n(.*?)\n?>>>>\n|\s+)/gcs) {
  if (defined $1) { $f = $1; next } next unless defined $2; my ($a,$b) = ($2,$3);
  open my $h,'<:raw',"$dir/$f" or die "$f: $!"; my $t = <$h>; close $h; my $c = () = $t =~ /\Q$a\E/g; die "$f: found $c times:\n$a\n" if $c != 1;
  my $i = index($t,$a); substr($t,$i,length $a) = $b; open $h,'>:raw',"$dir/$f" or die $!; print $h $t; close $h; $n++ }
die "rest not understood: ".substr($s,pos($s)//0,80)."\n" if (pos($s)//0) < length $s; print "$n replaced\n";
