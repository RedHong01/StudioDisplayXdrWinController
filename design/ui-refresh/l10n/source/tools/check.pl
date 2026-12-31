# 逐条核对 strings.<标记>.json：键、占位符、数字和专名、按钮名、长度、混入的字
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; use Encode;
binmode STDOUT, ':utf8';
my ($srcf,$dir,@tags) = @ARGV; my $src = OJ::parse(OJ::slurp($srcf)); my $N="\x{A0}"; my %tot;
my $en = $src->{en}; my $zh = $src->{'zh-CN'};
my %E = map { $_->[0] => $_->[1] } @{OJ::flat($en)}; my %Z = map { $_->[0] => $_->[1] } @{OJ::flat($zh)};
sub get { my ($o,$p) = @_; for (split /\./, $p) { $o = $o->{$_} } $o }
# 正文里用引号提到的按钮，要和按钮上的字一样
my @names = (['body.auto','btn.repair'],['body.autoBoth','btn.repair'],['body.perm[1]','btn.repair'],['body.keysExt','bright.ext'],
  ['need.cut2[2]','btn.repair'],['need.dark[2]','btn.only'],['need.dark[2]','btn.both'],['need.soft[2]','btn.back5k'],['need.failed2[2]','btn.repair'],['need.failed3[2]','btn.repair'],['need.failedLum[2]','btn.repair'],['need.reboot[2]','ask.reboot[2]'],['need.reboot2[2]','ask.reboot[2]']);
