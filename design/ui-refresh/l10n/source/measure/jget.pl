use utf8; use JSON::PP; binmode STDOUT,':utf8';
my ($f,$lang,@g)=@ARGV; open my $F,'<:raw',$f or die $!; local $/; my $t=<$F>; $t=~s/^\xEF\xBB\xBF//; my $j=JSON::PP->new->utf8->decode($t);
print join(' ',sort keys %$j),"\n" unless $lang; exit unless $lang; my $L=$j->{$lang}; for my $g (@g){ print "== $g\n"; my $x=$L->{$g}; if(!ref $x){print "$x\n";next} for my $k (sort keys %$x){ my $v=$x->{$k}; $v=ref $v eq 'ARRAY' ? join(' | ',@$v) : ref $v ? JSON::PP->new->canonical->encode($v) : $v; print "$k: $v\n" } }
