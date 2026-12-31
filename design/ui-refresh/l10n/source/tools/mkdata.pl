# 把 strings.json（中文、英文）和六份 strings.<标记>.json 合成一份 data.js，预览页直接读交付的文件，不另抄一份
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ;
my ($srcf,$dir,$out,@tags) = @ARGV; my $src = OJ::parse(OJ::slurp($srcf)); my @p;
push @p, '"zh": '.OJ::dump_($src->{'zh-CN'}), '"en": '.OJ::dump_($src->{en});
for my $t (@tags) { push @p, "\"$t\": ".OJ::dump_(OJ::parse(OJ::slurp("$dir/strings.$t.json"))->{$t}) }
my $x = "// 由 tools/mkdata.pl 生成：八种语言的文字，和 strings.json、strings.<标记>.json 逐字相同\nwindow.L10N = {\n".join(",\n",@p)."\n};\n"; $x =~ s/\n\s+/ /g; utf8::encode($x);
open my $h,'>:raw',$out or die "$out: $!"; print $h $x; close $h; print "$out ".length($x)." bytes\n";