for my $tag (@tags) {
  my $raw = do { open my $h,'<:raw',"$dir/strings.$tag.json" or die "$tag: $!"; local $/; <$h> };
  my $bom = $raw =~ /^\xEF\xBB\xBF/ ? 'yes' : 'NO'; my $o = OJ::parse(OJ::slurp("$dir/strings.$tag.json"))->{$tag};
  my %T = map { $_->[0] => $_->[1] } @{OJ::flat($o)}; my @p; my $say = sub { push @p, join ': ', @_ };
  my $n = 0; for my $k (sort keys %E) { $n++; exists $T{$k} or $say->($k,'missing') } for my $k (sort keys %T) { exists $E{$k} or $say->($k,'extra') }
  $say->('order','keys are in another order') if join('|',map{$_->[0]}@{OJ::flat($o)}) ne join('|',map{$_->[0]}@{OJ::flat($en)});
  my $ph = 0;
  for my $k (sort keys %E) { next if ref $E{$k} or !defined $T{$k}; my ($e,$t,$z) = ($E{$k},$T{$k},$Z{$k});
    my $f = sub { join ' ', sort($_[0] =~ /(\{\w+\})/g) }; $ph += () = $e =~ /\{\w+\}/g; $say->($k,"placeholders ".$f->($e)." / ".$f->($t)) if $f->($e) ne $f->($t) and $f->($z) ne $f->($t);
    next if $k =~ /^(join|comma|unit)$/;
    $say->($k,'empty') if ($t eq '') != ($e eq '');
    # 专名和数字：中文或英文原文有的，译文也要有
    for my $w ('5K60','HDR','SDR','USB','Windows PowerShell','Studio Display','Win','2560','1440','5120','2880','120','60','8','50','Windows') {
      my $c = sub { my $s = shift; $s =~ s/Windows PowerShell//g if $w eq 'Windows'; my $m = () = $s =~ /(?<![0-9A-Za-z])\Q$w\E(?![0-9A-Za-z])/g; $m };
      my ($ce,$cz,$ct) = map { $c->($_) } $e,$z,$t; $say->("? $k","$w: en $ce, zh $cz, here $ct | $t") if ($ct == 0) != ($ce == 0) and ($ct == 0) != ($cz == 0);
    }
    $say->($k,"straight quote: $t") if $t =~ /["']/; $say->($k,"two spaces: $t") if $t =~ /[ $N]{2}/; $say->($k,"~ left: $t") if $t =~ ($tag eq "ko" ? qr{(?<!\d)~|~(?!\d)} : qr{~}); $say->($k,"a range lost its sign: $t") if $t =~ /\d$N\d/;
    $say->($k,"space at the end or start: [$t]") if $t =~ /^\s|\s$/ and $k !~ /^(sep|stop|who\.)/;
    $say->($k,"normal space between number and unit: $t") if $t =~ /\d (?:Hz|s\b|%|秒|分|×)/ or $t =~ /× \d/; $say->($k,"Win + P may break: $t") if $t =~ /Win \+|\+ P/;
    if ($tag eq 'fr') { $say->($k,"normal space before a mark: $t") if $t =~ / [:;!?»%]/ or $t =~ /« /; $say->($k,"no space before a mark: $t") if $t =~ /[^\s$N][;!?»]/ or $t =~ /«[^$N]/; }
    if ($tag =~ /^(de|fr|es)$/) { $say->($k,"foreign letters: $t") if $t =~ /[\x{3000}-\x{9FFF}\x{AC00}-\x{D7AF}\x{FF00}-\x{FFEF}]/; $say->($k,"three dots: $t") if $t =~ /\.\.\./ }
    if ($tag eq 'zh-Hant') { for my $ch ($t =~ /([\x{4E00}-\x{9FFF}])/g) { my $b = encode('cp950',$ch,sub{''}); $say->($k,"$ch is not in Big5: $t") if $b eq '' } }
    if ($tag eq 'ja') { for my $ch ($t =~ /([\x{4E00}-\x{9FFF}])/g) { my $b = encode('cp932',$ch,sub{''}); $say->($k,"$ch is not in Shift-JIS: $t") if $b eq '' } }
    if ($tag eq 'ko') { $say->($k,"Han letters: $t") if $t =~ /[\x{4E00}-\x{9FFF}\x{3000}-\x{30FF}\x{FF00}-\x{FFEF}]/ }
    if ($tag =~ /^(zh-Hant|ja)$/) { $say->($k,"half-width mark after a full-width letter: $t") if $t =~ /[\x{3040}-\x{9FFF}][,.!?:;]/ }
  }
  for (@names) { my ($p,$b) = @$_; my $t = $T{$p}; my $x = $T{$b}; if (!defined $t or !defined $x) { $say->($p,"no such key"); next } $say->($p,"does not name $b [$x]: $t") if index($t,$x) < 0 }
  # A notice that cannot be clicked must not ask for a click: noteClick replaces those words.
  { my %click = ("zh-Hant" => qr{點這裡|按一下}, ja => qr{クリック}, ko => qr{클릭}, de => qr{klick}i, fr => qr{cliqu}i, es => qr{\bclic\b}i); for my $k (grep { /^note\./ } sort keys %T) { my $t = $T{$k}; for (split /\|/, $T{noteClick}) { my ($a, $b) = split /=/; $t =~ s{\Q$a\E}{$b}g } $say->($k, "still asks for a click without noteClick: $t") if $t =~ $click{$tag} } }
  # What stands in quotes is usually the name of a button; one that no button has is listed for a look.
  { my %have = map { $T{$_} => 1 } grep { /^(btn|sw|menu|bright|val|ask\.\w+\[[23])/ } keys %T; for my $k (sort keys %T) { next if ref $T{$k}; for my $q ($T{$k} =~ /(?:「([^」]+)」|“([^”]+)”|„([^“]+)“|«\s?([^»]+?)\s?»)/g) { next unless defined $q; (my $p = $q) =~ s/^\s+|\s+$//g; $say->("? $k", "no button is called [$p]") unless $have{$p} } } }
  # 通知区的提示最长 63 个字
  my ($max,$which) = (0,''); for my $k (grep { /^line\./ } keys %T) { my $t = $T{$k}; $t =~ s/\{hz\}/120/; $t =~ s/\{pic\}/5120 × 2880/; my $l = length("Studio Display XDR$T{sep}$t"); ($max,$which)=($l,$k) if $l>$max; $say->($k,"tooltip $l > 63: $t") if $l > 63 }
  # 系统通知：标题最长 63，正文最长 255
  my ($m1,$m2)=(0,0); for my $k (grep { /^note\./ } keys %T) { my $t = $T{$k}; $t =~ s/\{pic\}/5120 × 2880/; my $l=length $t; if ($k =~ /\[0\]/) { $m1=$l if $l>$m1; $say->($k,"notification title $l > 63") if $l>63 } else { $m2=$l if $l>$m2; $say->($k,"notification text $l > 255") if $l>255 } }
  my ($le,$lt)=(0,0); for my $k (keys %E) { next if ref $E{$k}; $le += length $E{$k}; $lt += length($T{$k} // '') }
  printf "== %s: BOM %s, %d texts, %d placeholders, longest tooltip %d (%s), notification %d / %d, letters %.0f%% of English\n", $tag,$bom,$n,$ph,$max,$which,$m1,$m2,100*$lt/$le;
  print "   $_\n" for @p; $tot{$tag} = grep { !/^\?/ } @p;
}
print "problems: ".join(', ', map { "$_ $tot{$_}" } @tags)."\n";
