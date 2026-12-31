# The setup that the tests of the repair and of the tray share. It copies the modules to a temporary folder ($fixture),
# loads the functions of the scheduled task and of the repair into the caller, and simulates the scripts that they
# start. Dot-source it; the caller deletes the folder. -Module names further modules under test.
param(
    [Parameter(Mandatory = $true)][string]$SourceRoot,
    [string[]]$Module = @()
)

$fixture = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayRepairTest-" + [Guid]::NewGuid().ToString("N"))
$scriptRoot = $fixture
$reportsRoot = Join-Path $fixture "reports"
$installedManagerRoot = $fixture
[void][IO.Directory]::CreateDirectory($reportsRoot)

# --- load the code under test. Device operations and the registry are replaced in the copies of the modules.
foreach ($name in @("StudioDisplayState.ps1", "StudioDisplaySettings.ps1", "StudioDisplayRepairStatus.ps1", "StudioDisplayXdrNativeRecovery.ps1",
    "StudioDisplayXdrLinkCycle.ps1", "StudioDisplayXdrFallbackMonitor.ps1") + $Module) {
    Copy-Item -LiteralPath (Join-Path $SourceRoot $name) -Destination $fixture
}
# Waiting for the disk after every state file would take most of the time of this test.
$text = [IO.File]::ReadAllText("$fixture\StudioDisplayState.ps1")
if (-not $text.Contains('$stream.Flush($true)')) { throw "StudioDisplayState.ps1 no longer writes its files through to the disk." }
[IO.File]::WriteAllText("$fixture\StudioDisplayState.ps1", $text.Replace('$stream.Flush($true)', '$stream.Flush()'))
[IO.File]::AppendAllText("$fixture\StudioDisplayXdrFallbackMonitor.ps1", @'

function Open-XdrFallbackParameters {
    param([string]$Instance, [bool]$Writable)
    $testHive.OpenSubKey("Enum\$Instance\Device Parameters", $Writable)
}
'@)
[IO.File]::WriteAllText("$fixture\Repair-StudioDisplayIntegrated.ps1", "")

. "$fixture\StudioDisplayRepairStatus.ps1"
. "$fixture\StudioDisplaySettings.ps1"
. "$fixture\StudioDisplayXdrNativeRecovery.ps1"
. "$fixture\StudioDisplayXdrLinkCycle.ps1"
. "$fixture\StudioDisplayXdrFallbackMonitor.ps1"
foreach ($name in $Module) { . "$fixture\$name" }
. (Join-Path $PSScriptRoot "StudioDisplayTestPc.ps1")
. ([scriptblock]::Create((@(
    Get-FunctionSource -Path "$SourceRoot\StudioDisplayHid.ps1" -Name "Get-StudioDisplayScopedXdrConnection",
        "Get-StudioDisplayPresentXdrMonitorInstance", "Restart-StudioDisplayXdrMonitor", "Get-StudioDisplayModeState", "Get-StudioDisplayColorState", "Get-StudioDisplayRuntimeState",
        "Restore-StudioDisplayPanelLevel"
    Get-FunctionSource -Path "$SourceRoot\Repair-StudioDisplayIntegrated.ps1" -Except "Invoke-ElevatedSelf", "ConvertTo-ToolArgument", "Invoke-Tool"
    Get-FunctionSource -Path "$SourceRoot\Invoke-StudioDisplayAutoRepair.ps1"
    Get-FunctionSource -Path "$SourceRoot\Refresh-StudioDisplayXdrLink.ps1"
) -join "`n")))
# Once a second, the repair looks whether the display is still there. That takes two milliseconds, too little to move the
# simulated clock.
$repairStopCauseSource = ${function:Get-RepairStopCause}
function Get-RepairStopCause {
    param([DateTime]$Now)
    $pc.LookIsFree = $true
    try { & $repairStopCauseSource -Now $Now } finally { $pc.LookIsFree = $false }
}
$testHive = [StudioDisplayTestHive]::Load("$fixture\registry.dat")

$repairScript = "$fixture\Repair-StudioDisplayIntegrated.ps1"
$launcherLog = "$reportsRoot\StudioDisplayAutoRepairTask.log"
$resolutionLadderScript = "$fixture\Test-StudioDisplayResolutionLadder.ps1"
$externalModeRepairScript = "$fixture\Repair-StudioDisplayExternalMode.ps1"
$linkRefreshScript = "$fixture\Refresh-StudioDisplayXdrLink.ps1"
$bootCampDriverScript = "$fixture\Install-StudioDisplayBootCampStyleMonitorDriver.ps1"
$appleUsbInterfaceRepairScript = "$fixture\Repair-StudioDisplayAppleUsbInterfaces.ps1"
$hdrStateScript = "$fixture\Set-StudioDisplayHdrState.ps1"

# --- the scripts that the repair starts, and what they do to the simulated PC
function Resolve-StudioDisplayPowerShellExe { "Invoke-TestPowerShell" }
function Invoke-TestPowerShell {
    $file = [Array]::IndexOf($args, "-File")
    $global:LASTEXITCODE = Invoke-TestScript -Path $args[$file + 1] -Arguments @($args | Select-Object -Skip ($file + 2))
}
function Invoke-Tool {
    param([string]$Label, [string]$Script, [string[]]$Arguments = @(), [int]$TimeoutSeconds, [switch]$RestartsDevices)

    # The real one looks four times a second whether the repair has to end, and ends the tool then. Here the exception
    # comes out of the middle of the tool, which has a log of its own.
    $repairLog = $LogPath
    $pc.DuringTool = {
        $LogPath = $repairLog
        if ($RestartsDevices) { Add-StudioDisplayRepairOutage }
        try { Invoke-StudioDisplayRepairCheckpoint }
        catch [StudioDisplayRepairStop] { $script:repairWatch.CutOff = $true; throw }
    }
    try { [pscustomobject]@{ ExitCode = Invoke-TestScript -Path $Script -Arguments $Arguments; Output = @() } }
    finally { $pc.DuringTool = $null }
}
function Invoke-TestScript {
    param([string]$Path, [object[]]$Arguments)

    switch (Split-Path -Leaf $Path) {
        "Repair-StudioDisplayIntegrated.ps1" { return Invoke-TestWorker -Arguments $Arguments }
        "Refresh-StudioDisplayXdrLink.ps1" { return Invoke-TestLinkRefresh -Arguments $Arguments }
        "Repair-StudioDisplayExternalMode.ps1" {
            Step-TestPc -Seconds 4
            if ($pc.DesktopCovered -or -not $pc.ExternalModeWorks -or -not (Get-StudioDisplayConnectionSnapshot).CanSwitch) { return 4 }
            $pc.Actions.Add("external desktop")
            $pc.Desktop = "External"
            Set-TestPcState -Change $pc.AfterExternalMode
            if ($pc.FiveK60Listed -and "-TopologyOnly" -notin $Arguments) { $pc.Mode = "5120x2880@60" }
            return 0
        }
        "Install-StudioDisplayBootCampStyleMonitorDriver.ps1" {
            Step-TestPc -Seconds 16
            $pc.Actions.Add("driver")
            $pc.DriverInstalled = $true
            Set-TestPcState -Change $pc.AfterDriver
            return 0
        }
        "Test-StudioDisplayResolutionLadder.ps1" {
            Step-TestPc -Seconds 2
            $pc.Actions.Add("mode in the registry")
            Set-TestPcState -Change $pc.AfterModeInRegistry
            return 0
        }
        "Set-StudioDisplayHdrState.ps1" {
            Step-TestPc -Seconds 3
            $pc.Actions.Add("HDR on")
            if ($pc.DesktopCovered -or -not $pc.HdrSupported -or -not $pc.HdrSwitchWorks) { return 2 }
            $pc.HdrActive = $true
            return 0
        }
        "Repair-StudioDisplayAppleUsbInterfaces.ps1" {
            Step-TestPc -Seconds 96
            $pc.Actions.Add("USB repair")
            Set-TestPcState -Change $pc.AfterUsbRepair
            return $pc.UsbRepairExitCode
        }
        default { throw "The repair started an unexpected script: $Path" }
    }
}
function Invoke-TestLinkRefresh {
    param([object[]]$Arguments)
    $SettleSeconds = 5
    $LogPath = "$reportsRoot\StudioDisplayXdrLinkRefresh.log"
    $RestartFallbackMonitor = "-RestartFallbackMonitor" -in $Arguments
    $RestartAppleUsb4Router = "-RestartAppleUsb4Router" -in $Arguments
    $Force = "-Force" -in $Arguments
    if (-not (Test-RefreshVideoMode -When "at the start") -or $Force) { Invoke-LinkRefreshStep }
    Restore-RefreshVideoMode
    if (Test-RefreshVideoMode -When "at the end") { 0 } else { 2 }
}
function Invoke-TestWorker {
    param([object[]]$Arguments)
    $names = "Apply", "ForceLinkRefresh", "RestartAppleUsb4Router", "EnsureBootCampMonitorDriver", "AllowWcgFallback",
        "AllowHdrIdentityRollback", "SkipHdr", "SkipAppleUsbRepair", "SkipBrightness", "RequireConfirmedXdr", "RecoverXdrNativeHdr", "AutomaticProgress"
    foreach ($name in $names) { Set-Variable -Name $name -Value ("-$name" -in $Arguments) }
    $LogPath = if ("-LogPath" -in $Arguments) { $Arguments[[Array]::IndexOf($Arguments, "-LogPath") + 1].Trim('"') } else { "$reportsRoot\manual.log" }
    $TaskStartedAt = if ("-TaskStartedAt" -in $Arguments) { $Arguments[[Array]::IndexOf($Arguments, "-TaskStartedAt") + 1] } else { "" }
    if (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") { return 8 }
    $recordRepairProgress = $Apply
    $stageTimings = New-Object System.Collections.Generic.List[object]
    $overallStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $script:displayChanged = $false
    $script:pausedServices = @()
    $script:trayOwnsServices = $false
    $script:panelBefore = $null
    $script:unrestoredBackup = ""
    $script:repairWatch = if ($Apply) { New-RepairWatch }
    if ($script:recordProgress) { Initialize-StudioDisplayRepairStatus -LogPath $LogPath -Mode $(if ($AutomaticProgress) { "Automatic" } else { "Manual" }) -ResumeExisting }
    $pc.Mutexes += "StudioDisplayXdrTargetRefresh"
    try {
        if ($Apply) {
            try { Set-StudioDisplayRepairRun -Root $scriptRoot -New -Change @{ LogPath = $LogPath } }
            catch { Write-RepairLog "The repair record could not be created: $($_.Exception.Message)" }
        }
        if ($pc.RepairCrash) { return 1 }
        $script:workerOutcome = Invoke-IntegratedRepair
        Complete-IntegratedRepair -Outcome $script:workerOutcome
        return $script:workerOutcome.ExitCode
    }
    finally { $pc.Mutexes = @($pc.Mutexes | Where-Object { $_ -ne "StudioDisplayXdrTargetRefresh" }) }
}

# --- helpers
# The real processes of a test. If it ends early, they must not go on without their files.
$startedPrograms = New-Object System.Collections.Generic.List[System.Diagnostics.Process]
function Remove-Fixture {
    # Ends what is still running, closes the registry of the test and deletes its folder. A virus scanner, or a program that
    # has just ended, can hold a file for a moment.
    foreach ($program in $startedPrograms) {
        if (-not $program.HasExited) { $program.Kill() }
        $program.WaitForExit()
    }
    $testHive.Dispose()
    for ($attempt = 1; [IO.Directory]::Exists($fixture); $attempt++) {
        try { [IO.Directory]::Delete($fixture, $true) }
        catch { if ($attempt -eq 50) { throw } else { [Threading.Thread]::Sleep(100) } }
    }
}
$monitorKeyPath = "Enum\DISPLAY\MS_0001\4&1A2B3C4D&0&UID69\Device Parameters"
function Reset-Fixture {
    Get-ChildItem -LiteralPath $fixture -File | Where-Object { $_.Extension -in ".json", ".xml" } | Remove-Item -Force
    Get-ChildItem -LiteralPath $reportsRoot | Remove-Item -Force
    if ([IO.Directory]::Exists("$fixture\backups")) { [IO.Directory]::Delete("$fixture\backups", $true) }
    $testHive.DeleteSubKeyTree("Enum", $false)
    $key = $testHive.CreateSubKey($monitorKeyPath)
    $edid = [byte[]](0..511 | ForEach-Object { $_ % 251 })
    $key.SetValue("EDID", $edid, "Binary")
    $key.SetValue("EDID_STUDIO_TOOLS_BACKUP", [byte[]]$edid[0..255], "Binary")
    $override = $key.CreateSubKey("EDID_OVERRIDE")
    foreach ($block in 0..3) { $override.SetValue("$block", [byte[]]$edid[($block * 128)..($block * 128 + 127)], "Binary") }
    $override.Dispose()
    $key.Dispose()
}
function Get-MonitorOverride {
    $key = $testHive.OpenSubKey("$monitorKeyPath\EDID_OVERRIDE")
    if (-not $key) { return "removed" }
    try { "$($key.ValueCount) blocks" } finally { $key.Dispose() }
}
function Get-BackupState {
    @(Get-ChildItem -LiteralPath "$fixture\backups\XdrFallbackMonitor" -Filter "*.json" -ErrorAction SilentlyContinue |
        Sort-Object Name | ForEach-Object { (Read-StudioDisplayStateFile -Path $_.FullName).State }) -join ","
}

function Start-Case {
    param([hashtable]$With = @{}, [switch]$Request)
    Reset-Fixture
    New-TestPc -Change $With
    if ($Request) { Save-StudioDisplayNativeHdrRequest -Root $fixture -Reason "reconnect" }
}
$results = New-Object System.Collections.Generic.List[object]
function Assert-Value {
    param([string]$Name, [hashtable]$Expected, [hashtable]$Actual = $last)
    $wrong = foreach ($key in $Expected.Keys) {
        if (-not $Actual.ContainsKey($key)) { throw "Unknown value $key" }
        if ("$($Actual[$key])" -ne "$($Expected[$key])") { "$key is '$($Actual[$key])', expected '$($Expected[$key])'" }
    }
    $results.Add([pscustomobject]@{ Name = $Name; Ok = -not $wrong; Detail = $wrong -join "; " })
}

$hdrClosed = @{ HdrSupported = $false; HdrActive = $false }
$native = @{ Monitor = "APPAE3A"; HdrSupported = $true; HdrActive = $true }
$noFiveK = @{ FiveK60Listed = $false; Mode = "2560x1440@60"; HdrSupported = $false; HdrActive = $false }
$prepared = "brightness services paused, monitor restart, monitor removal"
