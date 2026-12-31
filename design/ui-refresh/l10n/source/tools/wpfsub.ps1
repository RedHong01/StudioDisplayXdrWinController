# 只留韩文界面用到的字，字体能小到多少：WPF 自带 ComputeSubset。结果只在内存里量大小，不写文件
param([string]$Json,[string[]]$Font)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationCore,WindowsBase
$t=[IO.File]::ReadAllText($Json,[Text.Encoding]::UTF8); $han=@($t.ToCharArray() | Where-Object { [int]$_ -ge 0xAC00 -and [int]$_ -le 0xD7A3 } | Select-Object -Unique)
"韩文界面用到 $($han.Count) 个不同的韩文字"
foreach($f in $Font){
  $g=New-Object System.Windows.Media.GlyphTypeface ([Uri]("file:///"+($f -replace '\\','/')))
  $ids=New-Object 'System.Collections.Generic.List[uint16]'; $ids.Add(0); $miss=0
  foreach($c in $han){ $i=[uint16]0; if($g.CharacterToGlyphMap.TryGetValue([int]$c,[ref]$i)){ $ids.Add($i) } else { $miss++ } }
  try { $b=$g.ComputeSubset($ids); "$(Split-Path $f -Leaf): 原来 $([int]((Get-Item -LiteralPath $f).Length/1KB)) KB, 只留这些字 $([int]($b.Length/1KB)) KB, 缺 $miss" } catch { "$(Split-Path $f -Leaf): 不行 — $($_.Exception.InnerException.Message)$($_.Exception.Message)" }
}
