# Draws every file in export\ again, from the sources in this folder, with a headless Edge. Nothing is sent anywhere.
#   powershell -NoProfile -ExecutionPolicy Bypass -File export.ps1                    everything
#   powershell -NoProfile -ExecutionPolicy Bypass -File export.ps1 -Only ads,poster   only files whose path contains one of these
#   -NoFilms leaves out the videos, which take the longest.
# Smoothing of type for a screen (ClearType) is off: it would leave coloured edges in the pictures.
param([string[]]$Only, [switch]$NoFilms, [string]$Out, [int]$Port = 9391)
$ErrorActionPreference = 'Stop'
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Out) { $Out = Join-Path (Split-Path -Parent $here) 'export' }
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$home2 = Join-Path ([IO.Path]::GetTempPath()) "studio-display-export-$Port"
$address = ([Uri](Join-Path $here 'sheet.html')).AbsoluteUri
$arguments = '--headless=new', '--disable-gpu', '--disable-lcd-text', '--hide-scrollbars', '--no-first-run', '--disable-sync', '--disable-extensions', '--disable-background-networking', '--allow-file-access-from-files', "--remote-debugging-port=$Port", '--remote-allow-origins=*', "--user-data-dir=`"$home2`"", $address
$browser = Start-Process -FilePath $edge -ArgumentList $arguments -PassThru -WindowStyle Hidden
$none = [Threading.CancellationToken]::None
$script:id = 0
$buffer = New-Object byte[] 1048576
$socket = New-Object System.Net.WebSockets.ClientWebSocket

function Receive-Message {
    $all = New-Object IO.MemoryStream
    do { $part = $socket.ReceiveAsync((New-Object ArraySegment[byte] -ArgumentList @(, $buffer)), $none); if (-not $part.Wait(300000)) { throw 'No answer from Edge for five minutes.' }; $all.Write($buffer, 0, $part.Result.Count) } while (-not $part.Result.EndOfMessage)
    [Text.Encoding]::UTF8.GetString($all.ToArray())
}
function Send-Command([string]$Method, $Parameters = @{}) {
    $script:id++; $mine = $script:id
    $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = $mine; method = $Method; params = $Parameters } | ConvertTo-Json -Depth 8 -Compress))
    $socket.SendAsync((New-Object ArraySegment[byte] -ArgumentList @(, $bytes)), 'Text', $true, $none).Wait()
    while ($true) { $answer = Receive-Message; if ($answer.StartsWith("{`"id`":$mine,")) { return $answer } }
}
function Invoke-Page([string]$Script) {
    $answer = Send-Command 'Runtime.evaluate' @{ expression = $Script; awaitPromise = $true; returnByValue = $true }
    if ($answer -match '"exceptionDetails"') { throw "The page says: $($answer.Substring(0, [Math]::Min(600, $answer.Length)))" }
    $value = [regex]::Match($answer, '"value":"([^"\\]*)"'); if ($value.Success) { $value.Groups[1].Value } else { ($answer | ConvertFrom-Json).result.result.value }
}

try {
    $page = $null
    for ($i = 0; $i -lt 80 -and -not $page; $i++) { Start-Sleep -Milliseconds 150; try { $tabs = Invoke-RestMethod "http://127.0.0.1:$Port/json/list" -TimeoutSec 2; $page = $tabs | Where-Object { $_.type -eq 'page' -and $_.url -eq $address } | Select-Object -First 1 } catch { } }
    if (-not $page) { throw 'Edge did not start.' }
    $socket.Options.KeepAliveInterval = [TimeSpan]::FromSeconds(20); $socket.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $none).Wait()
    [void](Send-Command 'Page.enable'); [void](Send-Command 'Runtime.enable')
    for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 150; if ((Invoke-Page "String(typeof SET !== 'undefined' && document.readyState === 'complete')") -eq 'true') { break } }
    [void](Invoke-Page "ready.then(() => 'ok')")
    $list = (Invoke-Page 'list()') | Where-Object { $f = $_.file; (-not $Only) -or @($Only | Where-Object { $f.Contains($_) }).Count }
    if ($NoFilms) { $list = $list | Where-Object { $_.file -notlike '*.mp4' } }
    foreach ($item in $list) {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        if ($item.kind -eq 'data') { $data = Invoke-Page "give($($item.i))" }
        else {
            [void](Send-Command 'Emulation.setDeviceMetricsOverride' @{ width = [int]$item.w; height = [int]$item.h; deviceScaleFactor = [double]$item.scale; mobile = $false })
            [void](Invoke-Page "put($($item.i))")
            if ($item.kind -eq 'pdf') {
                # a page is 96 units to the inch; the drawing is scaled to the sheet
                $scale = $item.inches[0] * 96 / $item.w
                $answer = Send-Command 'Page.printToPDF' @{ paperWidth = [double]$item.inches[0]; paperHeight = [double]$item.inches[1]; marginTop = 0; marginBottom = 0; marginLeft = 0; marginRight = 0; printBackground = $true; scale = $scale; pageRanges = '1' }
            } else { $answer = Send-Command 'Page.captureScreenshot' @{ format = 'png'; clip = @{ x = 0; y = 0; width = [int]$item.w; height = [int]$item.h; scale = 1 } } }
            $data = [regex]::Match($answer, '"data":"([^"]+)"').Groups[1].Value
            if (-not $data) { throw "Nothing came back for $($item.file)" }
        }
        $path = Join-Path $Out ($item.file -replace '/', '\')
        [void](New-Item -ItemType Directory -Force (Split-Path -Parent $path))
        $bytes = [Convert]::FromBase64String($data); [IO.File]::WriteAllBytes($path, $bytes)
        '{0,-34} {1,9:n0} bytes {2,6:n1} s' -f $item.file, $bytes.Length, $watch.Elapsed.TotalSeconds
    }
} finally {
    try { if ($socket.State -eq 'Open') { [void](Send-Command 'Browser.close') } } catch { }
    Start-Sleep -Milliseconds 400
    if (-not $browser.HasExited) { Stop-Process -Id $browser.Id -Force -ErrorAction SilentlyContinue }
}
