# Joins pictures from shots\ into one row, only for looking at them. usage: langs-sheet.ps1 out.png a.png,b.png
param([string]$Out,[string]$Files,[int]$Gap=12)
$ErrorActionPreference='Stop'; Add-Type -AssemblyName System.Drawing; $Dir=Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'shots'
$im=@($Files -split ',' | ForEach-Object { [Drawing.Image]::FromFile((Join-Path $Dir $_)) }); $w=[int](($im | Measure-Object Width -Sum).Sum+$Gap*($im.Count-1)); $h=[int](($im | Measure-Object Height -Maximum).Maximum)
$b=New-Object Drawing.Bitmap($w,$h); $g=[Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::FromArgb(255,0,160)); $x=0; foreach($i in $im){ $g.DrawImage($i,$x,0,$i.Width,$i.Height); $x+=$i.Width+$Gap }; $b.Save((Join-Path $Dir $Out)); $g.Dispose(); $b.Dispose(); $im | ForEach-Object { $_.Dispose() }
