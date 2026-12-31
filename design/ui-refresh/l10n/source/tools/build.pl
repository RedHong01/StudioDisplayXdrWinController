# 把工作稿 tr/<标记>.json 整理成交付用的 strings.<标记>.json：键的次序照原文，~ 换成不换行空格，法语标点前补不换行空格
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ;
binmode STDOUT, ':utf8'; binmode STDERR, ':utf8';
my ($srcf,$trdir,$outdir,@tags) = @ARGV; my $N = "\x{A0}"; mkdir $outdir unless -d $outdir;
my $src = OJ::parse(OJ::slurp($srcf)); my $ref = $src->{en};
my %note = map { $_ => 1 } qw(sep stop you auto back);
my $bad = 0;
sub fix { my ($s,$tag,$path) = @_;
  $s =~ s/~/$N/g if $tag ne "ko"; $s =~ s/Win \+ P/Win$N+${N}P/g;
  # 中日文：数字和后面的量词不拆开。5K60、2560 × 1440 不算
  if ($tag =~ /^(ja|zh-Hant)$/) { $s =~ s/(?<![A-Za-z0-9])(?<!×[ \x{A0}])(\d+|\{[0-2]\}|\{hz\}) (?=[\x{3040}-\x{9FFF}])/$1$N/g; $s =~ s/第 /第$N/g; }
  if ($tag eq 'fr') { $s =~ s/ (?=[:;!?»%])/$N/g; $s =~ s/« /«$N/g; }
  return $s }
sub walk { my ($r,$t,$tag,$path) = @_;
  if (ref $r eq 'HASH') {
    if (ref $t ne 'HASH') { print "$tag $path: object expected\n"; $bad++; return OJ::new_obj() }
    my $o = OJ::new_obj();
    for my $k (@{$r->{__k}}) { my $p = $path eq '' ? $k : "$path.$k";
      if (!exists $t->{$k}) { print "$tag $p: missing\n"; $bad++; next }
      push @{$o->{__k}}, $k; $o->{$k} = walk($r->{$k}, $t->{$k}, $tag, $p) }
    for my $k (@{$t->{__k}}) { if (!exists $r->{$k}) { print "$tag $path.$k: not in the source\n"; $bad++ } }
    return $o }
  if (ref $r eq 'ARRAY') {
    if (ref $t ne 'ARRAY' or @$t != @$r) { print "$tag $path: list of ".scalar(@$r)." expected\n"; $bad++ ; return [] }
    return [ map { walk($r->[$_], $t->[$_], $tag, "$path\[$_\]") } 0..$#$r ] }
  if (ref $r eq 'SCALAR') { print "$tag $path: true/false expected\n" and $bad++ if ref $t ne 'SCALAR'; return $t }
  if (ref $t) { print "$tag $path: text expected\n"; $bad++; return '' }
  return fix($t,$tag,$path) }
for my $tag (@tags) {
  my $t = OJ::parse(OJ::slurp("$trdir/$tag.json"));
  my $o = walk($ref,$t,$tag,'');
  my $top = OJ::new_obj(); push @{$top->{__k}}, '_', $tag;
  $top->{_} = "键和 strings.json 一致。{0} {1} {2} 用 PowerShell 的 -f 填，{hz} {pic} 用 .Replace 换。数字和单位之间、法语标点前的空格是不换行空格 U+00A0，改字时别换成普通空格。文件是带 BOM 的 UTF-8。";
  $top->{$tag} = $o;
  my $txt = "\x{FEFF}" . OJ::dump_($top) . "\n"; utf8::encode($txt);
  open my $h, '>:raw', "$outdir/strings.$tag.json" or die $!; print $h $txt; close $h;
  print "$tag written, ".length($txt)." bytes\n";
}
print $bad ? "$bad problems\n" : "structure ok\n"; exit($bad ? 1 : 0);
