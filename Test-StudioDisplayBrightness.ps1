[CmdletBinding()]
param([string]$SourceRoot)

# Checks that the built-in panel and the XDR keep separate brightness levels. The brightness code under test
# is the project's own; Windows, the panel and the XDR are simulated, so nothing on this PC changes.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

# Load named functions only. No worker starts.
$definitions = foreach ($source in @(
        @{ File = "StudioDisplayHid.ps1"; Functions = "Test-StudioDisplayOwnsBrightnessKeys", "Step-StudioDisplayBrightness", "Invoke-StudioDisplaySdrWhiteOperation",
            "Read-InternalPanelHold", "Save-InternalPanelHold", "Restore-InternalPanelBrightness", "Invoke-StudioDisplayHidOperation", "Get-StudioDisplayRuntimeState", "Read-StudioDisplaySharedText" },
        @{ File = "SystemBrightnessMirror.ps1"; Functions = "Write-Problem", "Get-SuppressedDirection", "Get-BrightnessKeyStep",
            "New-BrightnessState", "Read-PanelLevel", "Set-PanelRest", "Update-PanelHold", "Invoke-XdrBrightnessStep", "Invoke-BrightnessCycle" },
        @{ File = "BrightnessKeyBridge.ps1"; Functions = @("Invoke-BrightnessKey") }
    )) {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot $source.File), [ref]$null, [ref]$null)
    foreach ($name in $source.Functions) {
        $node = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
        if (-not $node) { throw "Missing function $name in $($source.File)" }
        $node.Extent.Text
    }
}
. ([scriptblock]::Create($definitions -join "`n"))

$fixture = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayBrightnessTest-" + [Guid]::NewGuid().ToString("N"))
$coordinationRoot = $fixture
$suppressionFile = Join-Path $fixture "BrightnessKeySuppression.txt"
$holdFile = Join-Path $fixture "InternalPanelBrightness.json"
$StepPercent = 5
$rawInputGraceMilliseconds = 0
$settleSeconds = 3
$planLevelMilliseconds = 0
$panelSearchSeconds = 30
$unknownPanelPercent = 70

# --- the simulated PC ---
function Set-PcPanel {
    param([int]$Level)
    if ($pc.Panel[$pc.Plan] -ne $Level) {
        $pc.Panel[$pc.Plan] = $Level
        $pc.Reported.Add($Level)
    }
}
function Push-Key {
    # A built-in brightness key: Windows moves the panel by 10 and reports only real changes.
    param([ValidateSet("Up", "Down")][string]$Key, [int]$Times = 1)
    for ($i = 0; $i -lt $Times; $i++) {
        Set-PcPanel ([Math]::Max(0, [Math]::Min(100, $pc.Panel[$pc.Plan] + $(if ($Key -eq "Up") { 10 } else { -10 }))))
    }
}
function Switch-PcPlan {
    # -Late: the level follows only when Complete-PcPlan or the worker's wait lets it.
    param([string]$Plan, [switch]$Late)
    $before = $pc.Panel[$pc.Plan]
    $pc.Plan = $Plan
    if ($pc.Panel[$Plan] -eq $before) { return }
    $pc.LateLevel = $pc.Panel[$Plan]
    $pc.Panel[$Plan] = $before
    if (-not $Late) { Complete-PcPlan }
}
function Complete-PcPlan {
    if ($null -eq $pc.LateLevel) { return }
    $level = $pc.LateLevel
    $pc.LateLevel = $null
    Set-PcPanel $level
}
function Receive-PanelLevels {
    param($State)
    Complete-PcPlan
    $pc.Reported.ToArray()
    $pc.Reported.Clear()
}
function Get-ActivePowerPlan { $pc.Plan }
function Get-InternalPanelHoldPath { $holdFile }
function Get-StudioDisplayConnectionSnapshot {
    [pscustomobject]@{ Known = $pc.TopologyKnown; StudioActive = $pc.XdrLit; InternalActive = $pc.PanelLit }
}
function Get-InternalPanelBrightness {
    if ($pc.HasPanel) { [pscustomobject]@{ InstanceName = "panel"; Percent = $pc.Panel[$pc.Plan]; Levels = $pc.PanelLevels } }
}
function Set-InternalPanelBrightness {
    param([int]$Percent)
    if (-not $pc.PanelWritable) { throw "Access denied" }
    if ($pc.PanelLit) { $pc.LitWrites++ }
    if ($pc.PanelIgnoresWrites) { return }
    if ($pc.PressDuringWrite) {
        $key = $pc.PressDuringWrite
        $pc.PressDuringWrite = $null
        Push-Key $key
    }
    Set-PcPanel $Percent
}
function Get-StudioDisplayHdrSdrBrightness {
    if ($pc.WhileReading) { & $pc.WhileReading }
    if ($pc.Hdr) { [pscustomobject]@{ Percent = $pc.Sdr } }
}
function Set-StudioDisplayHdrSdrBrightness { param([int]$Percent) $pc.Sdr = $Percent; $pc.XdrWrites++ }
function Get-StudioDisplayBrightnessPercent { if (-not $pc.XdrLit) { throw "No XDR" }; $pc.Xdr }
function Set-StudioDisplayBrightnessPercent { param([int]$Percent) if (-not $pc.XdrLit) { throw "No XDR" }; $pc.Xdr = $Percent; $pc.XdrWrites++ }
# The real one would find the window of the tray that runs on this PC and show it the levels of this test.
function Send-StudioDisplayKeyNotice { param([int]$To, [string]$Control) $pc.Notices.Add("$To $Control".Trim()) }
function Write-Log { param([string]$Message) $script:logged += $Message }
function Write-BridgeLog { param([string]$Message) $script:logged += $Message }

# --- helpers ---
function Invoke-Worker {
    # Runs the mirror's pass over whatever Windows has reported. -Settled lets the settling time pass first.
    param([switch]$Settled)
    if ($Settled) { $state.SettledAt = [DateTime]::UtcNow }
    $levels = $pc.Reported.ToArray()
    $pc.Reported.Clear()
    Invoke-BrightnessCycle -State $state -Levels $levels
}
function Start-Worker {
    $script:state = New-BrightnessState
    Invoke-Worker
    Invoke-Worker -Settled
    Invoke-Worker
}
# A virus scanner may hold a file for a moment after it was written.
function Invoke-FileAction {
    param([scriptblock]$Action)
    for ($try = 1; ; $try++) {
        try { & $Action; return } catch { if ($try -ge 50) { throw }; Start-Sleep -Milliseconds 100 }
    }
}
function New-Pc {
    param([int]$Panel = 60, [int]$Xdr = 50, [switch]$PanelLit, [switch]$Hdr, [int[]]$PanelLevels = 0..100)
    Invoke-FileAction { foreach ($file in $suppressionFile, $holdFile) { [IO.File]::Delete($file) } }
    $script:pc = @{
        Plan = "performance"
        Panel = @{ performance = $Panel; balanced = 68 }
        PanelLevels = $PanelLevels
        PanelLit = $PanelLit.IsPresent
        HasPanel = $true
        PanelWritable = $true
        PanelIgnoresWrites = $false
        LitWrites = 0 # to the panel while it was lit
        PressDuringWrite = $null
        LateLevel = $null
        WhileReading = $null
        XdrLit = $true
        TopologyKnown = $true
        Hdr = $Hdr.IsPresent
        Xdr = $Xdr
        Sdr = $Xdr
        XdrWrites = 0
        Reported = New-Object System.Collections.Generic.List[int]
        Notices = New-Object System.Collections.Generic.List[string]
    }
    $script:logged = @()
    $script:reportedProblems = @{}
    $script:xdrOwnsKeys = $false
}
function Set-Lid {
    # Closing the lid leaves only the XDR lit.
    param([ValidateSet("Open", "Closed")][string]$Lid)
    $pc.PanelLit = $Lid -eq "Open"
    Invoke-Worker
    Invoke-Worker -Settled
    Invoke-Worker
}
$results = New-Object System.Collections.Generic.List[object]
function Assert-State {
    # Each argument is a property to compare, for example @{ Panel = 90; Xdr = 55 }.
    param([string]$Name, [hashtable]$Expected)
    $actual = @{
        Panel = $pc.Panel[$pc.Plan]; Xdr = $pc.Xdr; Sdr = $pc.Sdr; XdrWrites = $pc.XdrWrites; LitWrites = $pc.LitWrites
        Hold = if (Test-Path -LiteralPath $holdFile) { $h = (Read-InternalPanelHold)[$pc.Plan]; if ($h) { "$($h.Own)>$($h.Resting)" } else { "other plan" } } else { "none" }
    }
    $wrong = @($Expected.Keys | Where-Object { [string]$actual[$_] -ne [string]$Expected[$_] } | Sort-Object |
        ForEach-Object { "$_ is $($actual[$_]), expected $($Expected[$_])" })
    $results.Add([pscustomobject]@{ Name = $Name; Passed = $wrong.Count -eq 0; Detail = $wrong -join "; " })
}
function Assert-That {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $results.Add([pscustomobject]@{ Name = $Name; Passed = $Passed; Detail = $Detail })
}

