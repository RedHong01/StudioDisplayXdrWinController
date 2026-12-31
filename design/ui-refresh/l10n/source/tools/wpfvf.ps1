# WPF 从一个文件（不安装）里用可变字体：400 和 600 分不分得开。拿系统里的 NotoSerifSC-VF.ttf 试，只在内存里画
param([string]$Out,[string]$Dir='C:/Windows/Fonts',[string]$File='NotoSerifSC-VF.ttf',[string]$Name='Noto Serif SC',[string]$Text='')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,PresentationFramework,WindowsBase
if(-not $Text){ $Text=-join([char]0x62D4,[char]0x7EBF,[char]0x91CD,[char]0x63D2) }
$fams=@(New-Object System.Windows.Media.FontFamily "file:///$Dir/$File#$Name")
foreach($f in $fams){ "family: $($f.Source)"; foreach($t in $f.GetTypefaces()){ $g=$null; $ok=$t.TryGetGlyphTypeface([ref]$g); "  weight $($t.Weight.ToOpenTypeWeight()) style $($t.Style) glyphs $ok simBold $($t.IsBoldSimulated)" } }
$sp=New-Object System.Windows.Controls.StackPanel; $sp.Background=[System.Windows.Media.Brushes]::White
foreach($w in 200,400,600,900){ $b=New-Object System.Windows.Controls.TextBlock; $b.Text="$w $Text"; $b.FontSize=48; $b.Margin=New-Object System.Windows.Thickness 12; $b.FontFamily=$fams[0]; $b.FontWeight=[System.Windows.FontWeight]::FromOpenTypeWeight($w); [void]$sp.Children.Add($b) }
$sp.Measure((New-Object System.Windows.Size 520,2000)); $sp.Arrange((New-Object System.Windows.Rect 0,0,520,$sp.DesiredSize.Height)); $sp.UpdateLayout()
$r=New-Object System.Windows.Media.Imaging.RenderTargetBitmap 520,([int]$sp.DesiredSize.Height),96,96,([System.Windows.Media.PixelFormats]::Pbgra32); $r.Render($sp)
$e=New-Object System.Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($r)); $s=[IO.File]::Create($Out); $e.Save($s); $s.Close()
