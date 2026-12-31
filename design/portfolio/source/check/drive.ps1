# Drives a headless Edge of its own over the local debugging port, for looking at pages: usage: drive.ps1 -Page x.html -Steps steps.json [-Query "?.."] [-W 1180 -H 1000 -Scale 1] [-Reduce] [-Port 9347]. Pictures go to shots\ beside it.
param([string]$Page,[string]$Steps,[int]$W=1180,[int]$H=1000,[double]$Scale=1,[string]$Query='',[switch]$Reduce,[int]$Port=9347)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $MyInvocation.MyCommand.Path
$edge='C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$prof=Join-Path ([IO.Path]::GetTempPath()) "studio-display-check-$Port"; [void](New-Item -ItemType Directory -Force (Join-Path $root 'shots'))
$arg=@('--headless=new','--disable-gpu','--disable-lcd-text','--hide-scrollbars','--no-first-run','--disable-sync','--disable-extensions','--disable-background-networking','--allow-file-access-from-files','--autoplay-policy=no-user-gesture-required',"--remote-debugging-port=$Port","--remote-allow-origins=*","--user-data-dir=`"$prof`"","--window-size=$W,$H",'about:blank')
$p=Start-Process -FilePath $edge -ArgumentList $arg -PassThru -WindowStyle Hidden
try {
  $t=$null; for($i=0;$i -lt 60 -and -not $t;$i++){ Start-Sleep -Milliseconds 150; try { $l=Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 2; $t=$l | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch {} }
  if(-not $t){ throw 'no page target' }
  $ws=New-Object System.Net.WebSockets.ClientWebSocket; $ws.Options.KeepAliveInterval=[TimeSpan]::FromSeconds(20)
  $ct=[Threading.CancellationToken]::None; $ws.ConnectAsync([Uri]$t.webSocketDebuggerUrl,$ct).Wait()
  $script:id=0; $script:events=New-Object System.Collections.ArrayList; $buf=New-Object byte[] 1048576
  function Recv { $ms=New-Object IO.MemoryStream; do { $seg=New-Object System.ArraySegment[byte] -ArgumentList @(,$buf); $r=$ws.ReceiveAsync($seg,$ct); if(-not $r.Wait(45000)){ throw "no answer from Edge for 45 s" }; $ms.Write($buf,0,$r.Result.Count) } while(-not $r.Result.EndOfMessage); [Text.Encoding]::UTF8.GetString($ms.ToArray()) }
  function Send($method,$params){ $script:id++; $my=$script:id; $j=@{id=$my;method=$method;params=$params}|ConvertTo-Json -Depth 8 -Compress; $b=[Text.Encoding]::UTF8.GetBytes($j); $seg=New-Object System.ArraySegment[byte] -ArgumentList @(,$b); $ws.SendAsync($seg,'Text',$true,$ct).Wait()
    while($true){ $s=Recv; if($s -match '"method":"Page\.loadEventFired"'){ $script:loaded=$true }; if($s -match '"method":"(Runtime\.exceptionThrown|Log\.entryAdded)"'){ [void]$script:events.Add($s) }; if($s -match "^\{`"id`":$my,"){ return $s } } }
  function Eval($js){ $s=Send 'Runtime.evaluate' @{expression=$js;awaitPromise=$true;returnByValue=$true}; $o=$s|ConvertFrom-Json; if($o.result.exceptionDetails){ 'ERR '+$o.result.exceptionDetails.exception.description } else { $v=$o.result.result.value; if($v -is [string]){$v}else{ $v|ConvertTo-Json -Depth 8 -Compress } } }
  [void](Send 'Page.enable' @{}); [void](Send 'Runtime.enable' @{}); [void](Send 'Log.enable' @{})
  [void](Send 'Emulation.setDeviceMetricsOverride' @{width=$W;height=$H;deviceScaleFactor=$Scale;mobile=$false})
  if($Reduce){ [void](Send 'Emulation.setEmulatedMedia' @{features=@(@{name='prefers-reduced-motion';value='reduce'})}) }
  if($Page -like 'http*'){ $url=$Page+$Query } else { $url='file:///'+((Resolve-Path $Page).Path -replace '\\','/')+$Query }
  $script:loaded=$false; [void](Send 'Page.navigate' @{url=$url}); while(-not $script:loaded){ if((Recv) -match '"method":"Page\.loadEventFired"'){ $script:loaded=$true } }; Start-Sleep -Milliseconds 300
  $list=Get-Content -LiteralPath $Steps -Raw -Encoding UTF8 | ConvertFrom-Json
  foreach($st in $list){
    if($st.eval){ $r=Eval $st.eval; if(-not $st.quiet){ '> '+$r } }
    if($st.wait){ Start-Sleep -Milliseconds ([int]$st.wait) }
    if($st.key){ foreach($k in @($st.key)){ $code=@{Escape=27;Enter=13;Tab=9;ArrowDown=40;ArrowUp=38;ArrowLeft=37;ArrowRight=39;Home=36;End=35;' '=32;ContextMenu=93;F10=121;PageUp=33;PageDown=34}[$k]; $q=@{type='rawKeyDown';key=$k;code=$k;windowsVirtualKeyCode=$code}; if($k -eq 'Enter'){ $q.type='keyDown'; $q.text="`r" } if($k -eq ' '){ $q.type='keyDown'; $q.text=' '; $q.code='Space' } if($st.shift){ $q.modifiers=8 }; [void](Send 'Input.dispatchKeyEvent' $q); [void](Send 'Input.dispatchKeyEvent' @{type='keyUp';key=$k;code=$q.code;windowsVirtualKeyCode=$code}); Start-Sleep -Milliseconds 40 } }
    if($st.hold){ [void](Send 'Input.dispatchKeyEvent' @{type='keyDown';key=' ';code='Space';windowsVirtualKeyCode=32;text=' '}); Start-Sleep -Milliseconds ([int]$st.hold); [void](Send 'Input.dispatchKeyEvent' @{type='keyUp';key=' ';code='Space';windowsVirtualKeyCode=32}) }
    if($st.click){ $xy=(Eval "(()=>{const e=$($st.click);e.scrollIntoView({block:'center',behavior:'instant'});const r=e.getBoundingClientRect();return Math.round(r.left+r.width/2)+','+Math.round(r.top+r.height/2)})()") -split ','; $b=if($st.button){$st.button}else{'left'}; foreach($ty in 'mousePressed','mouseReleased'){ [void](Send 'Input.dispatchMouseEvent' @{type=$ty;x=[double]$xy[0];y=[double]$xy[1];button=$b;clickCount=1}) } }
    if($st.shot){ $q=@{format='png'}; if($st.clip){ $c=(Eval "(()=>{const r=$($st.clip).getBoundingClientRect();return [r.left+scrollX,r.top+scrollY,r.width,r.height].join(',')})()") -split ','; $q.clip=@{x=[double]$c[0];y=[double]$c[1];width=[double]$c[2];height=[double]$c[3];scale=1}; $q.captureBeyondViewport=$true }
      $s=Send 'Page.captureScreenshot' $q; $m=[regex]::Match($s,'"data":"([^"]+)"'); [IO.File]::WriteAllBytes((Join-Path $root "shots\$($st.shot)"),[Convert]::FromBase64String($m.Groups[1].Value)); "shot $($st.shot)" }
  }
  foreach($e in $script:events){ $o=$e|ConvertFrom-Json; if($o.method -eq 'Runtime.exceptionThrown'){ 'EXC '+$o.params.exceptionDetails.exception.description } elseif($o.params.entry.level -eq 'error'){ 'LOG '+$o.params.entry.text } }
  "exceptions: $(@($script:events | Where-Object { $_ -match 'exceptionThrown' }).Count)"
} finally { try { if($ws -and $ws.State -eq 'Open'){ [void](Send 'Browser.close' @{}) } } catch {}; Start-Sleep -Milliseconds 300; if(-not $p.HasExited){ Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
