# 每种语言一张合影：perl tools-sheet.pl 输出.json 组名 语言…
my %G=(a=>[qw(ok row ask denied run stuck ending done reboot turnon limit lid multi failed2 cut wait3 dark mode soft softBad nolum stopped perm out)],b=>[qw(quit both look finding nofind half hdrbad unread other keysOff keysBad quick gone no5k noLumOff missing stuckQuit bothBad undo doneOff low calm use2 recheck)]);
my ($out,$g,@l)=@ARGV; open my $o,'>',$out or die; print $o '[{"wait":700,"eval":"DUO.go(false); F.go(false); 1"}';
for my $l (@l){ my $list=join ',',map{"['$l','$_']"} @{$G{$g}}; print $o qq(,{"eval":"PIC([$list], 0.8); document.querySelector('#pic').style.width = '2600px'; 1"},{"wait":350,"shot":"s-$g-$l.png","clip":"document.querySelector('#pic')"}) }
print $o ']'; close $o;
