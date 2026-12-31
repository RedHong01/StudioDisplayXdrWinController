use strict; my ($in,$out)=@ARGV; my ($dir)=$in=~m{^(.*)/}; local $/;
sub slurp { open my $f,'<:raw',$_[0] or die "$_[0]: $!"; my $t=<$f>; $t }
my $h=slurp($in);
$h=~s{<link rel="stylesheet" href="([^"]+)">}{"<style>\n".slurp("$dir/".($1=~s/^shared\///r))."</style>"}ge;
$h=~s{<script src="([^"]+)"></script>}{"<script>\n".slurp("$dir/".($1=~s/^shared\///r))."</script>"}ge;
open my $o,'>:raw',$out or die $!; print $o $h;
