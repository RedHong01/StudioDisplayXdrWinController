use strict; use warnings; use utf8; my ($dir) = @ARGV; binmode STDOUT, ':utf8'; my $n = 0;
sub edit { my ($f,@e) = @_; open my $h,'<:raw',"$dir/$f" or die "$f: $!"; local $/; my $t = <$h>; close $h; utf8::decode($t);
  while (my ($a,$b,$m) = splice @e,0,3) { my $c = () = $t =~ /\Q$a\E/g; die "$f: found $c times, expected $m: $a\n" if $c != $m; $t =~ s/\Q$a\E/$b/g; $n++ }
  utf8::encode($t); open $h,'>:raw',"$dir/$f" or die $!; print $h $t; close $h }
edit('app.js', "'on:restart': (a) => ({ ...S.app0, lang: a.lang,", "'on:restart': (a) => ({ ...S.app0, lang: a.lang, follow: a.follow,", 1,
  "  S.app0 = {", "  S.windows = 'zh'; // 示意的 Windows 是简体中文，“跟随 Windows”就回到它\n  S.app0 = { follow: true,", 1);
edit('desk.js', "a = { ...S.app0, lang: a.lang, next: a.next };", "a = { ...S.app0, lang: a.lang, follow: a.follow, next: a.next };", 1);
# 拉丁字母的范围：补上法语的 œ，等宽字体补上西文引号，不然法语的 ’ 会换成中文全角的
edit('tokens.css', "unicode-range: U+20-7E, U+A0-FF, U+2013", "unicode-range: U+20-7E, U+A0-FF, U+152-153, U+2013", 6);
edit('line.css', 'font: 600 46px/50px "Noto Serif SC", "Source Han Serif SC", "SimSun", serif;', 'font: 600 46px/50px var(--han);', 1);
print "$n edits\n";
