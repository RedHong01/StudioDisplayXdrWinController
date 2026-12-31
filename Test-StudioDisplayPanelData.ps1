[CmdletBinding()]
param([string]$SourceRoot)

# Checks the brightness that the panel shows and sets. The project's own code runs in its real lanes. The two displays,
# Windows, the services and the clock are simulated, so nothing on this PC changes. Exits with 1 when a check fails.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

$script:failed = 0
$script:passed = 0
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail = "")

    if ($Condition) { $script:passed++; Write-Host "[PASS] $Name" }
    else { $script:failed++; Write-Host "[FAIL] $Name $Detail" }
}

function Get-FunctionText {
    param([string]$File, [string[]]$Name)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot $File), [ref]$null, [ref]$null)
    foreach ($one in $Name) {
        $node = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $one }, $true)
        if (-not $node) { throw "Missing function $one in $File" }
        $node.Extent.Text
    }
}

# --- the simulated PC, which the test and both lanes share
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Threading;

public static class SimulatedPc
{
    public static volatile bool Known, XdrLit, PanelLit, HasPanel, Lid, Hdr, HdrEndsOnWrite;
    public static volatile string Xdr, Plan, ReadFault, WriteFault, PanelFault, ListenFault, Folder;
    public static volatile int Sdr, Back, Slow, UsbReads, PanelReads, Listeners;
    public static volatile string[] Services;
    public static Dictionary<string, int> Panel;
    public static int[] Levels;
    public static ManualResetEvent UsbAnswers = new ManualResetEvent(true), PanelAnswers = new ManualResetEvent(true);
    public static readonly System.Timers.Timer Reports = new System.Timers.Timer(); // something to subscribe to; it never runs
    private static readonly List<string> log = new List<string>();
    private static int usbUsers;

    public static void Reset()
    {
        Known = XdrLit = PanelLit = HasPanel = Lid = true;
        Hdr = HdrEndsOnWrite = false;
        Xdr = "a"; Plan = "balanced"; ReadFault = WriteFault = PanelFault = ListenFault = "";
        Sdr = 60; Back = 45; Slow = 0; UsbReads = PanelReads = Listeners = 0;
        Services = new[] { "SystemBrightnessMirror", "BrightnessKeyBridge", "HdrScreenshotGuard" };
        Panel = new Dictionary<string, int> { { "balanced", 72 }, { "performance", 30 } };
        Levels = new int[101];
        for (int i = 0; i <= 100; i++) Levels[i] = i;
        UsbAnswers.Set();
        PanelAnswers.Set();
        lock (log) log.Clear();
    }

    public static void Add(string text) { lock (log) log.Add(text); }

    // What was written, and anything that must never happen, in the order in which it happened.
    public static string TakeLog() { lock (log) { string text = string.Join(", ", log.ToArray()); log.Clear(); return text; } }

    private static int UseUsb(string fault, int answer)
    {
        if (Interlocked.Increment(ref usbUsers) > 1) Add("USB used twice at once");
        try
        {
            UsbAnswers.WaitOne();
            Thread.Sleep(Slow);
            if (fault != "") throw new InvalidOperationException(fault);
            return answer;
        }
        finally { Interlocked.Decrement(ref usbUsers); }
    }

    public static int ReadUsb() { UsbReads++; return UseUsb(ReadFault, Back); }

    public static void WriteUsb(int percent)
    {
        UseUsb(WriteFault, 0);
        Back = percent;
        Add("back " + percent);
    }

    public static void WriteSdr(int percent)
    {
        if (HdrEndsOnWrite) { Hdr = false; HdrEndsOnWrite = false; }
        if (!Hdr) throw new InvalidOperationException("No Studio Display XDR currently has HDR active.");
        if (WriteFault != "") throw new InvalidOperationException(WriteFault);
        Sdr = percent;
        Add("sdr " + percent);
    }

    public static int ReadPanel()
    {
        PanelReads++;
        PanelAnswers.WaitOne();
        if (PanelFault != "") throw new InvalidOperationException(PanelFault);
        return Panel[Plan];
    }

    public static void WritePanel(int percent)
    {
        PanelAnswers.WaitOne();
        if (PanelFault != "") throw new InvalidOperationException(PanelFault);
        Panel[Plan] = percent;
        Add((PanelLit ? "panel " : "dark panel ") + percent);
    }
}
'@

$fixture = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayPanelDataTest-" + [Guid]::NewGuid().ToString("N"))
[IO.Directory]::CreateDirectory($fixture) | Out-Null
$xdrPath = '\\?\DISPLAY#APPAE3A#4&1a2b3c4d&0&UID69#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
$otherPath = '\\?\DISPLAY#DEL4321#5&1&0&UID1#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'

# The lanes load this in place of StudioDisplayHid.ps1. Above Windows, the functions are the project's own.
$own = Get-FunctionText "StudioDisplayHid.ps1" "Invoke-StudioDisplaySdrWhiteOperation", "Set-StudioDisplayChosenBrightness", "Get-StudioDisplayScreenshotHold",
    "Read-StudioDisplaySharedText", "Read-InternalPanelHold", "Save-InternalPanelHold", "Restore-InternalPanelBrightness"
