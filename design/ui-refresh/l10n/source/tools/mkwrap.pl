# 从译稿里挑几句，给 wpfwrap.ps1 和浏览器同样的输入
use strict; use warnings; use utf8; use lib '.'; use OJ;
my ($out,@l)=@ARGV; my %f=(ja=>'Garamond, Noto Serif JP',ko=>'Garamond, Malgun Gothic','zh-Hant'=>'Garamond, Noto Serif TC',de=>'Garamond',fr=>'Garamond',es=>'Garamond');
my @k=qw(need.replug[1] need.replug[2] need.replug[3] need.reboot[1] need.reboot[2] need.limit[2] need.failed2[2] need.lid[1] body.auto body.keysExt body.hdrOn[1] body.half[1] body.why ask.repair[1] ask.quit[1] stage.link[1]);
my @o; for my $l (@l){ my $j=OJ::parse(OJ::slurp("../out/strings.$l.json")); my %t=map{$_->[0]=>$_->[1]} @{OJ::flat($j->{$l})}; my $lat=$l=~/^(de|fr|es)$/;
  for my $k (@k){ defined $t{$k} or die "$l $k"; my $o=OJ::new_obj(); my %v=(id=>"$l $k",lang=>$l,font=>$f{$l},text=>$t{$k}); for(qw(id lang font text)){ push @{$o->{__k}},$_; $o->{$_}=$v{$_} } my ($s,$w,$h)=$lat?(15,232,20):(13.5,208,21); for(['size',$s],['width',$w],['lineHeight',$h]){ push @{$o->{__k}},$_->[0]; my $x=$_->[1]; $o->{$_->[0]}=\$x } push @o,$o } }
open my $h,'>:encoding(UTF-8)',$out or die $!; print $h OJ::dump_(\@o); close $h; print scalar(@o)," 句\n";
