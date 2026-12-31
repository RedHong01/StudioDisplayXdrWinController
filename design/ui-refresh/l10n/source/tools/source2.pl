use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; my ($f) = @ARGV; my $o = OJ::parse(OJ::slurp($f)); my $n = 0;
sub put { my ($tag, $key, $i, $old, $new) = @_; my $r = \$o->{$tag}{need}{$key}[$i]; $$r eq $old or die "$tag $key is '$$r'"; $$r = $new; $n++ }
put('zh-CN', 'lostLow', 1, '先找回 5K60，HDR 会一起修。', '点“修复”找回 5K60，HDR 会一起修。');
put('en', 'lostLow', 1, 'Bring back 5K60 first. The same repair brings back HDR.', 'Choose Repair to bring back 5K60. The same repair brings back HDR.');
put('zh-CN', 'reboot', 1, '重插过了。显示器的 USB 控制还要重启一次才生效。', '重插过了。还要重启一次 Windows，显示器的 USB 控制才生效。');
put('en', 'reboot', 1, 'Replugging was not enough. The display’s USB control needs a restart too.', 'Replugging was not enough. The display’s USB control also needs Windows to restart.');
my $txt = "\x{FEFF}" . OJ::dump_($o) . "\n"; utf8::encode($txt); open my $h, '>:raw', $f or die; print $h $txt; close $h; print "$n texts\n";