[IO.Directory]::CreateDirectory($fixture) | Out-Null
try {
    New-Pc -Panel 100
    Start-Worker
    Assert-State "start never writes the XDR; a dark panel at 100% rests at 85%" @{ Xdr = 50; XdrWrites = 0; Panel = 85; Hold = "100>85" }
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "panel at 100%: the up key still brightens the XDR" @{ Xdr = 55; XdrWrites = 1; Panel = 85 }
    Push-Key Down; Invoke-Worker; Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "panel at 100%: the down key dims the XDR" @{ Xdr = 45; XdrWrites = 3; Panel = 85 }
    Set-Lid Open
    Assert-State "opening the lid brings back the panel's own 100%" @{ Xdr = 45; XdrWrites = 3; Panel = 100; Hold = "none" }
    Push-Key Down -Times 3; Invoke-Worker; Invoke-Worker
    Assert-State "a lit panel keeps its keys; the XDR does not move" @{ Xdr = 45; XdrWrites = 3; Panel = 70 }
    Set-Lid Closed
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "closing the lid hands the keys to the XDR and keeps the panel's 70%" @{ Xdr = 50; Panel = 70; Hold = "none" }

    New-Pc -Panel 100 -PanelLit
    Start-Worker
    $pc.PanelLit = $false; Invoke-Worker
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "right after closing the lid, the up key works at 100% too" @{ Xdr = 55; Panel = 85; Hold = "100>85" }
    foreach ($level in 5, 95) {
        New-Pc -Panel $level -PanelLit
        Start-Worker
        $pc.PanelLit = $false; Push-Key $(if ($level -eq 5) { "Up" } else { "Down" }); Invoke-Worker; Invoke-Worker; Invoke-Worker -Settled
        $toward = [Math]::Sign(50 - $level)
        Assert-State "nor is the first press after closing the lid undone at $level%" @{ Xdr = 50 + 5 * $toward; XdrWrites = 1; Panel = $level + 10 * $toward; Hold = "$level>$($level + 10 * $toward)" }
    }
    New-Pc -Panel 70 -PanelLit
    Start-Worker
    $pc.Panel.performance = 100
    Set-Lid Closed
    Assert-State "a level that Windows changed without telling is not taken for key presses" @{ Xdr = 50; XdrWrites = 0; Hold = "100>85" }
    New-Pc -Panel 70 -PanelLit
    Start-Worker
    Set-Lid Closed; Set-Lid Open
    $pc.Panel.performance = 100; Invoke-Worker -Settled; Invoke-Worker
    $pc.PanelLit = $false; Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "nor does it turn the first key press after closing the lid around" @{ Xdr = 45; XdrWrites = 1; Hold = "100>85" }

    New-Pc -Panel 0 -PanelLit
    Start-Worker
    Set-Lid Closed
    Push-Key Down; Invoke-Worker; Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "panel at 0%: the down key still dims the XDR" @{ Xdr = 40; Panel = 15; Hold = "0>15" }
    Set-Lid Open
    Assert-State "a panel that was set to 0% returns to 0%" @{ Panel = 0; Hold = "none" }
    Set-Lid Closed
    Start-Worker
    Switch-PcPlan balanced; Invoke-Worker; $pc.Panel.performance = 0; Switch-PcPlan performance; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "a new worker knows that the panel's own 0% was chosen" @{ Xdr = 40; Panel = 15; Hold = "0>15" }
    $pc.PanelLit = $true; Invoke-Worker; $pc.Reported.Clear(); Set-Lid Closed
    Assert-State "and still does after a return to 0% that Windows did not report" @{ Xdr = 40; Panel = 15; Hold = "0>15" }

    New-Pc -Panel 95
    Start-Worker
    $pc.PanelLit = $true; Set-PcPanel 95; Invoke-Worker
    Push-Key Down; Invoke-Worker; Invoke-Worker -Settled; Invoke-Worker
    Assert-State "a key on a panel that has just been lit counts, also if it leads to the level of the rest" @{ Panel = 85; Hold = "none"; XdrWrites = 0 }
    New-Pc -Panel 100
    Start-Worker
    $pc.PanelLit = $true; Set-PcPanel 100; Invoke-Worker
    $pc.PanelLit = $false; Invoke-Worker
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "after a panel was lit for a moment only, the up key works at once" @{ Xdr = 55; Panel = 85; Hold = "100>85" }
    foreach ($level in 5, 10, 20, 30) {
        New-Pc -Panel $level -PanelLit
        Start-Worker
        $pc.PanelLit = $false; Set-PcPanel 0; Invoke-Worker; Invoke-Worker -Settled
        Assert-State "a panel at $level% that reports 0% on going dark does not dim the XDR" @{ Xdr = 50; XdrWrites = 0; Panel = [Math]::Max(15, $level) }
    }

    New-Pc -Panel 0
    Start-Worker
    Assert-State "0% found on a dark panel becomes a visible level" @{ Panel = 70; XdrWrites = 0 }
    $pc.PanelLit = $true; Invoke-Worker; Invoke-Worker
    Assert-State "that guess is never written to the lit panel" @{ Panel = 70; LitWrites = 0; Hold = "none" }
    Set-PcPanel 100; Invoke-Worker; Set-Lid Closed
    Assert-State "so the level that Windows gives it a moment later is its own" @{ XdrWrites = 0; Panel = 85; Hold = "100>85" }

    New-Pc
    Start-Worker
    Push-Key Down -Times 3; Invoke-Worker; Invoke-Worker
    Assert-State "three quick presses are one XDR write" @{ Xdr = 35; XdrWrites = 1; Panel = 60 }
    Push-Key Down; Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "down then up cancels out" @{ Xdr = 35; XdrWrites = 1; Panel = 60 }
    New-Pc -Panel 20
    Start-Worker
    Push-Key Down -Times 2; Invoke-Worker; Invoke-Worker
    Assert-State "a press that takes the dark panel to 0% counts as well" @{ Xdr = 40; XdrWrites = 1; Panel = 20 }
    New-Pc -Xdr 35
    Start-Worker
    for ($i = 0; $i -lt 12; $i++) { Push-Key Up; Invoke-Worker }
    Invoke-Worker
    Assert-State "a held key keeps stepping" @{ Xdr = 95; Panel = 60 }
    Push-Key Up -Times 2; Invoke-Worker; Invoke-Worker
    $writes = $pc.XdrWrites
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "the XDR stops at 100% without further writes" @{ Xdr = 100; XdrWrites = $writes; Panel = 60 }

    New-Pc
    Start-Worker
    $pc.PressDuringWrite = "Down"
    Push-Key Down; Invoke-Worker; Invoke-Worker; Invoke-Worker
    Assert-State "a press that lands during the write-back counts once" @{ Xdr = 40; XdrWrites = 2; Panel = 60 }
    Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "the next press after that counts once" @{ Xdr = 35; XdrWrites = 3; Panel = 60 }

    New-Pc
    Start-Worker
    Invoke-BrightnessKey -Increase $false -WindowsActsToo $true
    Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "an external keyboard's key is not counted twice" @{ Xdr = 45; XdrWrites = 1; Panel = 60 }
    $reader = [IO.File]::Open($suppressionFile, "Open", "Read", "ReadWrite")
    try { Invoke-BrightnessKey -Increase $true -WindowsActsToo $true }
    finally { $reader.Dispose() }
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "nor is it lost while the mirror reads the marker of the last one" @{ Xdr = 50; XdrWrites = 2; Panel = 60 }
    Invoke-FileAction { [IO.File]::WriteAllText($suppressionFile, "$([DateTime]::UtcNow.AddSeconds(-2).ToString("o"))|up  ") }
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "two seconds later, the built-in keyboard's key counts again" @{ Xdr = 55; XdrWrites = 3; Panel = 60 }
    New-Pc -PanelLit
    Start-Worker
    Invoke-BrightnessKey -Increase $false -WindowsActsToo $true
    Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "with both displays lit, that key belongs to the panel" @{ Xdr = 50; XdrWrites = 0; Panel = 50 }
    Invoke-BrightnessKey -Increase $true -WindowsActsToo $false
    Assert-State "a key that Windows ignores (F14/F15) still sets the XDR" @{ Xdr = 55; Panel = 50 }

    # Without a parameter, both services do what the user has set in the panel, also while they run.
    foreach ($module in "StudioDisplayState.ps1", "StudioDisplaySettings.ps1") { . (Join-Path $SourceRoot $module) }
    $mirrorRoot = $bridgeRoot = $fixture
    $StepPercent = 0
    $settingsFile = Join-Path $fixture "StudioDisplaySettings.json"
    foreach ($case in @("", 5), @('{ "KeyStep": 10 }', 10), @('{ "KeyStep": 1 }', 1), @('{ "KeyStep": 99 }', 5), @('{ "KeyStep": "2" }', 5)) {
        if ($case[0]) {
            [IO.File]::WriteAllText($settingsFile, $case[0])
            [IO.File]::SetLastWriteTimeUtc($settingsFile, [DateTime]::UtcNow.AddMinutes(-$case[1] - $case[0].Length))
        }
        New-Pc
        Start-Worker
        Push-Key Up; Invoke-Worker; Invoke-Worker
        $built = $pc.Xdr
        Invoke-BrightnessKey -Increase $false -WindowsActsToo $false
        Invoke-BrightnessKey -Increase $false -WindowsActsToo $false
        Assert-State "one press is $($case[1])% on both kinds of keyboard with the settings '$($case[0])'" @{ Xdr = 50 - $case[1] }
        if ($built -ne 50 + $case[1]) { Assert-State "and on the built-in keyboard" @{ Xdr = 50 + $case[1] - $built } }
    }
    [IO.File]::Delete($settingsFile)
    $StepPercent = 5

    New-Pc
    Start-Worker
    Switch-PcPlan balanced; Invoke-Worker; Switch-PcPlan performance; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "a brief power plan switch is not a key press" @{ Xdr = 50; XdrWrites = 0; Panel = 60; Hold = "none" }
    Switch-PcPlan balanced; Switch-PcPlan performance; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "the same switch, noticed too late" @{ Xdr = 50; XdrWrites = 0; Panel = 60 }
    New-Pc -Panel 78
    Start-Worker
    Switch-PcPlan balanced; Invoke-Worker; Switch-PcPlan performance; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "a plan switch of exactly ten points is not a key press" @{ Xdr = 50; XdrWrites = 0; Panel = 78 }
    Switch-PcPlan balanced -Late; Invoke-Worker; Complete-PcPlan; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "nor if the level follows after the worker has seen the new plan" @{ Xdr = 50; XdrWrites = 0; Panel = 68 }
    New-Pc -Panel 100
    Start-Worker
    Set-PcPanel 100; Invoke-Worker
    Assert-State "Windows putting the dark panel back to its 100% is not a key press" @{ Xdr = 50; XdrWrites = 0; Panel = 85; Hold = "100>85" }
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "and the up key works again at once" @{ Xdr = 55; Panel = 85 }
    New-Pc -Panel 100
    Start-Worker
    Switch-PcPlan balanced; Invoke-Worker; Invoke-Worker -Settled; Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "keys work under the other power plan too" @{ Xdr = 55; Panel = 68; Hold = "other plan" }
    $pc.PanelLit = $true; Invoke-Worker; Invoke-Worker -Settled; Switch-PcPlan performance; Invoke-Worker; Invoke-Worker
    Assert-State "each power plan gets its own panel level back" @{ Panel = 100; Hold = "none" }

    New-Pc
    Start-Worker
    Set-PcPanel 43; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "a slider change belongs to the panel alone" @{ Xdr = 50; XdrWrites = 0; Panel = 43 }
    Set-PcPanel 0; Invoke-Worker; Invoke-Worker
    Assert-State "a panel that reports 0% on going dark keeps its own level" @{ Xdr = 50; XdrWrites = 0; Panel = 43 }

    New-Pc -Panel 100
    Start-Worker
    Set-PcPanel 50; Invoke-Worker; Invoke-Worker -Settled; Set-PcPanel 85; Invoke-Worker; Invoke-Worker -Settled
    Assert-State "idle dimming and waking leaves the XDR alone" @{ Xdr = 50; XdrWrites = 0; Panel = 85 }
    Set-Lid Open
    Assert-State "and the panel still gets its own 100% back" @{ Panel = 100; Hold = "none" }
    New-Pc -Panel 100
    Start-Worker
    Set-PcPanel 43; Invoke-Worker; Invoke-Worker -Settled; Set-Lid Open
    Assert-State "a level chosen while the panel was dark stands when it is lit" @{ Panel = 43; Hold = "none" }
    New-Pc -Panel 100
    Start-Worker
    $pc.Panel.performance = 100
    Start-Worker
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "a leftover hold does not leave the panel stuck at 100%" @{ Xdr = 55; Panel = 85; Hold = "100>85" }

    New-Pc -Panel 100
    Start-Worker
    $pc.XdrLit = $false; Invoke-Worker; Invoke-Worker
    Assert-State "without the XDR the panel has its own level again" @{ Panel = 100; Hold = "none" }
    $pc.Xdr = 31; $pc.XdrLit = $true; Invoke-Worker; Invoke-Worker -Settled; Invoke-Worker
    Assert-State "reconnecting never writes the XDR" @{ Xdr = 31; XdrWrites = 0; Panel = 85 }
    $pc.TopologyKnown = $false; Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-State "an unreadable display list keeps the last owner of the keys" @{ Xdr = 36; Panel = 85 }

    New-Pc -Panel 100
    Start-Worker
    Start-Worker
    Assert-State "a restarted worker still knows the panel's own level" @{ Panel = 85; Hold = "100>85"; XdrWrites = 0 }
    Restore-InternalPanelBrightness | Out-Null
    Assert-State "stopping brightness control puts the panel back" @{ Panel = 100; Hold = "none" }
    New-Pc -Panel 100
    Start-Worker
    $pc.PanelLit = $true; Set-PcPanel 55; $pc.Reported.Clear()
    Start-Worker
    Assert-State "a level chosen while no worker ran is kept" @{ Panel = 55; Hold = "none" }

    # The panel reads this file every second, while the mirror writes and deletes it.
    $reader = New-Object IO.FileStream($holdFile, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $bytes = [Text.Encoding]::ASCII.GetBytes('{"performance":{"Own":100,"Resting":85}}')
        $reader.Write($bytes, 0, $bytes.Length); $reader.Flush()
        $seen = (Read-InternalPanelHold)["performance"].Own
    }
    finally { $reader.Dispose() }
    Assert-That "the mirror's note can be read while the mirror still has it open" ($seen -eq 100) "$seen"

    New-Pc -Panel 100 -Hdr
    Start-Worker
    Push-Key Down; Invoke-Worker; Invoke-Worker
    Assert-State "with HDR on, keys set the SDR content level" @{ Sdr = 45; Xdr = 50; Panel = 85 }

    $script:lockTaken = $null
    $pc.WhileReading = {
        $other = [powershell]::Create().AddScript({
            $lock = New-Object System.Threading.Mutex($false, "StudioDisplayHdrSdrWhiteWrite")
            if ($lock.WaitOne(0)) { $lock.ReleaseMutex(); $true } else { $false }
        })
        $script:lockTaken = $other.EndInvoke($other.BeginInvoke())[0]
        $other.Dispose()
    }
    Push-Key Down; Invoke-Worker; $pc.WhileReading = $null; Invoke-Worker
    Assert-That "the screenshot guard cannot change SDR white between reading and writing it" ($lockTaken -eq $false -and $pc.Sdr -eq 40) "taken: $lockTaken, SDR $($pc.Sdr)"
    $free = New-Object System.Threading.Mutex($false, "StudioDisplayHdrSdrWhiteWrite")
    $pc.XdrLit = $false; $pc.Hdr = $false
    $failed = try { Step-StudioDisplayBrightness -Change 5; $false } catch { $true }
    $other = [powershell]::Create().AddScript({ param($lock) if ($lock.WaitOne(1000)) { $lock.ReleaseMutex(); $true } else { $false } }).AddArgument($free)
    Assert-That "a step that fails gives the lock back" ($failed -and $other.EndInvoke($other.BeginInvoke())[0] -eq $true) "failed: $failed"
    $other.Dispose(); $free.Dispose()

    New-Pc -Panel 60
    $pc.PanelIgnoresWrites = $true
    Start-Worker
    for ($i = 0; $i -lt 3; $i++) { Push-Key Down; Invoke-Worker }
    for ($i = 0; $i -lt 2; $i++) { Push-Key Up; Invoke-Worker }
    Assert-State "if a write to the panel has no effect, up still brightens the XDR" @{ Xdr = 45; XdrWrites = 5 }

    New-Pc -Panel 60
    $pc.PanelWritable = $false
    Start-Worker
    Push-Key Down; Invoke-Worker; Push-Key Down; Invoke-Worker; Push-Key Up; Invoke-Worker
    Assert-State "without write access to the panel, the direction still counts" @{ Xdr = 45; XdrWrites = 3 }
    $results.Add([pscustomobject]@{ Name = "a repeating problem is logged for each new message only"; Detail = ($logged -join " | ")
            Passed = @($logged | Where-Object { $_ -match "Could not set the built-in panel" }).Count -le 3 })

    New-Pc
    $pc.HasPanel = $false
    Start-Worker
    Invoke-BrightnessKey -Increase $true -WindowsActsToo $true
    Invoke-Worker; Invoke-Worker -Settled
    Assert-State "a PC without a built-in panel still has an external keyboard" @{ Xdr = 55; XdrWrites = 1; Hold = "none" }

    New-Pc -Panel 100 -PanelLevels @(0, 14, 28, 42, 57, 71, 85, 100)
    Start-Worker
    Assert-State "a panel with eight levels rests on one of them" @{ Panel = 85; Hold = "100>85" }
    Set-PcPanel 71; Invoke-Worker; Invoke-Worker
    Assert-State "one level on such a panel is one press" @{ Xdr = 45; Panel = 85 }

    # The part of the key bridge that recognizes keys, fed with keys instead of real input.
    $bridgeSource = [IO.File]::ReadAllText((Join-Path $SourceRoot "BrightnessKeyBridge.ps1"))
    Add-Type -ReferencedAssemblies "System.Windows.Forms.dll" -TypeDefinition ([regex]::Match($bridgeSource, '(?s)\$typeDefinition = @"\r?\n(.*?)\r?\n"@').Groups[1].Value)
    $keyboardType = [BrightnessKeyBridge].GetNestedType("RAWKEYBOARD", "NonPublic")
    function Get-BridgeKeys {
        # A number is a consumer usage. "7E" is a key that goes down, "7E up" one that is released.
        param([object[]]$Keys, [switch]$FunctionKeys, [int]$MillisecondsApart = 100)

        $time = 0
        $script:recognized = @()
        $onKey = [Action[bool, bool]] { param($increase, $windowsActsToo) $script:recognized += "$(if ($increase) { '+' } else { '-' })$(if ($windowsActsToo) { 'w' })" }
        $bridge = New-Object BrightnessKeyBridge($onKey, [Action[string]] { }, $FunctionKeys.IsPresent)
        try {
            foreach ($key in $Keys) {
                $call = if ($key -is [int]) { "HandleConsumerUsage" } else { "HandleKeyboardUsage" }
                $value = if ($key -is [int]) { [uint16]$key } else {
                    $keyboard = [Activator]::CreateInstance($keyboardType)
                    $keyboardType.GetField("VKey").SetValue($keyboard, [Convert]::ToUInt16(($key -split " ")[0], 16))
                    $keyboardType.GetField("Flags").SetValue($keyboard, [uint16]$(if ($key -like "* up") { 1 } else { 0 }))
                    $keyboard
                }
                $time += $MillisecondsApart
                $values = @($value; if ($key -is [int]) { $time })
                if ($key -eq 0) { $call = "ReleaseConsumerBrightnessKeys"; $values = @() }
                [void][BrightnessKeyBridge].GetMethod($call, [Reflection.BindingFlags]"Instance, NonPublic").Invoke($bridge, $values)
            }
        }
        finally { $bridge.Dispose() }
        $script:recognized -join " "
    }
    Assert-That "a held brightness key of a keyboard counts once" ((Get-BridgeKeys 0x6F, 0x6F, 0, 0x6F, 0x70) -eq "+w +w -w") "$recognized"
    Assert-That "a press that a keyboard reports twice within milliseconds counts once" ((Get-BridgeKeys 0x6F, 0, 0x6F, 0, 0x6F, 0x70 -MillisecondsApart 8) -eq "+w -w") "$recognized"
    Assert-That "F14 and F15 count, and Windows does not act on them" ((Get-BridgeKeys "7D", "7D", "7D up", "7D", "7E") -eq "- - +") "$recognized"
    Assert-That "F1 and F2 count only if asked for" ((Get-BridgeKeys "70", "71") -eq "" -and (Get-BridgeKeys "70", "71" -FunctionKeys) -eq "- +") "$recognized"

    # A log that another program keeps to itself must not end a worker.
    $logSources = @{ "StudioDisplayState.ps1" = "Add-StudioDisplayLogLine"; "SystemBrightnessMirror.ps1" = "Write-Log"; "BrightnessKeyBridge.ps1" = "Write-BridgeLog" }
    $logFunctions = foreach ($file in $logSources.Keys) {
        [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot $file), [ref]$null, [ref]$null).Find({ param($n)
                $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $logSources[$file] }, $true).Extent.Text
    }
    $logTest = & {
        . ([scriptblock]::Create($logFunctions -join "`n"))
        $EnableLogging = $true
        $logPath = Join-Path $fixture "worker.log"
        $lock = [IO.File]::Open($logPath, "Create", "ReadWrite", "None")
        try {
            Write-Log "lost"
            Write-BridgeLog "lost"
        }
        catch { "ended by: $($_.Exception.Message)" }
        finally { $lock.Dispose() }
        Write-Log "mirror line"
        Write-BridgeLog "bridge line"
        [IO.File]::ReadAllLines($logPath) | ForEach-Object { ($_ -split " ", 3)[2] }
    }
    Assert-That "a locked log does not end a worker" (($logTest -join "|") -eq "mirror line|bridge line") ($logTest -join "|")

    # --- what other programs keep waiting ---
    $keeper = [hashtable]::Synchronized(@{ Name = "StudioDisplayTest-$([Guid]::NewGuid())"; Has = $false; Done = $false })
    $other = [PowerShell]::Create().AddScript({
        param($keeper)
        $lock = New-Object System.Threading.Mutex($true, $keeper.Name)
        $keeper.Has = $true
        while (-not $keeper.Done) { Start-Sleep -Milliseconds 50 }
        $lock.ReleaseMutex()
    }).AddArgument($keeper)
    $running = $other.BeginInvoke()
    while (-not $keeper.Has) { Start-Sleep -Milliseconds 20 }
    New-Pc -Hdr
    & {
        $body = ${function:Invoke-StudioDisplaySdrWhiteOperation}.ToString().Replace("StudioDisplayHdrSdrWhiteWrite", $keeper.Name)
        . ([scriptblock]::Create("function Invoke-StudioDisplaySdrWhiteOperation {$body}"))
        Step-StudioDisplayBrightness -Change 5 | Out-Null
    }
    $keeper.Done = $true
    [void]$other.EndInvoke($running)
    $other.Dispose()
    Assert-State "a program that keeps the lock on the SDR level does not switch the brightness keys off" @{ Sdr = 55 }
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "StudioDisplayHid.ps1"), [ref]$null, [ref]$null)
    $questions = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -in "Get-CimInstance", "Invoke-CimMethod" }, $true)
    $unlimited = @($questions | Where-Object { "OperationTimeoutSec" -notin $_.CommandElements.ParameterName })
    Assert-That "every WMI call to the built-in panel has a time limit" ($questions.Count -ge 3 -and $unlimited.Count -eq 0) "$($unlimited.Extent.Text)"

    # --- why a service did not start ---
    $logNames = foreach ($file in "SystemBrightnessMirror.ps1", "BrightnessKeyBridge.ps1", "HdrScreenshotGuard.ps1", "StudioDisplayManager.ps1") {
        [regex]::Match([IO.File]::ReadAllText((Join-Path $SourceRoot $file)), '(?m)^\$logPath = Join-Path \$\w+ "([^"]+)"').Groups[1].Value
    }
    Assert-That "the services write to the one log that the tray opens" (($logNames | Sort-Object -Unique) -eq "SystemBrightnessMirror.log" -and $logNames.Count -eq 4) ($logNames -join ", ")

    # Three made-up services in a process of their own each: one ends with an error, one has a damaged script, one runs.
    $serviceRoot = Join-Path $fixture "services [1] O'Neil"
    $serviceLog = "$serviceRoot\SystemBrightnessMirror.log"
    [IO.Directory]::CreateDirectory($serviceRoot) | Out-Null
    $services = @{
        TestThrows = '$ErrorActionPreference = "Stop"; throw "No raw input for PID $PID."'
        TestDamaged = 'function Get-Nothing { if ('
        TestRuns = 'param([string]$Mutex) $held = New-Object System.Threading.Mutex($true, $Mutex); Start-Sleep -Seconds 60'
    }
    & {
        . (Join-Path $SourceRoot "StudioDisplayProcess.ps1")
        function Read-ServiceLog { if ([IO.File]::Exists($serviceLog)) { [IO.File]::ReadAllLines($serviceLog) -replace '^[\d-]+ [\d:.]+ ' } }
        foreach ($name in $services.Keys) {
            [IO.File]::WriteAllText("$serviceRoot\$name.ps1", $services[$name])
            $mutex = "$name-$([Guid]::NewGuid().ToString('N'))"
            $StudioDisplayWorkers[$name] = @{ Mutex = $mutex; Sta = $false; Arguments = @("-Mutex", $mutex) }
        }
        try {
            $watch = [Diagnostics.Stopwatch]::StartNew()
            $answer = Start-StudioDisplayWorker -Name TestThrows, TestDamaged, TestRuns -Root $serviceRoot -TimeoutMilliseconds 0
            Assert-That "starting services without waiting for them does not claim that they run" ($answer -eq $false) "$answer"
            $ended = "TestThrows", "TestDamaged" | ForEach-Object { $StudioDisplayWorkerStarts[$_].Process }
            while ($watch.Elapsed.TotalSeconds -lt 30 -and ($ended.HasExited -contains $false -or -not (Test-StudioDisplayWorker -Name TestRuns))) { Start-Sleep -Milliseconds 50 }
            Save-StudioDisplayWorkerError
            $lines = @(Read-ServiceLog)
            Assert-That "the log says why a service did not start" ($lines -contains "TestThrows has ended with exit code 1. It said:" -and $lines -match '^TestThrows: No raw input for PID \d+\.$' -and
                $lines -contains "TestDamaged has ended with exit code 1. It said:" -and $lines -match "^TestDamaged: .+ParserError") ($lines -join " | ")
            Assert-That "and nothing about one that runs" ((Test-StudioDisplayWorker -Name TestRuns) -and -not ($lines -match "TestRuns")) ($lines -join " | ")

            $before = $lines.Count
            $answers = "TestThrows", "TestDamaged" | ForEach-Object { Start-StudioDisplayWorker -Name $_ -Root $serviceRoot }
            $new = @(Read-ServiceLog | Select-Object -Skip $before)
            Assert-That "a start that waits logs a new reason at once, and the same one only once" ("$answers" -eq "False False" -and $new -match "^TestThrows: No raw input" -and -not ($new -match "TestDamaged")) ($new -join " | ")

            $before += $new.Count
            $stopped = Stop-StudioDisplayWorker -Name TestRuns -Root $serviceRoot
            Save-StudioDisplayWorkerError
            # A virus scanner can hold a file for a moment after it was deleted.
            for ($try = 0; $try -lt 50 -and ($left = @(Get-ChildItem -LiteralPath $serviceRoot -Filter *.tmp)); $try++) { Start-Sleep -Milliseconds 100 }
            Assert-That "a service that was stopped has nothing to explain and leaves no file" ($stopped -and @(Read-ServiceLog).Count -eq $before -and $left.Count -eq 0) "stopped: $stopped, files: $left, log: $(@(Read-ServiceLog | Select-Object -Skip $before) -join ' | ')"
        }
        finally { Get-StudioDisplayScriptProcess -Path @($services.Keys | ForEach-Object { "$serviceRoot\$_.ps1" }) | ForEach-Object { Stop-StudioDisplayProcess -Process $_ | Out-Null } }
    }

    # --- the repair task in both forms that Windows gives ---
    $judged = & {
        . (Join-Path $SourceRoot "StudioDisplayProcess.ps1")
        $launcher = "C:\Users\John Smith\Invoke-StudioDisplayAutoRepair.ps1"
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
        function New-ComTask {
            # Task Scheduler makes the definition in memory. Nothing is registered.
            param([int]$State = 3, [int]$RunLevel = 1, [string]$File = $launcher, [string]$Limit = "PT15M", [int]$Priority = 4)
            $definition = $scheduler.NewTask(0)
            $definition.Principal.RunLevel = $RunLevel
            $definition.Settings.ExecutionTimeLimit = $Limit
            $definition.Settings.Priority = $Priority
            $action = $definition.Actions.Create(0)
            $action.Path = "powershell.exe"
            $action.Arguments = "-NoProfile -File `"$File`""
            [pscustomobject]@{ State = $State; Definition = $definition }
        }
        $com = (New-ComTask), (New-ComTask -State 4 -Limit "PT0S"), (New-ComTask -State 1), (New-ComTask -RunLevel 0), (New-ComTask -File "C:\Other.ps1"), (New-ComTask -Limit "PT5M"), (New-ComTask -Priority 7)
        $cim = foreach ($part in @("Ready", "Highest"), @("Disabled", "Highest"), @("Ready", "Limited")) {
            [pscustomobject]@{
                State = $part[0]; Principal = [pscustomobject]@{ RunLevel = $part[1] }; Settings = [pscustomobject]@{ ExecutionTimeLimit = "PT15M"; Priority = 4 }
                Actions = @([pscustomobject]@{ Arguments = "-File `"$launcher`"" })
            }
        }
        foreach ($task in @($com) + @($cim) + $null) { [int](Test-StudioDisplayRepairTask -Task $task -ScriptPath $launcher) }
    }
    Assert-That "the repair task is judged alike in the form of the COM object and in that of Get-ScheduledTask" ("$judged" -eq "1 1 0 0 0 0 0 1 0 0 0") "$judged"

    # --- a start with administrator rights, with a stand-in for Windows and its question ---
    Add-Type -TypeDefinition @"
