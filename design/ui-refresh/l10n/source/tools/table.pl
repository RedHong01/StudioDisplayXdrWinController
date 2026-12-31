# Writes review/<tag>.tsv: everything that the revision of one language needs, one text per line.
# columns: key, Chinese, English, present text, remarks of the reader (level | problem | proposal), comparison with the source (needed | difference | proposal)
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; my ($src, $dir, @tags) = @ARGV; my $o = OJ::parse(OJ::slurp($src));
my %z = map { $_->[0] => $_->[1] } @{OJ::flat($o->{'zh-CN'})}; my %e = map { $_->[0] => $_->[1] } @{OJ::flat($o->{en})};
my %new = map { $_ => 1 } qw(word.stuck line.stuck need.stuck[0] note.stuck[0] ask.quitStuck[0] body.both[1] need.limit[2] line.unread bright.lapDark word.stopped note.first[0] bright.endNote bright.endLeave);
sub rows { my ($f) = @_; open my $h, '<:raw:encoding(UTF-8)', $f or die $f; my %r; while (<$h>) { s/\r?\n$//; my @c = split /\t/, $_, -1; push @{$r{$c[0]}}, \@c } \%r }
for my $t (@tags) { my $x = OJ::parse(OJ::slurp("$dir/out/strings.$t.json"))->{$t}; my $i = rows("$dir/back/$t/issues.tsv"); my $d = rows("$dir/back/$t/diff.tsv"); my %seen;
  open my $h, '>:raw:encoding(UTF-8)', "$dir/review/$t.tsv" or die; print $h "key\tChinese\tEnglish\tpresent text\treader: level | problem | proposal\tcompared with the source: change needed? | difference | proposal\n"; my $n = 0;
  for (@{OJ::flat($x)}) { my ($k, $v) = @$_; next if ref $v; next if $k eq 'tag'; $seen{$k} = 1; my $a = join ' ;; ', map { "$_->[1] | $_->[3] | $_->[4]" } @{$i->{$k} || []}; my $b = join ' ;; ', map { "$_->[4] | $_->[3] | $_->[5]" } @{$d->{$k} || []}; $n++ if "$a$b" ne '';
    print $h join("\t", $k, ($new{$k} ? '[SOURCE CHANGED] ' : '') . ($z{$k} // ''), $e{$k} // '', $v, $a, $b), "\n" }
  my @lost = grep { !$seen{$_} } keys %$i, keys %$d; print "$t: $n texts with remarks", (@lost ? ", remarks without a text: @lost" : ''), "\n" }