$own = ($own -join "`n").Replace('"StudioDisplayHdrSdrWhiteWrite"', "`"$(Split-Path -Leaf $fixture)`"").Replace('Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared\ScreenshotSdrWhite.txt"', 'Get-StudioDisplayScreenshotHoldPath')
if ($own -match '\$env:|StudioDisplayHdrSdrWhiteWrite') { throw "The simulated displays would reach the real PC." }
[IO.File]::WriteAllText("$fixture\StudioDisplayHid.ps1", $own + @'

function Initialize-StudioDisplayHdrSdrNative { }
function Get-InternalPanelHoldPath { Join-Path ([SimulatedPc]::Folder) "InternalPanelBrightness.json" }
function Get-StudioDisplayScreenshotHoldPath { Join-Path ([SimulatedPc]::Folder) "ScreenshotSdrWhite.txt" }
function Get-ActivePowerPlan { [SimulatedPc]::Plan }
function Test-StudioDisplayWorker { param([string[]]$Name) -not @($Name | Where-Object { $_ -notin [SimulatedPc]::Services }) }
function Get-StudioDisplayConnectionSnapshot {
    [pscustomobject]@{
        Known = [SimulatedPc]::Known; StudioActive = [SimulatedPc]::XdrLit; InternalActive = [SimulatedPc]::PanelLit
        StudioTargetKey = [SimulatedPc]::Xdr; StudioMonitorDevicePath = '\\?\DISPLAY#APPAE3A#4&1a2b3c4d&0&UID69#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
        Signature = "$([SimulatedPc]::Xdr) $([SimulatedPc]::XdrLit) $([SimulatedPc]::PanelLit)"
    }
}
function Get-StudioDisplayHdrSdrBrightness { if ([SimulatedPc]::Hdr) { [pscustomobject]@{ Percent = [SimulatedPc]::Sdr } } }
function Set-StudioDisplayHdrSdrBrightness { param([int]$Percent) [SimulatedPc]::WriteSdr($Percent) }
function Get-StudioDisplayBrightnessPercent { [SimulatedPc]::ReadUsb() }
function Set-StudioDisplayBrightnessPercent { param([int]$Percent) [SimulatedPc]::WriteUsb($Percent) }
function Get-InternalPanelBrightness {
    if ([SimulatedPc]::HasPanel) { [pscustomobject]@{ InstanceName = "panel"; Percent = [SimulatedPc]::ReadPanel(); Levels = [SimulatedPc]::Levels } }
    else { [SimulatedPc]::PanelReads++ }
}
function Set-InternalPanelBrightness { param([int]$Percent) [SimulatedPc]::WritePanel($Percent) }
# In place of the reports of Windows, the test puts events with this name into the lane.
function Register-WmiEvent {
    param([string]$Namespace, [string]$Class, [string]$SourceIdentifier, [scriptblock]$Action)
    if ([SimulatedPc]::ListenFault) { throw [SimulatedPc]::ListenFault }
    if ($Action -or $Class -ne "WmiMonitorBrightnessEvent") { [SimulatedPc]::Add("a subscription that cannot work") }
    [SimulatedPc]::Listeners++
    Register-ObjectEvent -InputObject ([SimulatedPc]::Reports) -EventName Elapsed -SourceIdentifier $SourceIdentifier
}
function Unregister-Event { param([string]$SourceIdentifier) [SimulatedPc]::Listeners--; Microsoft.PowerShell.Utility\Unregister-Event -SourceIdentifier $SourceIdentifier }
'@)
[SimulatedPc]::Folder = $fixture
[IO.File]::WriteAllText("$fixture\StudioDisplayProcess.ps1", "")
Copy-Item -LiteralPath (Join-Path $SourceRoot "StudioDisplayPanelData.ps1") -Destination $fixture
. (Join-Path $SourceRoot "StudioDisplayBackground.ps1")
. "$fixture\StudioDisplayHid.ps1"
. "$fixture\StudioDisplayPanelData.ps1"
function Test-StudioDisplayLidPresent { [SimulatedPc]::Lid }
function Get-StudioDisplayPanelSeconds { $script:clock }

# --- helpers
$watch = New-Object System.Diagnostics.Stopwatch
$longest = 0.0
function Invoke-Call {
    # Every call that the tray would make goes through here and is timed.
    param([scriptblock]$Call)
    $watch.Restart()
    & $Call
    $script:longest = [Math]::Max($script:longest, $watch.Elapsed.TotalMilliseconds)
}
function Step-Tray {
    # One tick of the tray's timer, some simulated seconds after the last one.
    param([double]$Seconds = 0)
    $script:clock += $Seconds
    $connection = Get-StudioDisplayConnectionSnapshot
    Invoke-Call { Update-StudioDisplayPanelData -Connection $connection -Display $display -PanelShown $shown -Repairing $repairing }
}
function Wait-Tray {
    # Lets the lanes answer, without any simulated time passing, until the tray wants nothing more of them.
    param([double]$Seconds = 0)
    Step-Tray $Seconds
    $limit = [Diagnostics.Stopwatch]::StartNew()
    while ($studioDisplayPanelData.External.Work -or $studioDisplayPanelData.Internal.Work) {
        if ($limit.Elapsed.TotalSeconds -gt 20) { throw "A lane does not answer." }
        while (-not ((Test-StudioDisplayLaneFree -Name External) -and (Test-StudioDisplayLaneFree -Name Internal)) -and $limit.Elapsed.TotalSeconds -le 20) { Start-Sleep -Milliseconds 2 }
        Step-Tray
    }
}
function Skip-Time {
    param([int]$Seconds)
    for ($i = 0; $i -lt $Seconds; $i++) { Wait-Tray 1 }
}
function Close-Pc {
    [void][SimulatedPc]::UsbAnswers.Set()
    [void][SimulatedPc]::PanelAnswers.Set()
    if ($studioDisplayPanelData) { Wait-Tray; Close-StudioDisplayPanelData }
}
function New-Pc {
    # The tray has just started on a PC with this state. -Open opens the panel as well.
    param([hashtable]$Is = @{}, [string]$Note, [switch]$Open)
    Close-Pc
    [SimulatedPc]::Reset()
    foreach ($file in (Get-InternalPanelHoldPath), (Get-StudioDisplayScreenshotHoldPath)) { [IO.File]::Delete($file) }
    foreach ($name in $Is.Keys) { [SimulatedPc]::$name = $Is[$name] }
    if ($Note) { Set-Note $Note }
    $script:clock = 1000.0
    $script:display = $null
    $script:repairing = $false
    $script:shown = $Open.IsPresent
    Initialize-StudioDisplayPanelData -Root $fixture
    Wait-Tray
}
function Set-Note {
    # The mirror's note about the present power plan, for example "100>85", or none.
    param([string]$Note)
    if (-not $Note) { [IO.File]::Delete((Get-InternalPanelHoldPath)); return }
    $own, $resting = $Note -split ">"
    [IO.File]::WriteAllText((Get-InternalPanelHoldPath), "{`"$([SimulatedPc]::Plan)`":{`"Own`":$own,`"Resting`":$resting}}")
}
function Set-PanelLevel { param([int]$Percent) [SimulatedPc]::Panel[[SimulatedPc]::Plan] = $Percent }
function Send-Report {
    # Windows reports that the level of the built-in panel has changed.
    [void]$script:studioDisplayLanes.Internal.Runspace.Events.GenerateEvent($studioDisplayPanelEvent, $null, $null, $null)
    $limit = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Get-StudioDisplayLaneEventCount -Name Internal) -and $limit.Elapsed.TotalSeconds -lt 5) { Start-Sleep -Milliseconds 2 }
}
function Get-Shown {
    # What the panel shows: the XDR | the built-in panel.
    $levels = Get-StudioDisplayPanelLevels
    $external = $levels.External
    $internal = $levels.Internal
    $xdr = "$($external.Source) $(if ($null -eq $external.Percent) { '-' } else { $external.Percent })$(if ($external.Readable -eq $false) { ' unreadable' })$(if ($external.Failed) { ' failed' })"
    $lap = if ($internal.Exists -eq $false) { "none" } else {
        "$(if ($internal.Known) { $internal.Percent } else { '-' })$(if ($internal.Held) { ' held' })$(if ($internal.Unread) { ' unread' })$(if ($internal.Failed) { ' failed' })"
    }
    "$($xdr.Trim()) | $lap"
}
function Assert-Shown {
    # Compares what the panel shows and, if given, what was written since the last look.
    param([string]$Name, [string]$Shown, [string]$Written = "")
    $seen = Get-Shown
    $log = [SimulatedPc]::TakeLog()
    Assert-That $Name ($seen -eq $Shown -and $log -eq $Written) "shows [$seen], expected [$Shown]; wrote [$log], expected [$Written]"
}

try {
    # --- opening the panel -------------------------------------------------------------------------------------
    New-Pc
    Skip-Time 5
    Assert-That "while the panel is closed, the XDR is left alone and the built-in panel was asked once" ([SimulatedPc]::UsbReads -eq 0 -and [SimulatedPc]::PanelReads -eq 1 -and [SimulatedPc]::Listeners -eq 0) "$([SimulatedPc]::UsbReads) $([SimulatedPc]::PanelReads) $([SimulatedPc]::Listeners)"
    $shown = $true
    Wait-Tray
    Assert-Shown "the open panel shows both levels, and opening it writes neither" "back 45 | 72"
    $reads = [SimulatedPc]::UsbReads
    Skip-Time 4
    Assert-That "the XDR is read every second, and Windows reports the built-in panel" ([SimulatedPc]::UsbReads - $reads -eq 4 -and [SimulatedPc]::PanelReads -eq 2 -and [SimulatedPc]::Listeners -eq 1) "$([SimulatedPc]::UsbReads - $reads) $([SimulatedPc]::PanelReads) $([SimulatedPc]::Listeners)"
    [SimulatedPc]::Hdr = $true
    Skip-Time 1
    Assert-Shown "with HDR on, the level of SDR content takes the place of the backlight" "sdr 60 | 72"
    $display = [pscustomobject]@{ HdrKnown = $true; HdrActive = $false }
    Wait-Tray
    [SimulatedPc]::Hdr = $true; [SimulatedPc]::Sdr = 61
    $display = [pscustomobject]@{ HdrKnown = $true; HdrActive = $true }
    Wait-Tray
    Assert-Shown "when the tray has switched HDR, the level is read at once" "sdr 61 | 72"
    $shown = $false
    Wait-Tray
    $reads = [SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads
    Skip-Time 5
    Assert-That "closing it ends the readings and the reports" ([SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads -eq $reads -and [SimulatedPc]::Listeners -eq 0) "$([SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads - $reads) $([SimulatedPc]::Listeners)"
    [SimulatedPc]::Sdr = 33
    $shown = $true
    Step-Tray
    $first = Get-Shown
    Wait-Tray
    Assert-That "it opens with the last numbers and then shows the new ones" ($first -eq "sdr 61 | 72" -and (Get-Shown) -eq "sdr 33 | 72") "$first, $(Get-Shown)"

    # --- the two displays never share a number -----------------------------------------------------------------
    # The three levels get numbers of a different kind each, so a mixed-up one would show.
    New-Pc -Is @{ Sdr = 60; Back = 45; Panel = [Collections.Generic.Dictionary[string, int]]::new() }
    [SimulatedPc]::Panel.Add("balanced", 71)
    $shown = $true
    Wait-Tray
    $random = New-Object System.Random 5
    $kinds = @{ sdr = 0; back = 5; panel = 1 } # the last digit
    $mixed = @(foreach ($step in 1..60) {
        switch ($random.Next(4)) {
            0 { [SimulatedPc]::Hdr = -not [SimulatedPc]::Hdr; Wait-Tray 1 }
            1 { Set-StudioDisplayInternalLevel -Percent (10 * $random.Next(10) + 1) }
            default {
                $source = (Get-StudioDisplayPanelLevels).External.Source
                Set-StudioDisplayExternalLevel -Percent (10 * $random.Next(10) + $kinds[$source]) -Source $source -End
            }
        }
        Wait-Tray
        $levels = Get-StudioDisplayPanelLevels
        $source = if ([SimulatedPc]::Hdr) { "sdr" } else { "back" }
        $wrong = @([SimulatedPc]::TakeLog() -split ", " | Where-Object { $_ -and [int]($_ -split " ")[1] % 10 -ne $kinds[($_ -split " ")[0]] })
        if ($levels.External.Source -ne $source -or $levels.External.Percent % 10 -ne $kinds[$source] -or $levels.Internal.Percent % 10 -ne 1 -or $wrong) { "step ${step}: $(Get-Shown), wrote $wrong" }
        if ([SimulatedPc]::Sdr % 10 -ne 0 -or [SimulatedPc]::Back % 10 -ne 5 -or [SimulatedPc]::Panel["balanced"] % 10 -ne 1) { "step ${step}: a display has the number of another" }
    })
    Assert-That "in 60 changes of either slider and of HDR, no number goes from one level to another" ($mixed.Count -eq 0) ($mixed -join "; ")
    New-Pc -Open
    Set-StudioDisplayExternalLevel -Percent 30 -Source back -End
    Wait-Tray
    Assert-Shown "moving the slider of the XDR leaves the built-in panel alone" "back 30 | 72" "back 30"
    Set-StudioDisplayInternalLevel -Percent 20
    Wait-Tray
    Assert-Shown "and the other way round" "back 30 | 20" "panel 20"

    # --- a display that takes its time -------------------------------------------------------------------------
    # The XDR needs 0.7 s for every answer. The tray goes on, and so does the built-in panel. Another program can hold
    # this PC up for a moment, so the best of three runs counts.
    $slowest = foreach ($run in 1..3) {
        New-Pc -Is @{ Slow = 700 }
        $shown = $true
        $longest = 0.0
        foreach ($i in 1..20) {
            Step-Tray 0.25
            Invoke-Call { Set-StudioDisplayExternalLevel -Percent (40 + $i) -Source back }
            Invoke-Call { Set-StudioDisplayInternalLevel -Percent (20 + $i) }
            Invoke-Call { $null = Get-StudioDisplayPanelLevels }
            Invoke-Call { $null = Get-StudioDisplayLookBrightness }
            Start-Sleep -Milliseconds 30
        }
        $beside = [SimulatedPc]::TakeLog()
        $longest
        if ($longest -lt 50) { break }
    }
    $best = ($slowest | Measure-Object -Minimum).Minimum
    Assert-That "no call waits for a slow XDR: none takes 50 ms" ($best -lt 50) ("{0:0.0} ms" -f $best)
    Assert-That "the built-in panel follows its slider meanwhile" ($beside -match "panel \d+, panel \d+") $beside
    Wait-Tray
    Assert-That "in the end both have the last level" ((Get-Shown) -eq "back 60 | 40" -and [SimulatedPc]::Back -eq 60 -and [SimulatedPc]::Panel["balanced"] -eq 40) "$(Get-Shown), $([SimulatedPc]::TakeLog())"

    # --- moving a slider ---------------------------------------------------------------------------------------
    New-Pc -Open
    [void][SimulatedPc]::UsbAnswers.Reset()
    [void][SimulatedPc]::PanelAnswers.Reset()
    foreach ($percent in 50..70) {
        Set-StudioDisplayExternalLevel -Percent $percent -Source back
        Set-StudioDisplayInternalLevel -Percent (100 - $percent)
        Step-Tray 0.02
    }
    $moving = Get-Shown
    [void][SimulatedPc]::UsbAnswers.Set()
    [void][SimulatedPc]::PanelAnswers.Set()
    Wait-Tray
    $log = [SimulatedPc]::TakeLog()
    Assert-That "while a slider moves, one write is under way and then only the last level follows" ((($log -split ", ") -match "back") -join "," -eq "back 50,back 70" -and (($log -split ", ") -match "panel") -join "," -eq "panel 50,panel 30") $log
    Assert-That "the panel shows the chosen levels at once" ($moving -eq "back 70 | 30" -and (Get-Shown) -eq $moving) "$moving, $(Get-Shown)"
    [void][SimulatedPc]::UsbAnswers.Reset()
    Step-Tray 1 # A reading is under way when the slider moves.
    Set-StudioDisplayExternalLevel -Percent 20 -Source back -End
    [void][SimulatedPc]::UsbAnswers.Set()
    while (-not (Test-StudioDisplayLaneFree -Name External)) { Start-Sleep -Milliseconds 2 }
    Step-Tray
    $between = Get-Shown
    Wait-Tray
    Assert-That "a reading from before the movement does not bring the old number back" ($between -eq "back 20 | 30" -and (Get-Shown) -eq "back 20 | 30") "$between, $(Get-Shown)"
    New-Pc -Is @{ Levels = [int[]](0, 14, 28, 42, 57, 71, 85, 100) } -Open
    Set-StudioDisplayInternalLevel -Percent 50
    Set-StudioDisplayInternalLevel -Percent 52
    Wait-Tray
    Assert-Shown "a panel with eight steps goes to the nearest one" "back 45 | 57" "panel 57"
    Assert-That "and the slider knows these steps" ("$((Get-StudioDisplayPanelLevels).Internal.Levels)" -eq "0 14 28 42 57 71 85 100") "$((Get-StudioDisplayPanelLevels).Internal.Levels)"

    # --- HDR changes while the slider moves -------------------------------------------------------------------
    New-Pc -Open
    Set-StudioDisplayExternalLevel -Percent 50 -Source back
    Wait-Tray
    [SimulatedPc]::Hdr = $true
    Set-StudioDisplayExternalLevel -Percent 55 -Source back
    Set-StudioDisplayExternalLevel -Percent 60 -Source back
    Wait-Tray
    Assert-Shown "when HDR goes on, the number in hand is written to neither level" "sdr 60 | 72" "back 50"
    [SimulatedPc]::Sdr = 66
    Set-StudioDisplayExternalLevel -Percent 70 -Source back
    Set-StudioDisplayExternalLevel -Percent 75 -Source sdr
    Set-StudioDisplayExternalLevel -Percent 80 -Source sdr -End
    Wait-Tray 1
    Assert-Shown "nor is the rest of that movement, even once the panel knows of HDR" "sdr 66 | 72"
    Set-StudioDisplayExternalLevel -Percent 40 -Source sdr
    Wait-Tray
    Assert-Shown "the next movement counts again" "sdr 40 | 72" "sdr 40"
    [SimulatedPc]::Hdr = $false
    Set-StudioDisplayExternalLevel -Percent 90 -Source sdr -End
    Wait-Tray
    Assert-Shown "the same holds when HDR goes off" "back 50 | 72"
    [SimulatedPc]::Hdr = [SimulatedPc]::HdrEndsOnWrite = $true
    Wait-Tray 1
    Set-StudioDisplayExternalLevel -Percent 90 -Source sdr -End
    Wait-Tray
    Assert-Shown "also in the very moment of writing, and that is no failure" "back 50 | 72"
    [SimulatedPc]::Hdr = $true
    Wait-Tray 1
    Set-StudioDisplayExternalLevel -Percent 35 -Source sdr
    Wait-Tray
    Complete-StudioDisplayExternalSlide
    Assert-Shown "letting the slider go writes nothing more" "sdr 35 | 72" "sdr 35"
    [SimulatedPc]::Hdr = $false
    Set-StudioDisplayExternalLevel -Percent 45 -Source back
    Wait-Tray
    Assert-Shown "and what is set right after it is another movement" "back 45 | 72" "back 45"
    Set-StudioDisplayExternalLevel -Percent 50 -Source back -End
    Wait-Tray
    Assert-Shown "with the level that it was given" "back 50 | 72" "back 50"
    [void][SimulatedPc]::UsbAnswers.Reset()
    Set-StudioDisplayExternalLevel -Percent 51 -Source back
    Set-StudioDisplayExternalLevel -Percent 52 -Source sdr
    [void][SimulatedPc]::UsbAnswers.Set()
    Wait-Tray
    Assert-Shown "a movement that changes its kind ends there" "back 51 | 72" "back 51"
    Set-StudioDisplayExternalLevel -Percent 53 -Source back
    Wait-Tray
    $still = [SimulatedPc]::TakeLog()
    $script:clock += 2
    Set-StudioDisplayExternalLevel -Percent 54 -Source back
    Wait-Tray
    Assert-Shown "and after a pause a new one begins, if nobody has said that the old one is over" "back 54 | 72" "${still}back 54"

    # --- a display that does not answer -----------------------------------------------------------------------
    New-Pc
    [void][SimulatedPc]::UsbAnswers.Reset()
    $shown = $true
    Step-Tray 1
    $reads = [SimulatedPc]::UsbReads
    while (-not [SimulatedPc]::UsbReads) { Start-Sleep -Milliseconds 2 }
    foreach ($i in 1..9) { Step-Tray 1 }
    $before = Get-Shown
    Step-Tray 1
    Assert-That "an XDR that has not answered for ten seconds counts as unreadable, and not before" ($before -eq "- | 72" -and (Get-Shown) -eq "- unreadable | 72") "$before, $(Get-Shown)"
    foreach ($i in 1..5) { Step-Tray 1 }
    Assert-That "it is not asked a second time meanwhile" ([SimulatedPc]::UsbReads -eq 1) "$([SimulatedPc]::UsbReads)"
    Set-StudioDisplayExternalLevel -Percent 80 -Source back
    Step-Tray 9.9
    $before = Get-Shown
    Step-Tray 0.1
    Assert-That "a level that is chosen meanwhile has failed after ten seconds" ($before -eq "back 80 unreadable | 72" -and (Get-Shown) -eq "- unreadable failed | 72") "$before, $(Get-Shown)"
    [void][SimulatedPc]::UsbAnswers.Set()
    Wait-Tray 1
    Assert-That "its late answer counts if nothing has changed" ((Get-Shown) -like "back 45* | 72") (Get-Shown)

    New-Pc -Open
    [void][SimulatedPc]::UsbAnswers.Reset()
    $reads = [SimulatedPc]::UsbReads
    Step-Tray 1
    while ([SimulatedPc]::UsbReads -eq $reads) { Start-Sleep -Milliseconds 2 }
    [SimulatedPc]::Back = 80; [SimulatedPc]::Xdr = "b" # The cable was pulled out and is back in.
    Step-Tray 1
    $look = Get-StudioDisplayLookBrightness
    $forgot = Get-Shown
    [void][SimulatedPc]::UsbAnswers.Set()
    while (-not (Test-StudioDisplayLaneFree -Name External)) { Start-Sleep -Milliseconds 2 }
    Step-Tray
    $dropped = Get-Shown
    Wait-Tray
    Assert-That "nor does the automatic part keep what it knew about the old connection" ($null -eq $look.Ok) "$($look.Ok)"
    Assert-That "an answer from before a new connection is dropped, and the XDR is asked again" ($forgot -eq "- | 72" -and $dropped -eq "- | 72" -and (Get-Shown) -eq "back 80 | 72") "$forgot, $dropped, $(Get-Shown)"
    [SimulatedPc]::PanelLit = $false
    Step-Tray
    $kept = Get-Shown
    Assert-That "closing the lid does not make the panel forget the XDR" ($kept -like "back 80 |*") $kept

    # --- repairs ----------------------------------------------------------------------------------------------
    New-Pc -Open
    [void][SimulatedPc]::UsbAnswers.Reset()
    $reads = [SimulatedPc]::UsbReads
    Step-Tray 1
    while ([SimulatedPc]::UsbReads -eq $reads) { Start-Sleep -Milliseconds 2 }
    [SimulatedPc]::Back = 90
    $hangs = Request-StudioDisplayLum
    $repairing = $true
    Step-Tray 1
    $given = "$($hangs.State) [$((Get-StudioDisplayLookBrightness).Ok)]"
    [void][SimulatedPc]::UsbAnswers.Set()
    Wait-Tray
    $dropped = Get-Shown
    $reads = [SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads
    Set-StudioDisplayExternalLevel -Percent 10 -Source back
    Set-StudioDisplayInternalLevel -Percent 10
    $null = Get-StudioDisplayLookBrightness -Fresh
    $request = Request-StudioDisplayLum
    Skip-Time 3
    Assert-That "a repair is not disturbed: nothing is read or written, and an answer from before does not count" ($dropped -eq "back 45 | 72" -and [SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads -eq $reads -and
        -not [SimulatedPc]::TakeLog() -and $request.State -eq "Failed") "$dropped, $([SimulatedPc]::UsbReads + [SimulatedPc]::PanelReads - $reads) readings, request $($request.State)"
    Assert-That "whoever waited for an answer hears that none will come" ($given -eq "Failed []") $given
    $repairing = $false
    Wait-Tray
    Assert-Shown "after it, both are read again" "back 90 | 72"

    # --- levels that cannot be set or read --------------------------------------------------------------------
    New-Pc -Open
    [SimulatedPc]::WriteFault = [SimulatedPc]::PanelFault = "Access denied"
    Set-StudioDisplayExternalLevel -Percent 80 -Source back -End
    Wait-Tray
    Assert-Shown "if the XDR cannot be set, its slider goes back to the real level" "back 45 failed | 72"
    [SimulatedPc]::PanelFault = ""
    [SimulatedPc]::WriteFault = ""
    Set-StudioDisplayExternalLevel -Percent 81 -Source back -End
    Wait-Tray
    Assert-Shown "and the next try can work" "back 81 | 72" "back 81"
    [SimulatedPc]::PanelFault = "Access denied"
    Set-StudioDisplayInternalLevel -Percent 40
    while (-not (Test-StudioDisplayLaneFree -Name Internal)) { Start-Sleep -Milliseconds 2 }
    [SimulatedPc]::PanelFault = ""
    Wait-Tray
    Assert-Shown "the same goes for the built-in panel" "back 81 | 72 failed"
    Set-StudioDisplayInternalLevel -Percent 41
    Wait-Tray
    Assert-Shown "which has its message only until the next try" "back 81 | 41" "panel 41"
    [SimulatedPc]::ReadFault = [SimulatedPc]::WriteFault = "gone"
    Set-StudioDisplayExternalLevel -Percent 20 -Source back -End
    Wait-Tray
    Assert-Shown "if the XDR cannot even be read, there is no number" "back - unreadable failed | 41"
    $shown = $false; Wait-Tray; $shown = $true; Wait-Tray
    Assert-Shown "a panel that is opened again does not speak of the last failure" "back - unreadable | 41"

    # The button that tries again.
    $request = Request-StudioDisplayLum
    $same = [object]::ReferenceEquals($request, (Request-StudioDisplayLum))
    $running = $request.State
    Wait-Tray
    Assert-That "trying again tells that it is under way and that it has failed" ($same -and $running -eq "Running" -and $request.State -eq "Failed" -and $request.Goal -eq "" -and $request.At -is [DateTime]) "$same $running $($request.State)"
    [SimulatedPc]::ReadFault = ""
    $next = Request-StudioDisplayLum
    Wait-Tray
    Assert-That "the next try is a new one and can work" ($next.Id -gt $request.Id -and $next.State -eq "Done" -and (Get-Shown) -eq "back 81 | 41") "$($next.Id) $($next.State) $(Get-Shown)"
    [void][SimulatedPc]::UsbAnswers.Reset()
    $hangs = Request-StudioDisplayLum
    Step-Tray 9.9
    $running = $hangs.State
    Step-Tray 0.1
    Assert-That "it does not go on for longer than ten seconds" ($running -eq "Running" -and $hangs.State -eq "Failed") "$running $($hangs.State)"

    # --- what the automatic part asks -------------------------------------------------------------------------
    New-Pc -Is @{ Hdr = $true }
    $first = Get-StudioDisplayLookBrightness
    Wait-Tray
    $second = Get-StudioDisplayLookBrightness
    Assert-That "whether the XDR's brightness can be read is unknown first and then known, also with HDR on" ($null -eq $first.Ok -and $second.Ok -eq $true -and $second.At -gt (Get-Date).AddMinutes(-1) -and [SimulatedPc]::UsbReads -eq 1) "[$($first.Ok)] [$($second.Ok)] $([SimulatedPc]::UsbReads)"
    [SimulatedPc]::ReadFault = "gone"
    $young = Get-StudioDisplayLookBrightness
    Wait-Tray
    $asked = [SimulatedPc]::UsbReads
    $script:clock += 3
    $old = Get-StudioDisplayLookBrightness
    Wait-Tray
    $new = Get-StudioDisplayLookBrightness
    Assert-That "the next look asks again, and until then the last answer stands" ($young.Ok -and $asked -eq 1 -and $old.Ok -and $new.Ok -eq $false) "$($young.Ok) $asked $($old.Ok) $($new.Ok)"
    [SimulatedPc]::ReadFault = ""
    [void][SimulatedPc]::UsbAnswers.Reset()
    $answers = @(Get-StudioDisplayLookBrightness -Fresh)
    foreach ($seconds in 9.9, 0.1) { Step-Tray $seconds; $answers += Get-StudioDisplayLookBrightness }
    [void][SimulatedPc]::UsbAnswers.Set()
    Wait-Tray
    $answers += Get-StudioDisplayLookBrightness
    Assert-That "after a new connection nothing is known until the answer comes, and ten seconds without one mean no" ((($answers | ForEach-Object { "[$($_.Ok)]" }) -join "") -eq "[][][False][True]") (($answers | ForEach-Object { "[$($_.Ok)]" }) -join "")
    New-Pc -Open
    $look = Get-StudioDisplayLookBrightness
    Wait-Tray
    Assert-That "with HDR off, what the panel reads also answers the automatic part" ($look.Ok -eq $true -and [SimulatedPc]::UsbReads -eq 1) "[$($look.Ok)] $([SimulatedPc]::UsbReads)"

    # --- which level is the built-in panel's own ---------------------------------------------------------------
    # Lit or dark, what the mirror has noted, what Windows reports, what was read while the panel was lit, and what to show.
    $rows = @(
        @("lit", "", 55, 0, "55"), @("lit", "100>85", 85, 0, "100 held"), @("lit", "", $null, 0, "- unread"),
        @("dark", "", 70, 0, "-"), @("dark", "", 70, 64, "64"), @("dark", "", 55, 0, "55"), @("dark", "", 0, 64, "-"),
        @("dark", "100>85", 85, 0, "100 held"), @("dark", "100>85", 0, 0, "100 held"), @("dark", "100>85", 40, 0, "40 held"),
        @("dark", "100>85", $null, 0, "100 held"), @("dark", "", $null, 0, "-")
    )
    $wrong = @(foreach ($row in $rows) {
        $lit, $note, $reported, $litBefore, $expected = $row
        New-Pc -Is @{ HasPanel = [bool]$litBefore; PanelLit = [bool]$litBefore }
        if ($litBefore) { Set-PanelLevel $litBefore; $shown = $true; Wait-Tray 1; $shown = $false; Wait-Tray 1 }
        [SimulatedPc]::PanelLit = $lit -eq "lit"
        [SimulatedPc]::HasPanel = $null -ne $reported
        if ($null -ne $reported) { Set-PanelLevel $reported }
        Set-Note $note
        $shown = $true
        Wait-Tray 1
        $seen = ((Get-Shown) -split " \| ")[1]
        if ($seen -ne $expected -or [SimulatedPc]::TakeLog()) { "$lit, note [$note], reports [$reported], before [$litBefore]: shows [$seen] instead of [$expected]" }
    })
    Assert-That "the panel's own level is found in each of the 12 cases" ($wrong.Count -eq 0) ($wrong -join "; ")

    # The mirror's own code rests panels of all kinds, and what it guesses must be recognized as a guess.
    . ([scriptblock]::Create((Get-FunctionText "SystemBrightnessMirror.ps1" "Update-PanelHold") -join "`n"))
    $unknownPanelPercent = [int][regex]::Match([IO.File]::ReadAllText((Join-Path $SourceRoot "SystemBrightnessMirror.ps1")), '(?m)^\$unknownPanelPercent = (\d+)').Groups[1].Value
    function Set-PanelRest { param($State, $Percent) $script:rested = $Percent; $true }
    function Write-Log { }
    $guesses = foreach ($steps in 100, 20, 10, 7, 4, 3, 2, 1) {
        $levels = [int[]](0..$steps | ForEach-Object { [Math]::Round(100 * $_ / $steps) })
        $rested = "none"
        & { function Save-InternalPanelHold { }; Update-PanelHold -State @{ Rest = 0; Levels = $levels; PanelWasLit = $false; Held = @{}; Plan = "x" } }
        $guess = Get-StudioDisplayGuessedLevel -Levels $levels
        if ("$guess" -ne "$(if ($rested -ne 'none') { $rested })") { "$steps steps: $guess instead of $rested" }
    }
    Assert-That "a level that the mirror only guesses is known as a guess on every kind of panel" ($unknownPanelPercent -eq $studioDisplayUnknownPanelPercent -and -not $guesses) ($guesses -join "; ")

    New-Pc -Is @{ HasPanel = $false; Lid = $false; PanelLit = $false } -Open
    $reads = [SimulatedPc]::PanelReads
    Skip-Time 6
    Assert-Shown "a desktop PC has no built-in panel to show" "back 45 | none"
    Assert-That "nor is it asked for one again and again" ([SimulatedPc]::PanelReads -eq $reads) "$([SimulatedPc]::PanelReads - $reads)"
    New-Pc -Is @{ PanelFault = "timeout" } -Open
    $silent = Get-Shown
    [SimulatedPc]::PanelFault = ""
    Skip-Time 4
    $waiting = Get-Shown
    Skip-Time 1
    Assert-That "a lit panel that does not answer is asked again after five seconds" ($silent -eq "back 45 | - unread" -and $waiting -eq $silent -and (Get-Shown) -eq "back 45 | 72") "$silent, $waiting, $(Get-Shown)"

    # --- when the built-in panel may be set -------------------------------------------------------------------
    New-Pc -Is @{ PanelLit = $false } -Open
    Set-StudioDisplayInternalLevel -Percent 30
    Wait-Tray
    Assert-Shown "a dark panel is never set" "back 45 | 72"
    New-Pc -Open
    [SimulatedPc]::PanelLit = $false # The tray has not looked since.
    Set-StudioDisplayInternalLevel -Percent 30
    Wait-Tray
    Assert-Shown "nor one that has just gone dark" "back 45 | 72"
    New-Pc -Is @{ PanelLit = $false } -Note "100>72" -Open
    [SimulatedPc]::PanelLit = $true
    Wait-Tray 1
    $held = Get-Shown
    Set-StudioDisplayInternalLevel -Percent 30
    Wait-Tray
    Assert-That "nor one that the mirror still has to put back" ($held -eq "back 45 | 100 held" -and -not [SimulatedPc]::TakeLog()) $held
    Set-PanelLevel 100; Set-Note ""
    Wait-Tray 1
    Assert-Shown "once the mirror has done that, the level is read again" "back 45 | 100"
    Set-Note "100>85" # The mirror notes this only for a dark panel, and the tray has not looked since.
    Set-StudioDisplayInternalLevel -Percent 30
    Wait-Tray
    Assert-That "the note is looked at again just before the level is set" (-not [SimulatedPc]::TakeLog()) (Get-Shown)
    Set-Note ""
    Wait-Tray 1
    Set-StudioDisplayInternalLevel -Percent 30
    Wait-Tray
    Assert-Shown "and then the slider works" "back 45 | 30" "panel 30"

    # --- changes that Windows reports ---------------------------------------------------------------------------
    New-Pc -Open
    Set-PanelLevel 40
    Wait-Tray
    $silent = Get-Shown
    Send-Report
    Wait-Tray
    Assert-That "a brightness key on the lit panel moves its slider as soon as Windows reports it" ($silent -eq "back 45 | 72" -and (Get-Shown) -eq "back 45 | 40") "$silent, $(Get-Shown)"
    [SimulatedPc]::PanelLit = $false
    Skip-Time 6
    Set-PanelLevel 50; Send-Report
    Wait-Tray
    $moved = Get-Shown
    Set-PanelLevel 40
    Wait-Tray 1
    Assert-That "on a dark panel the mirror gets a second to undo it" ($moved -eq "back 45 | 40" -and (Get-Shown) -eq "back 45 | 40") "$moved, $(Get-Shown)"
    [SimulatedPc]::Plan = "performance"
    Wait-Tray 1
    $plan = Get-Shown
    Set-PanelLevel 35
    Skip-Time 4
    Assert-That "another power plan has another level, which can come late" ($plan -eq "back 45 | 30" -and (Get-Shown) -eq "back 45 | 35") "$plan, $(Get-Shown)"
    New-Pc -Is @{ ListenFault = "not supported" } -Open
    Set-PanelLevel 44
    Skip-Time 5
    Assert-Shown "where Windows reports nothing, the panel asks from time to time" "back 45 | 44"

    # --- a panel that nobody else puts back -------------------------------------------------------------------
    function Get-PutBack {
        # Returns after how many seconds the panel got its own 100% back.
        param([string[]]$Services = @(), [scriptblock]$AfterTwoSeconds = { })
        New-Pc -Is @{ PanelLit = $false; Services = $Services } -Note "100>85"
        Set-PanelLevel 85
        Skip-Time 10
        [SimulatedPc]::PanelLit = $true
        foreach ($second in 0..9) {
            if ($second -eq 2) { & $AfterTwoSeconds }
            Wait-Tray $(if ($second) { 1 } else { 0 })
            $log = [SimulatedPc]::TakeLog()
            if ($log) { return "$log after $second" }
        }
        "never"
    }
    $alone = Get-PutBack
    Assert-That "without the mirror, a panel that is lit gets its own level back, once that has settled" ($alone -eq "panel 100 after 4" -and -not [IO.File]::Exists((Get-InternalPanelHoldPath))) $alone
    $mirror = Get-PutBack -Services SystemBrightnessMirror
    $repair = Get-PutBack -AfterTwoSeconds { $script:repairing = $true }
    Assert-That "that is left to a mirror that runs, and to the time after a repair" ($mirror -eq "never" -and $repair -eq "never") "$mirror, $repair"
    New-Pc -Is @{ PanelLit = $false; Services = @() } -Note "100>85"
    Set-PanelLevel 85
    Skip-Time 8
    Assert-That "a dark panel stays where the mirror has left it" (-not [SimulatedPc]::TakeLog())

    # --- a snipping capture ----------------------------------------------------------------------------------
    # The guard has lowered SDR content from 80% to 40% for the capture. Windows counts 80 nits as 1000.
    New-Pc -Is @{ Hdr = $true; Sdr = 40 }
    [IO.File]::WriteAllLines((Get-StudioDisplayScreenshotHoldPath), [string[]]("4000 3000 $otherPath", "5000 3000 $xdrPath"))
    $shown = $true
    Wait-Tray
    Assert-Shown "during a capture the slider keeps the level that comes back" "sdr 80 | 72"
    [SimulatedPc]::Sdr = 45
    $key = Receive-StudioDisplayKeyNotice -To 45 -Control 1
    $moved = Get-Shown
    Wait-Tray 1
    Assert-That "a brightness key counts from there, in the hint as well" ($key -eq 85 -and $moved -eq "sdr 85 | 72" -and (Get-Shown) -eq "sdr 85 | 72") "$key, $moved, $(Get-Shown)"
    Assert-That "but not beyond 100%" ((Receive-StudioDisplayKeyNotice -To 65 -Control 1) -eq 100)
    Set-StudioDisplayExternalLevel -Percent 50 -Source sdr -End
    Wait-Tray
    $left = [IO.File]::ReadAllLines((Get-StudioDisplayScreenshotHoldPath)) -join "|"
    Assert-That "the slider sets its level at once, and the guard does not undo it" ([SimulatedPc]::TakeLog() -eq "sdr 50" -and (Get-Shown) -eq "sdr 50 | 72" -and $left -eq "4000 3000 $otherPath") "$(Get-Shown) $left"
    [IO.File]::WriteAllLines((Get-StudioDisplayScreenshotHoldPath), [string[]]"5000 3000 $xdrPath")
    [SimulatedPc]::Services = @("SystemBrightnessMirror")
    Wait-Tray 1
    Assert-Shown "a note without a guard says nothing" "sdr 50 | 72"

    # --- what the key programs report --------------------------------------------------------------------------
    New-Pc -Open
    $key = Receive-StudioDisplayKeyNotice -To 50 -Control 2
    Assert-That "a brightness key moves the slider of the XDR at once" ($key -eq 50 -and (Get-Shown) -eq "back 50 | 72") "$key, $(Get-Shown)"
    [SimulatedPc]::Back = 52
    $bad = Receive-StudioDisplayKeyNotice -To -1 -Control 2
    $kept = Get-Shown
    Wait-Tray
    Assert-That "a key that has failed changes no number, and the XDR is asked for its level" ($bad -eq -1 -and $kept -eq "back 50 | 72" -and (Get-Shown) -eq "back 52 | 72") "$bad, $kept, $(Get-Shown)"

    # --- the end ----------------------------------------------------------------------------------------------
    [void][SimulatedPc]::UsbAnswers.Reset()
    Step-Tray 1
    $runspaces = "External", "Internal" | ForEach-Object { $studioDisplayLanes[$_].Runspace }
    while (-not (Test-StudioDisplayLaneFree -Name Internal)) { Start-Sleep -Milliseconds 2 }
    $watch.Restart()
    Close-StudioDisplayPanelData
    $milliseconds = $watch.ElapsedMilliseconds
    [void][SimulatedPc]::UsbAnswers.Set()
    Assert-That "closing ends the reports and does not wait for an XDR that hangs" ($milliseconds -lt 1000 -and $studioDisplayLanes.Count -eq 0 -and "$($runspaces[1].RunspaceStateInfo.State)" -eq "Closed") "$milliseconds ms, $($runspaces[1].RunspaceStateInfo.State)"
    $after = @(Update-StudioDisplayPanelData -Connection $null -Display $null -PanelShown $true -Repairing $false; Get-StudioDisplayPanelLevels; Set-StudioDisplayExternalLevel -Percent 5 -Source back; Set-StudioDisplayInternalLevel -Percent 5; Request-StudioDisplayLum)
    Assert-That "calls that come later do nothing" ($after.Count -eq 0 -and $null -eq (Get-StudioDisplayLookBrightness).Ok -and (Receive-StudioDisplayKeyNotice -To 5 -Control 2) -eq 5) "$($after.Count)"
}
catch { Assert-That "the test runs to its end" $false "$_ $($_.InvocationInfo.PositionMessage)" }
finally {
    [void][SimulatedPc]::UsbAnswers.Set()
    [void][SimulatedPc]::PanelAnswers.Set()
    Start-Sleep -Milliseconds 100
    Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "$script:passed passed, $script:failed failed."
exit $(if ($script:failed) { 1 } else { 0 })
