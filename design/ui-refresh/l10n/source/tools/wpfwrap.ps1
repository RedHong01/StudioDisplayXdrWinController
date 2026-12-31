# WPF 里一段话折在哪里。只在内存里排版，不开窗口
param([string]$In,[string]$Out)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,PresentationFramework,WindowsBase
$list=[IO.File]::ReadAllText($In,[Text.Encoding]::UTF8) | ConvertFrom-Json
$o=New-Object System.Text.StringBuilder
foreach($t in $list){
  $b=New-Object System.Windows.Controls.TextBlock
  $b.Text=$t.text; $b.FontSize=$t.size; $b.Width=$t.width; $b.TextWrapping='Wrap'
  $b.FontFamily=New-Object System.Windows.Media.FontFamily $t.font
  $b.Language=[System.Windows.Markup.XmlLanguage]::GetLanguage($t.lang)
  if($t.lineHeight){ $b.LineHeight=$t.lineHeight; $b.LineStackingStrategy='BlockLineHeight' }
  $b.Measure((New-Object System.Windows.Size $t.width,2000)); $b.Arrange((New-Object System.Windows.Rect 0,0,$t.width,2000))
  $p=$b.ContentStart; $lines=@(); $cur=''; $y=$null
  while($p -and $p.CompareTo($b.ContentEnd) -lt 0){
    if($p.GetPointerContext('Forward') -eq 'Text'){
      $run=$p.GetTextInRun('Forward')
      for($i=0;$i -lt $run.Length;$i++){
        $q=$p.GetPositionAtOffset($i); $r=$q.GetCharacterRect('Forward')
        if($y -ne $null -and [math]::Abs($r.Top-$y) -gt 3){ $lines+=$cur; $cur='' }
        $y=$r.Top; $cur+=$run[$i]
      }
      $p=$p.GetPositionAtOffset($run.Length)
    } else { $p=$p.GetNextContextPosition('Forward') }
  }
  $lines+=$cur
  [void]$o.AppendLine("== $($t.id)  高 $([math]::Round($b.DesiredSize.Height,1))"); foreach($l in $lines){ [void]$o.AppendLine("  |$l|") }
}
[IO.File]::WriteAllText($Out,$o.ToString(),(New-Object Text.UTF8Encoding $true))
