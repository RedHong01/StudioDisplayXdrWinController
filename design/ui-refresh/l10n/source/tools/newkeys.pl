# Adds join, comma, unit, wide and noteClick to the working files tr/<tag>.json. Run once.
use strict; use warnings; use utf8;
my %m = (
 'zh-Hant' => ['', '，', '%', 'false', '點這裡=開啟面板'], ja => ['', '、', '%', 'false', 'クリックすると=パネルを開くと'],
 ko => [' ', ', ', '%', 'false', '클릭하면=패널을 열면|클릭해서=패널을 열어'], de => [' ', ', ', '~%', 'true', 'Klicken Sie hier, um=Öffnen Sie das Panel, um'],
 fr => [' ', ', ', '~%', 'true', 'Cliquez ici pour=Ouvrez le panneau pour'], es => [' ', ', ', '~%', 'true', 'Haz clic para=Abre el panel para']);
for my $t (sort keys %m) { my $f = "../tr/$t.json"; open my $h, '<:raw:encoding(UTF-8)', $f or die $f; my $x = do { local $/; <$h> }; close $h; next if $x =~ /"noteClick"/;
  my ($j, $c, $u, $w, $k) = @{$m{$t}};
  $x =~ s/("stop"\s*:\s*"[^"]*",)/$1 "join": "$j", "comma": "$c", "unit": "$u", "wide": $w,/ or die "$t stop"; $x =~ s/\n(\s*)"note"\s*:/\n$1"noteClick": "$k",\n$1"note":/ or die "$t note";
  open $h, '>:raw:encoding(UTF-8)', $f or die; print $h $x; close $h; print "$t\n" }
