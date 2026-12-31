# Changes the Chinese and English source texts after the review of the six translations, and adds what only the program needs.
# perl source.pl strings.json   (run once; it refuses if the old text is not there)
use strict; use warnings; use utf8; use FindBin; use lib $FindBin::Bin; use OJ; binmode STDOUT, ':utf8';
my ($f) = @ARGV; my $o = OJ::parse(OJ::slurp($f)); my $n = 0;
sub put { my ($tag, $path, $old, $new) = @_; my $at = $o->{$tag}; my ($sec, $key, $i) = $path =~ /^(\w+)\.(\w+)(?:\[(\d)\])?$/ or die $path; my $r = defined $i ? \$at->{$sec}{$key}[$i] : \$at->{$sec}{$key}; $$r eq $old or die "$tag $path is '$$r'"; $$r = $new; $n++ }
put('zh-CN', 'word.stuck', '停住不动', '卡住不动');
put('zh-CN', 'line.stuck', '修复停住了，可以结束它', '修复卡住了，可以结束它');
put('zh-CN', $_, '修复停住了', '修复卡住了') for 'need.stuck[0]', 'note.stuck[0]', 'ask.quitStuck[0]';
put('zh-CN', 'body.both[1]', '这时候亮度键只调内屏，程序也不会自动修复。只亮外屏，这两样就都有。', '这时候亮度键只调内屏，程序也不会自动修复。只亮外屏，亮度键和自动修复就都能用。');
put('en', 'body.both[1]', 'The keys now set the laptop only, and automatic repair waits. Use only the external display to have both.', 'The keys now set the laptop only, and automatic repair waits. With only the external display on, the keys and the repair both work.');
put('zh-CN', 'need.limit[2]', '看看雷雳线插紧没有，或者换一个接口、一根线，然后再修一次。', '把雷雳线插紧，或者换一个接口、换一根线，然后再修一次。');
put('en', 'need.limit[2]', 'Check that the cable sits firmly, or try another port or cable. Then repair again.', 'Push the cable in firmly, or try another port or cable. Then repair again.');
put('zh-CN', 'line.unread', 'Windows 没有回答', '读不到显示器的状态');
put('en', 'line.unread', 'Windows does not answer', 'The display’s state cannot be read');
put('en', 'bright.lapDark', 'Off, level kept', 'Off, brightness kept');
put('en', 'word.stopped', 'No keys', 'Keys stopped');
put('zh-CN', 'note.first[0]', 'Studio Display 已经装好', 'Studio Display 小工具已经装好');
put('en', 'note.first[0]', 'Studio Display is ready', 'The Studio Display app is ready');
put('zh-CN', 'bright.endNote', '停下后恢复调节。', '修复停下后可以调节。');
put('en', 'bright.endNote', 'Back once it has stopped.', 'Back once the repair has stopped.');
put('zh-CN', 'bright.endLeave', '停下后自动退出。', '修复停下后自动退出。');
put('en', 'bright.endLeave', 'Quits once it has stopped.', 'The app quits once it has stopped.');
# What the program needs besides: how sentences are joined, the comma of a screen reader, the per cent sign, and whether the
# language needs 24 more for its longer words. noteClick replaces the request to click where a notice cannot be clicked.
my %more = ('zh-CN' => ['', '，', '%', 'false', '点这里=打开面板'], en => [' ', ', ', '%', 'false', 'Click to=Open the panel to']);
for my $tag (keys %more) { my $t = $o->{$tag}; next if exists $t->{join}; my ($j, $c, $u, $w, $click) = @{$more{$tag}}; my $false = $w;
  @$t{qw(join comma unit wide noteClick)} = ($j, $c, $u, \$false, $click); my @k = @{$t->{__k}}; my @new; for (@k) { push @new, 'noteClick' if $_ eq 'note'; push @new, $_; push @new, qw(join comma unit wide) if $_ eq 'stop' } $t->{__k} = \@new }
$o->{_} = '由原型的 lang.js 导出，文字两边一致；join、comma、unit、wide、noteClick 只有程序用。{0} {1} {2} 用 PowerShell 的 -f 填。{hz} 是读到的刷新率，{pic} 是现在的分辨率，用 .Replace 换。';
my $txt = "\x{FEFF}" . OJ::dump_($o) . "\n"; utf8::encode($txt); open my $h, '>:raw', $f or die $!; print $h $txt; close $h; print "$n texts changed\n";
