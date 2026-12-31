# Drives my own headless Edge for langs.html with real mouse and key events.
# usage: langs-drive.ps1 -Page langs.html -Steps steps/langs-x.txt [-W 1440 -H 1000] [-Reduce] [-Mobile] [-Query '?l=de&t=dark'] -Port 9380
# The step file is plain text. A line that begins with @ is a command, lines after @eval up to the next @ are JavaScript:
#   @eval [quiet]   run JavaScript and print the value          @wait 500
#   @click <js element>   real left click in the middle, says when something else lies on top    @rclick  @dbl
#   @drag <js element> | 0.2 0.5 0.8 0.5 | 6   press, move in 6 steps, release (parts of the box)
#   @hover <js element>   @key Tab   @key shift+Tab   @tabs 40   press Tab 40 times, print WHO() after each
#   @shot name.png [| js element]   @page name.png   the whole page   @media reduce|none   @dark on|off   @size 390 844   @scale 2
param([string]$Page,[string]$Steps,[int]$W=1440,[int]$H=1000,[double]$Scale=1,[string]$Query='',[switch]$Reduce,[switch]$Mobile,[int]$Port=9380,[int]$Load=900)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $MyInvocation.MyCommand.Path
$edge='C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$prof=Join-Path $root "edge-cdp-$Port"
$arg=@('--headless=new','--disable-gpu','--hide-scrollbars','--no-first-run','--disable-sync','--disable-extensions','--disable-background-networking',"--remote-debugging-port=$Port","--remote-allow-origins=*","--user-data-dir=`"$prof`"","--window-size=$W,$H",'about:blank')
$p=Start-Process -FilePath $edge -ArgumentList $arg -PassThru -WindowStyle Hidden
$t0=Get-Date
try {
  $t=$null; for($i=0;$i -lt 60 -and -not $t;$i++){ Start-Sleep -Milliseconds 150; try { $l=Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 2; $t=$l | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch {} }
  if(-not $t){ throw 'no page target' }
  $ws=New-Object System.Net.WebSockets.ClientWebSocket; $ws.Options.KeepAliveInterval=[TimeSpan]::FromSeconds(20)
  $ct=[Threading.CancellationToken]::None; $ws.ConnectAsync([Uri]$t.webSocketDebuggerUrl,$ct).Wait()
  $script:id=0; $script:events=New-Object System.Collections.ArrayList; $buf=New-Object byte[] 1048576
  function Recv { $ms=New-Object IO.MemoryStream; do { $seg=New-Object System.ArraySegment[byte] -ArgumentList @(,$buf); $r=$ws.ReceiveAsync($seg,$ct); $r.Wait(); $ms.Write($buf,0,$r.Result.Count) } while(-not $r.Result.EndOfMessage); [Text.Encoding]::UTF8.GetString($ms.ToArray()) }
  function Send($method,$params){ $script:id++; $my=$script:id; $j=@{id=$my;method=$method;params=$params}|ConvertTo-Json -Depth 8 -Compress; $b=[Text.Encoding]::UTF8.GetBytes($j); $seg=New-Object System.ArraySegment[byte] -ArgumentList @(,$b); $ws.SendAsync($seg,'Text',$true,$ct).Wait()
    while($true){ $s=Recv; if($s -match '"method":"(Runtime\.exceptionThrown|Log\.entryAdded|Runtime\.consoleAPICalled)"'){ [void]$script:events.Add($s) }; if($s -match "^\{`"id`":$my,"){ return $s } } }
  function Eval($js){ $s=Send 'Runtime.evaluate' @{expression=$js;awaitPromise=$true;returnByValue=$true}; $o=$s|ConvertFrom-Json; if($o.result.exceptionDetails){ 'ERR '+$o.result.exceptionDetails.exception.description } else { $v=$o.result.result.value; if($v -is [string]){$v}else{ $v|ConvertTo-Json -Depth 8 -Compress } } }
  function Spot($js,$move){ Eval "(()=>{const e=$js;if(!e)return 'none';const at=()=>{const r=e.getBoundingClientRect(),x=r.left+r.width/2,y=r.top+r.height/2,h=document.elementFromPoint(x,y);return [x,y,h,!!h&&(h===e||e.contains(h))]};let p=at();if(!p[3]&&$(if($move){'1'}else{'0'})){e.scrollIntoView({block:'center',behavior:'instant'});p=at()}const h=p[2];return Math.round(p[0])+','+Math.round(p[1])+','+(p[3]?'ok':'COVERED by '+(h?h.tagName+'.'+h.className:'nothing'))})()" }
  function Mouse($type,$x,$y,$button,$n,$held){ $q=@{type=$type;x=[double]$x;y=[double]$y;button=$button;clickCount=$n}; if($held){ $q.buttons=1 }; [void](Send 'Input.dispatchMouseEvent' $q) }
  function Key($k){ $mod=0; if($k -like 'shift+*'){ $mod=8; $k=$k.Substring(6) }; $code=@{Escape=27;Enter=13;Tab=9;ArrowDown=40;ArrowUp=38;ArrowLeft=37;ArrowRight=39;Home=36;End=35;Space=32;ContextMenu=93;F10=121;PageUp=33;PageDown=34}[$k]
    $q=@{type='rawKeyDown';key=$k;code=$k;windowsVirtualKeyCode=$code;modifiers=$mod}; if($k -eq 'Enter'){ $q.type='keyDown'; $q.text="`r" }; if($k -eq 'Space'){ $q.type='keyDown'; $q.text=' '; $q.key=' ' }; [void](Send 'Input.dispatchKeyEvent' $q); [void](Send 'Input.dispatchKeyEvent' @{type='keyUp';key=$q.key;code=$k;windowsVirtualKeyCode=$code;modifiers=$mod}) }
  function Shot($name,$clip,$beyond){ $q=@{format='png'}; if($clip){ $q.clip=$clip; $q.captureBeyondViewport=[bool]$beyond }; $s=Send 'Page.captureScreenshot' $q; $m=[regex]::Match($s,'"data":"([^"]+)"'); [IO.File]::WriteAllBytes((Join-Path $root "shots\$name"),[Convert]::FromBase64String($m.Groups[1].Value)); "shot $name" }
  [void](Send 'Page.enable' @{}); [void](Send 'Runtime.enable' @{}); [void](Send 'Log.enable' @{})
  $script:w=$W; $script:h=$H; $script:sc=$Scale; function Size { [void](Send 'Emulation.setDeviceMetricsOverride' @{width=$script:w;height=$script:h;deviceScaleFactor=$script:sc;mobile=[bool]$Mobile}) }; Size
  $script:media=if($Reduce){'reduce'}else{''}; $script:dark=''; function Media { $f=@(); if($script:media){ $f+=@{name='prefers-reduced-motion';value=$script:media} }; if($script:dark){ $f+=@{name='prefers-color-scheme';value=$script:dark} }; [void](Send 'Emulation.setEmulatedMedia' @{features=$f}) }; if($Reduce){ Media }
  $url='file:///'+((Resolve-Path $Page).Path -replace '\\','/')+$Query
  [void](Send 'Page.navigate' @{url=$url}); Start-Sleep -Milliseconds $Load
  $lines=[IO.File]::ReadAllLines((Resolve-Path $Steps).Path,[Text.Encoding]::UTF8); $i=0
  while($i -lt $lines.Count){
    $ln=$lines[$i]; $i++; if($ln -notmatch '^@(\w+)\s*(.*)$'){ continue }; $cmd=$matches[1]; $rest=$matches[2].Trim()
    switch($cmd){
      'eval' { $js=New-Object Text.StringBuilder; while($i -lt $lines.Count -and $lines[$i] -notmatch '^@\w'){ [void]$js.AppendLine($lines[$i]); $i++ }; $r=Eval $js.ToString(); if($rest -ne 'quiet' -or ($r -is [string] -and $r.StartsWith('ERR'))){ '> '+$r } }
      'say' { "== $rest" }
      'wait' { Start-Sleep -Milliseconds ([int]$rest) }
      { $_ -in 'click','rclick','dbl','hover' } { $xy=(Spot $rest $true) -split ',',3; if($xy[0] -eq 'none'){ "NO ELEMENT $rest"; break }; if($xy[2] -ne 'ok'){ "$($xy[2]) : $rest" }; Mouse 'mouseMoved' $xy[0] $xy[1] 'none' 0; if($cmd -eq 'hover'){ break }; $b=if($cmd -eq 'rclick'){'right'}else{'left'}; Mouse 'mousePressed' $xy[0] $xy[1] $b 1; Mouse 'mouseReleased' $xy[0] $xy[1] $b 1; if($cmd -eq 'dbl'){ Mouse 'mousePressed' $xy[0] $xy[1] $b 2; Mouse 'mouseReleased' $xy[0] $xy[1] $b 2 } }
      'drag' { $a=$rest -split '\|'; $n=if($a.Count -gt 2){[int]$a[2]}else{6}; $f=$a[1].Trim() -split '\s+'; [void](Spot $a[0].Trim() $true); $c=(Eval "(()=>{const r=$($a[0].Trim()).getBoundingClientRect();return [r.left,r.top,r.width,r.height].join(',')})()") -split ','; $x0=[double]$c[0]+[double]$f[0]*[double]$c[2]; $y0=[double]$c[1]+[double]$f[1]*[double]$c[3]; $x1=[double]$c[0]+[double]$f[2]*[double]$c[2]; $y1=[double]$c[1]+[double]$f[3]*[double]$c[3]; Mouse 'mouseMoved' $x0 $y0 'none' 0; Mouse 'mousePressed' $x0 $y0 'left' 1; for($k=1;$k -le $n;$k++){ Mouse 'mouseMoved' ($x0+($x1-$x0)*$k/$n) ($y0+($y1-$y0)*$k/$n) 'left' 0 $true; Start-Sleep -Milliseconds 30 }; Mouse 'mouseReleased' $x1 $y1 'left' 1 }
      'key' { foreach($k in ($rest -split '\s+')){ Key $k; Start-Sleep -Milliseconds 40 } }
      'tabs' { $n=[int]($rest -split '\s+')[0]; $k=if($rest -match 'back'){'shift+Tab'}else{'Tab'}; for($q=1;$q -le $n;$q++){ Key $k; '{0,3} {1}' -f $q,(Eval 'WHO()') } }
      'shot' { $a=$rest -split '\|',2; if($a.Count -gt 1){ $c=(Eval "(()=>{const r=$($a[1].Trim()).getBoundingClientRect();return [r.left+scrollX,r.top+scrollY,r.width,r.height].join(',')})()") -split ','; Shot $a[0].Trim() @{x=[double]$c[0];y=[double]$c[1];width=[double]$c[2];height=[double]$c[3];scale=1} $true } else { Shot $a[0].Trim() } }
      'page' { $c=(Eval "document.documentElement.scrollWidth+','+document.documentElement.scrollHeight") -split ','; Shot $rest @{x=0.0;y=0.0;width=[double]$c[0];height=[double]$c[1];scale=1} $true }
      'media' { $script:media=if($rest -eq 'reduce'){'reduce'}else{'no-preference'}; Media }
      'dark' { $script:dark=if($rest -eq 'on'){'dark'}else{'light'}; Media }
      'size' { $a=$rest -split '\s+'; $script:w=[int]$a[0]; $script:h=[int]$a[1]; Size }
      'scale' { $script:sc=[double]$rest; Size }
      default { "unknown command $cmd" }
    }
  }
  foreach($e in $script:events){ $o=$e|ConvertFrom-Json; if($o.method -eq 'Runtime.exceptionThrown'){ 'EXC '+$o.params.exceptionDetails.exception.description } elseif($o.method -eq 'Runtime.consoleAPICalled'){ 'CONSOLE '+$o.params.type+' '+(($o.params.args | ForEach-Object { $_.value }) -join ' ') } elseif($o.params.entry.level -eq 'error'){ 'LOG '+$o.params.entry.text } }
  "exceptions: $(@($script:events | Where-Object { $_ -match 'exceptionThrown' }).Count)   $([Math]::Round(((Get-Date)-$t0).TotalSeconds,1)) s"
} finally { try { if($ws -and $ws.State -eq 'Open'){ [void](Send 'Browser.close' @{}) } } catch {}; Start-Sleep -Milliseconds 300; if(-not $p.HasExited){ Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