public static class SimulatedStart
{
    public static int Code;
    public static System.Diagnostics.ProcessStartInfo Asked;
    public static object Start(System.Diagnostics.ProcessStartInfo info)
    {
        Asked = info;
        if (Code != 0) throw new System.ComponentModel.Win32Exception(Code);
        return "process";
    }
}
"@
    $elevation = & {
        . (Join-Path $SourceRoot "StudioDisplayProcess.ps1")
        $body = ${function:Start-StudioDisplayElevatedProcess}.ToString().Replace("[System.Diagnostics.Process]::Start(", "[SimulatedStart]::Start(")
        if ($body -notmatch 'SimulatedStart' -or $body -match 'Diagnostics\.Process\]|Start-Process') { throw "This test would ask the user of this PC for administrator rights." }
        . ([scriptblock]::Create("function Start-StudioDisplayElevatedProcess {$body}"))
        foreach ($case in @(0, $false), @(0, $true), @(1223, $false), @(2, $false)) {
            function Test-IsAdministrator { $case[1] }
            [SimulatedStart]::Code = $case[0]
            $result = Start-StudioDisplayElevatedProcess -Path "C:\Some Folder\Repair.ps1" -Arguments "-Apply", "-LogPath", '"C:\Some Folder\a.log"' -Sta
            "$($result.Process),$($result.Refused),$([bool]$result.Error),$([SimulatedStart]::Asked.Verb)"
        }
    }
    $asked = [SimulatedStart]::Asked
    Assert-That "a start with administrator rights tells the user's no from an error of Windows" (($elevation -join " | ") -eq "process,False,False,runas | process,False,False, | ,True,True,runas | ,False,True,runas") ($elevation -join " | ")
    Assert-That "the script and its arguments arrive as they are, without a window" ($asked.Arguments -eq '-Sta -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Some Folder\Repair.ps1" -Apply -LogPath "C:\Some Folder\a.log"' -and
        $asked.WindowStyle -eq "Hidden" -and $asked.UseShellExecute -and $asked.WorkingDirectory -eq "C:\Some Folder") $asked.Arguments

    # --- ending the services for the user ---
    # The project's own functions with stand-ins for the services, the displays and the shared folder.
    $stopRoot = Join-Path $fixture "stop"
    [IO.Directory]::CreateDirectory($stopRoot) | Out-Null
    $noteFile = Join-Path $fixture "ScreenshotSdrWhite.txt"
    $xdr = '\\?\DISPLAY#APPAE3A#4&1a2b3c4d&0&UID69#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
    $other = '\\?\DISPLAY#DEL4321#5&1&0&UID1#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
    . {
        . (Join-Path $SourceRoot "StudioDisplayProcess.ps1")
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "StudioDisplayHid.ps1"), [ref]$null, [ref]$null)
        . ([scriptblock]::Create((@(foreach ($name in "Get-StudioDisplayScreenshotHold", "Restore-StudioDisplayScreenshotLevel") {
            $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true).Extent.Text
        }) -join "`n")))
    }
    function Get-StudioDisplayScreenshotHoldPath { $noteFile }
    function Test-StudioDisplayWorker { param([string[]]$Name) -not @($Name | Where-Object { $_ -notin $pc.Services }) }
    function Stop-StudioDisplayWorker {
        param([string[]]$Name, [string]$Root)
        $pc.Services = @($pc.Services | Where-Object { $_ -notin $Name -or $_ -in $pc.Stubborn })
        -not @($Name | Where-Object { $_ -in $pc.Services })
    }
    function Get-StudioDisplayConnectionSnapshot {
        [pscustomobject]@{ Known = $pc.TopologyKnown; StudioActive = $pc.XdrLit; InternalActive = $pc.PanelLit; StudioMonitorDevicePath = $xdr }
    }
    function New-StopPc {
        # Note: what the guard has written down, as "own lowered" in percent for the XDR. The other display has a line as well.
        param([int]$Panel = 100, [int]$Sdr = 80, [string]$Note, [switch]$NoHdr, [string[]]$Stubborn = @())
        New-Pc -Panel $Panel -Xdr $Sdr -Hdr:(-not $NoHdr)
        $pc.Services = "SystemBrightnessMirror", "BrightnessKeyBridge", "HdrScreenshotGuard"
        $pc.Stubborn = $Stubborn
        foreach ($file in $noteFile, "$stopRoot\SystemBrightnessMirror.log") { [IO.File]::Delete($file) }
        if ($Note) {
            $own, $lowered = $Note -split " " | ForEach-Object { 1000 + 50 * [int]$_ }
            [IO.File]::WriteAllLines($noteFile, [string[]]("4000 3000 $other", "$own $lowered $xdr"))
        }
    }
    function Get-StopLog { if ([IO.File]::Exists("$stopRoot\SystemBrightnessMirror.log")) { [IO.File]::ReadAllLines("$stopRoot\SystemBrightnessMirror.log") -replace '^[\d-]+ [\d:.]+ ' } }
    function Get-Note { if ([IO.File]::Exists($noteFile)) { @([IO.File]::ReadAllLines($noteFile) | ForEach-Object { if ($_ -like "*APPAE3A*") { "XDR" } else { "other" } }) -join "+" } else { "none" } }

    New-StopPc
    Start-Worker
    $gone = Stop-StudioDisplayBrightnessControl -Root $stopRoot
    Assert-State "ending the brightness services gives the built-in panel its own level back" @{ Panel = 100; Hold = "none"; XdrWrites = 0 }
    Assert-That "it tells that both are gone, leaves the guard alone and has nothing to report" ($gone -eq $true -and "$($pc.Services)" -eq "HdrScreenshotGuard" -and -not (Get-StopLog)) "gone: $gone, left: $($pc.Services), log: $(Get-StopLog)"
    New-StopPc -Stubborn SystemBrightnessMirror
    Start-Worker
    $gone = Stop-StudioDisplayBrightnessControl -Root $stopRoot
    Assert-State "a mirror that cannot be ended would take the panel's own level for a key, so the panel stays" @{ Panel = 85; Hold = "100>85" }
    Assert-That "the tray hears of it, and so does the log" ($gone -eq $false -and (Get-StopLog) -like "A brightness service could not be stopped.*") "gone: $gone, log: $(Get-StopLog)"
    New-StopPc
    Start-Worker
    $pc.PanelWritable = $false
    $gone = Stop-StudioDisplayBrightnessControl -Root $stopRoot
    Assert-That "an error with the panel does not bring the services back, but is in the log" ($gone -eq $true -and (Get-StopLog) -like "Could not put the built-in panel back*Access denied") "gone: $gone, log: $(Get-StopLog)"

    # The guard: what it has lowered, what the XDR shows when it ends, and what must be there afterwards.
    $ends = foreach ($case in @(
            @{ Name = "no capture"; Do = { New-StopPc }; Expect = "True 80 none 0" }
            @{ Name = "a capture that ends in time"; Do = { New-StopPc -Sdr 40 -Note "80 40"; $pc.CaptureEnds = 3 }; Expect = "True 80 none 0" }
            @{ Name = "a capture that is cut off"; Do = { New-StopPc -Sdr 40 -Note "80 40" }; Expect = "True 80 other 1" }
            @{ Name = "a level that was chosen meanwhile"; Do = { New-StopPc -Sdr 45 -Note "80 40" }; Expect = "True 45 other 0" }
            @{ Name = "HDR that went off meanwhile"; Do = { New-StopPc -Sdr 40 -Note "80 40" -NoHdr }; Expect = "True 40 other+XDR 0" }
            @{ Name = "a guard that cannot be ended"; Do = { New-StopPc -Sdr 40 -Note "80 40" -Stubborn HdrScreenshotGuard }; Expect = "False 40 other+XDR 0" }
        )) {
        & $case.Do
        function Start-Sleep {
            param([int]$Milliseconds)
            if ($pc.CaptureEnds -and --$pc.CaptureEnds -eq 0) { $pc.Sdr = 80; [IO.File]::Delete($noteFile) }
        }
        $wait = if ($pc.CaptureEnds) { 20 } else { 0 }
        $gone = Stop-StudioDisplayScreenshotGuard -Root $stopRoot -WaitSeconds $wait
        Remove-Item function:Start-Sleep
        $actual = "$gone $($pc.Sdr) $(Get-Note) $($pc.XdrWrites)"
        if ($actual -ne $case.Expect) { "$($case.Name): $actual instead of $($case.Expect)" }
    }
    Assert-That "ending the screenshot guard never leaves the XDR lowered, and never undoes a level that was chosen" (-not $ends) ($ends -join "; ")
    New-StopPc -Sdr 40 -Note "80 40"
    Stop-StudioDisplayScreenshotGuard -Root $stopRoot -WaitSeconds 0 | Out-Null
    Assert-That "the log says that the capture was cut off" ((Get-StopLog) -like "*SDR content is back at 80%.") "$(Get-StopLog)"

    # --- what the tray hears of a brightness key ---
    New-Pc -Xdr 95
    Start-Worker
    Push-Key Up; Invoke-Worker; Invoke-Worker
    $new = $pc.Notices -join ", "
    Push-Key Up; Invoke-Worker; Invoke-Worker
    Assert-That "the tray hears the new level of the XDR, and of a press at 100% too" ($new -eq "100 hardware" -and ($pc.Notices -join ", ") -eq "100 hardware, 100 hardware") ($pc.Notices -join ", ")
    New-Pc -Hdr
    Invoke-BrightnessKey -Increase $false -WindowsActsToo $true
    $pc.WhileReading = { throw "Windows does not answer." }
    try { Invoke-BrightnessKey -Increase $false -WindowsActsToo $true } catch { }
    $pc.WhileReading = $null; $pc.Hdr = $pc.XdrLit = $false
    try { Invoke-BrightnessKey -Increase $true -WindowsActsToo $false } catch { }
    Assert-That "it hears which brightness was set, and -1 if none could be" (($pc.Notices -join ", ") -eq "45 HDR SDR content, -1, -1 hardware") ($pc.Notices -join ", ")
    New-Pc -PanelLit
    Start-Worker
    Push-Key Down; Invoke-Worker; Invoke-BrightnessKey -Increase $true -WindowsActsToo $true
    $quiet = $pc.Notices.Count
    Invoke-BrightnessKey -Increase $true -WindowsActsToo $false
    Assert-That "it hears nothing of a key that belongs to the lit panel, except F14 and F15" ($quiet -eq 0 -and ($pc.Notices -join ", ") -eq "55 hardware") "$quiet, $($pc.Notices -join ', ')"

    # The real function, with a title of its own, so that it cannot find a real tray.
    $title = "StudioDisplayTest-$([Guid]::NewGuid().ToString('N'))"
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "StudioDisplayHid.ps1"), [ref]$null, [ref]$null)
    $send = foreach ($name in "Send-StudioDisplayKeyNotice", "Initialize-StudioDisplayHdrSdrNative") {
        $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true).Extent.Text.Replace('"StudioDisplayKeyNotice"', "`"$title`"")
    }
    if ($send[0] -notmatch $title) { throw "The notice would reach the real tray." }
    Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class KeyNoticeWindow : NativeWindow
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern uint RegisterWindowMessage(string name);
    private readonly uint notice;
    public readonly List<string> Got = new List<string>();

    public KeyNoticeWindow(string name) { notice = RegisterWindowMessage(name); CreateHandle(new CreateParams { Caption = name }); }

    protected override void WndProc(ref Message message)
    {
        if ((uint)message.Msg == notice) Got.Add((int)(long)message.WParam + "/" + (int)(long)message.LParam);
        else base.WndProc(ref message);
    }
}
"@
    $arrived = & {
        . ([scriptblock]::Create($send -join "`n"))
        Send-StudioDisplayKeyNotice -To 10 -Control "hardware" # No window is there yet.
        $window = New-Object KeyNoticeWindow $title
        try {
            Send-StudioDisplayKeyNotice -To 65 -Control "HDR SDR content"
            Send-StudioDisplayKeyNotice -To 0 -Control "hardware"
            Send-StudioDisplayKeyNotice -To -1
            [System.Windows.Forms.Application]::DoEvents()
            $window.Got -join " "
        }
        finally { $window.DestroyHandle() }
    }
    Assert-That "the notice arrives in the window with its title, and is lost without one" ($arrived -eq "65/1 0/2 -1/2") $arrived

    # --- the state of the XDR for a caller that cannot wait for USB ---
    New-Pc -Hdr
    $states = & {
        function Get-StudioDisplayConnectionSnapshot { [pscustomobject]@{ Known = $true; StudioActive = $true; ExternalOnly = $true; UsbPresent = $true; Signature = "XDR" } }
        function Get-StudioDisplayModeState { [pscustomobject]@{ Known = $true; HasCurrent5K = $true; Has5K60Enumerated = $true; Summary = "5K60" } }
        function Get-StudioDisplayColorState { [pscustomobject]@{ Known = $true; HdrActive = $pc.Hdr; HdrSupported = $true; HdrUnsupported = $false; Summary = "HDR" } }
        function Get-StudioDisplayBrightnessPercent { $script:usbReads++; if ($pc.XdrLit) { $pc.Xdr } else { throw "No XDR" } }
        $script:usbReads = 0
        Get-StudioDisplayRuntimeState -SkipBrightness
        $script:usbReadsSkipped = $usbReads
        Get-StudioDisplayRuntimeState
        $pc.XdrLit = $false
        Get-StudioDisplayRuntimeState
    }
    $unread = $states[0]
    Assert-That "the state can be read without the brightness, which is then unknown and not bad" ($usbReadsSkipped -eq 0 -and $null -eq $unread.BrightnessOk -and
        $unread.PSObject.Properties["BrightnessOk"] -and -not $unread.Ready -and $unread.Current5K -and $unread.HdrActive) "USB reads: $usbReadsSkipped, brightness: [$($unread.BrightnessOk)], $($unread.Detail)"
    Assert-That "otherwise it says whether the brightness could be read" ($usbReads -eq 2 -and $states[1].BrightnessOk -eq $true -and $states[1].Ready -and $states[2].BrightnessOk -eq $false -and
        -not $states[2].Ready) "USB reads: $usbReads, brightness: [$($states[1].BrightnessOk)] [$($states[2].BrightnessOk)]"

    # --- HDR of the XDR alone ---
    # The whole script runs on a made-up Windows with the built-in panel (3) and the XDR (7). What it sends to Windows is
    # written down, and the program that it starts to read the colour state is a function here.
    $hdrRoot = Join-Path $fixture "hdr"
    [IO.Directory]::CreateDirectory($hdrRoot) | Out-Null
    $answers = [ordered]@{
        "GetDisplayConfigBufferSizes" = "numPathArrayElements = (UInt32)Lit.Length; numModeInfoArrayElements = 1; return 0;"
        "QueryDisplayConfig" = "for (int i = 0; i < Lit.Length; i++) { pathArray[i].targetInfo.adapterId.LowPart = 0xAB; pathArray[i].targetInfo.id = Lit[i]; pathArray[i].targetInfo.targetAvailable = true; } return 0;"
        "DISPLAYCONFIG_SET_ADVANCED_COLOR_STATE" = "Sent.Add(`"colour `" + requestPacket.header.id + `" `" + requestPacket.enableAdvancedColor); return 0;"
        "DISPLAYCONFIG_SET_HDR_STATE" = "Sent.Add(`"hdr `" + requestPacket.header.id + `" `" + requestPacket.enableHdr); return 0;"
        "DISPLAYCONFIG_SET_WCG_STATE" = "Sent.Add(`"wcg `" + requestPacket.header.id + `" `" + requestPacket.enableWcg); return 0;"
    }
    $source = [regex]::Replace([IO.File]::ReadAllText((Join-Path $SourceRoot "Set-StudioDisplayHdrState.ps1")), '\[DllImport\([^\]]*\)\]\s*public static extern (?<signature>[^;]+);', {
        param($import)
        $signature = $import.Groups["signature"].Value
        $name = $answers.Keys | Where-Object { $signature -match "\b$_\b" }
        if (@($name).Count -ne 1) { throw "The HDR script imports a Windows function that this test does not simulate: $signature" }
        "public static $signature { $($answers[$name]) }"
    })
    $source = $source.Replace("public static class StudioDisplayHdrStateNative {", "public static class SimulatedHdrState {`n    public static UInt32[] Lit; public static System.Collections.Generic.List<string> Sent;").Replace("StudioDisplayHdrStateNative", "SimulatedHdrState")
    if ($source -match 'static extern' -or $source -notmatch 'public static UInt32\[\] Lit') { throw "The HDR script would reach the real PC." }
    [IO.File]::WriteAllText("$hdrRoot\Set-StudioDisplayHdrState.ps1", $source)
    [IO.File]::WriteAllText("$hdrRoot\Get-StudioDisplayAdvancedColorState.ps1", "")
    [IO.File]::WriteAllText("$hdrRoot\StudioDisplayHid.ps1", 'function Get-StudioDisplayConnectionSnapshot { $hdrPc.Asked++; & $hdrPc.Connection }')
    Add-Type -TypeDefinition ([regex]::Match($source, '(?s)Add-Type -TypeDefinition @"\r?\n(.*?)\r?\n"@').Groups[1].Value)
    function Invoke-HdrScript {
        # Supported: the displays with HDR. Returns the exit code and what was sent.
        param([string[]]$Switches, [UInt32[]]$Lit = @(3, 7), [int[]]$Supported = 7, [scriptblock]$Connection)

        [SimulatedHdrState]::Lit = $Lit
        [SimulatedHdrState]::Sent = New-Object System.Collections.Generic.List[string]
        $hdrPc = @{ Asked = 0; Probes = @(); Connection = $Connection }
        if (-not $Connection) {
            $hdrPc.Connection = { [pscustomobject]@{ Known = $true; StudioActive = 7 -in $Lit; ExternalOnly = "$Lit" -eq "7"; StudioTargetKey = "00000000:000000AB:7" } }
        }
        function Start-Sleep { }
        function powershell.exe {
            $hdrPc.Probes += "$args"
            [SimulatedHdrState]::Lit | ForEach-Object {
                [pscustomobject]@{
                    PathIndex = 0; TargetAdapter = "00000000:000000ab"; TargetId = $_; HighDynamicRangeSupported = $_ -in $Supported
                    ActiveColorMode = "DISPLAYCONFIG_ADVANCED_COLOR_MODE_$(if ([SimulatedHdrState]::Sent.Contains("hdr $_ 1")) { 'HDR' } else { 'SDR' })"
                }
            } | Format-List | Out-String -Stream -Width 120
        }
        $options = @{}
        foreach ($switch in $Switches) { $options[$switch] = $true }
        $null = & "$hdrRoot\Set-StudioDisplayHdrState.ps1" @options 3>$null 6>$null
        $script:hdrProbes = $hdrPc.Probes
        "$LASTEXITCODE $([SimulatedHdrState]::Sent -join ', ')".Trim()
    }
    $alone = Invoke-HdrScript Enable, StudioDisplayOnly, SkipDxDiagFallback
    Assert-That "HDR goes on for the XDR alone, and a panel without HDR does not count" ($alone -eq "0 hdr 7 1") $alone
    Assert-That "nor is dxdiag asked before and after it" ($hdrProbes.Count -eq 2 -and -not ($hdrProbes -notlike "* -SkipDxDiagFallback")) ($hdrProbes -join " | ")
    $off = Invoke-HdrScript Disable, StudioDisplayOnly
    Assert-That "it goes off for the XDR alone" ($off -eq "0 hdr 7 0, colour 7 0, wcg 7 0") $off
    $closed = Invoke-HdrScript Enable, StudioDisplayOnly -Supported 3
    Assert-That "HDR of the built-in panel is not taken for HDR of the XDR" ($closed -eq "4") $closed
    $gone = @(
        Invoke-HdrScript Enable, StudioDisplayOnly -Lit 3
        Invoke-HdrScript Enable, StudioDisplayOnly -Connection { [pscustomobject]@{ Known = $true; StudioActive = $true; ExternalOnly = $false; StudioTargetKey = $null } }
        Invoke-HdrScript Enable, StudioDisplayOnly -Connection { [pscustomobject]@{ Known = $true; StudioActive = $hdrPc.Asked -eq 1; ExternalOnly = $false; StudioTargetKey = "00000000:000000AB:7" } }
    )
    Assert-That "nothing is switched while the XDR is dark, is one of two or goes dark meanwhile" ("$gone" -eq "5 5 5") "$gone"
    $others = @(
        Invoke-HdrScript Enable
        Invoke-HdrScript Enable, RequireStudioDisplayOnly
        Invoke-HdrScript Enable, RequireStudioDisplayOnly -Lit 7
    )
    Assert-That "the other two ways to call the script work as before" (($others -join " | ") -eq "4 hdr 3 1, hdr 7 1 | 5 | 0 hdr 7 1") ($others -join " | ")

    # The present mode in numbers. The project's own functions ask a stand-in for the mode table of Windows.
    Add-Type -TypeDefinition @"
