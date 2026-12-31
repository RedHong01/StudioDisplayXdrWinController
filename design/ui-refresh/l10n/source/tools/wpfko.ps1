# 韩语按词换行：在一个词的字之间放 U+2060（不许在这里换行），看 WPF 认不认、会不会画出方块
param([string]$In,[string]$Out,[string]$Png)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,PresentationFramework,WindowsBase
$all=[IO.File]::ReadAllText($In,[Text.Encoding]::UTF8) | ConvertFrom-Json; $list=@($all | Where-Object { $_.lang -eq "ko" })
$wj=[string][char]0x2060; $o=New-Object System.Text.StringBuilder
$sp=New-Object System.Windows.Controls.StackPanel; $sp.Background=[System.Windows.Media.Brushes]::White; $sp.Width=480
function New-Text($t,$s,[switch]$One){ $b=New-Object System.Windows.Controls.TextBlock; $b.Text=$s; $b.FontSize=$t.size; $b.FontFamily=New-Object System.Windows.Media.FontFamily $t.font; $b.Language=[System.Windows.Markup.XmlLanguage]::GetLanguage($t.lang)
  if(-not $One){ $b.Width=$t.width; $b.TextWrapping='Wrap'; $b.LineHeight=$t.lineHeight; $b.LineStackingStrategy='BlockLineHeight' }; $b }
foreach($t in $list){
  $j=[regex]::Replace($t.text,'(?<=[^\s\u00a0])(?=[^\s\u00a0])',$wj)
  $w=@(); foreach($s in $t.text,$j){ $b=New-Text $t $s -One; $b.Measure((New-Object System.Windows.Size 5000,100)); $w+=[math]::Round($b.DesiredSize.Width,2) }
  $h=@(); foreach($s in $t.text,$j){ $b=New-Text $t $s; $b.Measure((New-Object System.Windows.Size $t.width,2000)); $h+=[math]::Round($b.DesiredSize.Height/$t.lineHeight) }
  [void]$o.AppendLine("$($t.id)  一行宽 $($w -join ' / ')  行数 $($h -join ' / ')")
}
foreach($t in ($list | Select-Object -First 9)){
  $g=New-Object System.Windows.Controls.StackPanel; $g.Orientation='Horizontal'; $g.Margin=New-Object System.Windows.Thickness 12,8,12,0
  foreach($s in $t.text,[regex]::Replace($t.text,'(?<=[^\s\u00a0])(?=[^\s\u00a0])',$wj)){ $b=New-Text $t $s; $b.Margin=New-Object System.Windows.Thickness 0,0,24,0; [void]$g.Children.Add($b) }
  [void]$sp.Children.Add($g)
}
$sp.Measure((New-Object System.Windows.Size 480,3000)); $sp.Arrange((New-Object System.Windows.Rect 0,0,480,$sp.DesiredSize.Height)); $sp.UpdateLayout()
$r=New-Object System.Windows.Media.Imaging.RenderTargetBitmap 960,([int]($sp.DesiredSize.Height*2)),192,192,([System.Windows.Media.PixelFormats]::Pbgra32); $r.Render($sp)
$e=New-Object System.Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($r)); $f=[IO.File]::Create($Png); $e.Save($f); $f.Close()
[IO.File]::WriteAllText($Out,$o.ToString(),(New-Object Text.UTF8Encoding $true))