public static class SimulatedModes
{
    public static int Width, Height, RefreshRate;
    public static int[] FiveKRefreshRates = { 60, 120 };
    public class Answer { public int Width, Height, RefreshRate; public int[] FiveKRefreshRates; }
    public static Answer GetDisplayModes(string deviceName)
    {
        return Width == 0 ? null : new Answer { Width = Width, Height = Height, RefreshRate = RefreshRate, FiveKRefreshRates = FiveKRefreshRates };
    }
}
"@
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "StudioDisplayHid.ps1"), [ref]$null, [ref]$null)
    $readMode = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "Get-StudioDisplayModeState" }, $true).Extent.Text.Replace("[StudioDisplayHdrSdrNative]", "[SimulatedModes]")
    if ($readMode -notmatch 'SimulatedModes') { throw "The test would read the mode of this PC." }
    $modes = & {
        . ([scriptblock]::Create($readMode))
        function Get-StudioDisplayConnectionSnapshot { [pscustomobject]@{ Known = $true; StudioActive = $true; ExternalOnly = $true; UsbPresent = $true; Signature = "XDR"; StudioSourceName = "test" } }
        function Get-StudioDisplayColorState { [pscustomobject]@{ Known = $true; HdrActive = $true; HdrSupported = $true; HdrUnsupported = $false; Summary = "HDR" } }
        foreach ($mode in @(5120, 2880, 59), @(5120, 2880, 120), @(3840, 2160, 60), @(0, 0, 0)) {
            [SimulatedModes]::Width, [SimulatedModes]::Height, [SimulatedModes]::RefreshRate = $mode
            $state = Get-StudioDisplayRuntimeState -SkipBrightness
            $state.BrightnessOk = $true # The tray puts in here what it has read in the background.
            "$($state.Width)x$($state.Height)@$($state.RefreshRate) $($state.ModeKnown) $($state.Current5K) $($state.BrightnessOk)"
        }
    }
    Assert-That "the state has the present mode in numbers, as Windows gives them, and 0 if there is none" (($modes -join ", ") -eq
        "5120x2880@59 True True True, 5120x2880@120 True True True, 3840x2160@60 True False True, 0x0@0 False False True") ($modes -join ", ")

    # --- an older Studio Display next to the XDR, with stand-ins for every Windows function of the class ---
    $source = [IO.File]::ReadAllText((Join-Path $SourceRoot "StudioDisplayHid.ps1")) -replace "\r\n", "`n"
    $class = [regex]::Match($source, '(?s)\$hidTypeDefinition = @"\n(.+?)\n"@').Groups[1].Value
    $answers = @{
        "HidD_GetHidGuid" = "hidGuid = Guid.Empty;"
        "SetupDiGetClassDevs" = "return new IntPtr(1);"
        "SetupDiEnumDeviceInfo" = "deviceInfoData.DevInst = memberIndex; SetLastError(259); return memberIndex < Devices.Length;"
        "SetupDiGetDeviceRegistryProperty" = "propertyRegDataType = requiredSize = 0; System.Text.Encoding.Unicode.GetBytes(Devices[deviceInfoData.DevInst]).CopyTo(propertyBuffer, 0); return true;"
        "SetupDiEnumDeviceInterfacesForDevice" = "Opened += Devices[deviceInfoData.DevInst]; SetLastError(5); return false;"
        "SetupDiDestroyDeviceInfoList" = "return true;"
    }
    $class = [regex]::Replace($class, '\[DllImport\([^\]]*\)\]\s*private static extern (?<signature>[^;]+?(?<name>\w+)\([^;]*\));', {
        param($import)
        $answer = $answers[$import.Groups["name"].Value]
        if (-not $answer) { $answer = 'throw new InvalidOperationException("not simulated");' }
        "private static $($import.Groups["signature"].Value) { $answer }"
    })
    $class = $class.Replace("public static class StudioDisplayHid`n{", "public static class SimulatedHid`n{`n    public static string[] Devices;`n    public static string Opened;`n" +
        "    [DllImport(`"kernel32.dll`", SetLastError = true)]`n    private static extern void SetLastError(uint code);")
    if ([regex]::Matches($class, 'static extern').Count -ne 1 -or $class -notmatch 'class SimulatedHid') { throw "The brightness class would reach the real PC." }
    Add-Type -TypeDefinition $class
    $opened = foreach ($devices in "1114&MI_07 1116&MI_07", "1116&MI_07 1114&MI_07", "1114&MI_07 1116&MI_02", "1114&MI_02 1114&MI_07", "0342&MI_07") {
        [SimulatedHid]::Devices = [string[]]@(-split $devices | ForEach-Object { "HID\VID_05AC&PID_$_" })
        [SimulatedHid]::Opened = ""
        try { [SimulatedHid]::EnsureInitialized() } catch { [SimulatedHid]::Opened -replace 'HID\\VID_05AC&PID_', '+' }
    }
    Assert-That "an older Studio Display gets the brightness only where there is no XDR" (($opened -join "|") -eq "+1116&MI_07|+1116&MI_07||+1114&MI_07|") ($opened -join "|")

    # --- the USB interface of the XDR, with a stand-in for the class that opens it ---
    Add-Type -TypeDefinition @"
public static class StudioDisplayHid
{
    public static int Failures, Calls;
    public static bool Open;
    public static void Reset() { Open = false; }
    public static int Read() { Calls++; Open = true; if (Failures-- > 0) throw new System.IO.IOException("gone"); return 50; }
}
"@
    $uses = foreach ($failures in 0, 1, 2) {
        [StudioDisplayHid]::Failures = $failures
        [StudioDisplayHid]::Calls = 0
        $answer = try { Invoke-StudioDisplayHidOperation -Operation { [StudioDisplayHid]::Read() } } catch { "error" }
        "$answer $([StudioDisplayHid]::Calls) $([StudioDisplayHid]::Open)"
    }
    Assert-That "the XDR is asked again after an error, and its USB interface never stays open" (($uses -join "|") -eq "50 1 False|50 2 False|error 2 False") ($uses -join "|")
}
finally {
    Invoke-FileAction { if ([IO.Directory]::Exists($fixture)) { [IO.Directory]::Delete($fixture, $true) } }
}

foreach ($result in $results) {
    if ($result.Passed) { Write-Host "[PASS] $($result.Name)" }
    else { Write-Host "[FAIL] $($result.Name) - $($result.Detail)" }
}
$failed = @($results | Where-Object { -not $_.Passed }).Count
Write-Host "$($results.Count - $failed) passed, $failed failed."
if ($failed -gt 0) { exit 1 }
exit 0
