[CmdletBinding()]
param([string]$SourceRoot, [ValidateSet("", "Program", "Hdr", "Outage", "Other", "Stage", "StopHdr", "StopVideo", "Cable", "Dark", "Leftover")][string]$Part)

# Checks what the automatic repair does in each situation, and that it does nothing where it cannot help. The repair
# code under test is the project's own; Windows, the XDR and the clock are simulated, so nothing on this PC changes.
# Its parts run at the same time.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
if (-not $Part) {
    $jobs = foreach ($name in "Program", "Hdr", "Outage", "Other", "Stage", "StopHdr", "StopVideo", "Cable", "Dark", "Leftover") {
        Start-Job -Name $name -ArgumentList $PSCommandPath, $SourceRoot, $name -ScriptBlock { & $args[0] -SourceRoot $args[1] -Part $args[2] }
    }
    $results = @($jobs | Wait-Job | Receive-Job)
    $results | Format-Table -Property Name, Ok, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Output
    "Seconds: $(($jobs | ForEach-Object { "$($_.Name) $([int]($_.PSEndTime - $_.PSBeginTime).TotalSeconds)" }) -join ', ')"
    $jobs | Remove-Job
    $failed = @($results | Where-Object { -not $_.Ok }).Count
    "$($results.Count - $failed) of $($results.Count) checks passed."
    if ($failed) { exit 1 }
    return
}
[Threading.Thread]::CurrentThread.CurrentCulture = "tr-TR" # Here, "I" matches [A-Z] only with regard to case.
$powershellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
. (Join-Path $PSScriptRoot "StudioDisplayTestRepair.ps1") -SourceRoot $SourceRoot

# Runs the automatic repair as the scheduled task does, or the repair itself with -Manual. Only -Progress records the
# progress file, whose many versions would take half of the time of this test.
function Invoke-Repair {
    param([string[]]$Manual, [switch]$Progress)

    function Write-Host {}
    $script:recordProgress = $Progress
    $script:studioRepairStatus = $null
    $ErrorActionPreference = "Continue" # as in the scripts
    $pc.Actions.Clear()
    $pc.Workers = @{ SystemBrightnessMirror = $true; BrightnessKeyBridge = $true }
    $startedAt = $pc.Now
    if ($Manual) {
        $null = Invoke-TestWorker -Arguments (@("-Apply") + $Manual)
        $outcome = $script:workerOutcome
        $logPath = "$reportsRoot\manual.log"
    }
    else {
        $Reason = "test"
        $logPath = "$reportsRoot\StudioDisplayAutoIntegratedRepair-$($pc.Now.ToString('yyyyMMdd-HHmmss')).log"
        if ($Progress) { Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Automatic }
        $outcome = Invoke-AutoRepair
    }
    $run = Get-StudioDisplayRepairRun -Root $fixture
    $failure = Read-StudioDisplayStateFile -Path "$fixture\StudioDisplayLastFailureState.json"
    $script:last = @{
        Outcome = "$($outcome.ExitCode) $($outcome.Reason)"
        Detail = $outcome.Detail
        Actions = $pc.Actions -join ", "
        Seconds = [int]($pc.Now - $startedAt).TotalSeconds - [int]$pc.SleptSeconds
        Log = if ([IO.File]::Exists($logPath)) { [IO.File]::ReadAllText($logPath) } else { "" }
        Run = "$($run.State) $($run.ExitCode) $($run.Reason)"
        Disruptive = $run.Disruptive
        Request = [bool](Get-StudioDisplayNativeHdrRequest -Root $fixture)
        Failure = $failure.Classification
        FailedAt = $failure.UpdatedAt
        Hold = [bool](Get-StudioDisplayRestartHold -Root $fixture)
        KnownGood = [IO.File]::Exists("$fixture\StudioDisplayKnownGoodState.json")
        Services = Test-StudioDisplayWorker -Name "SystemBrightnessMirror", "BrightnessKeyBridge"
        Hdr = $pc.HdrActive
        Mode = $pc.Mode
        Override = Get-MonitorOverride
        Backup = Get-BackupState
        RouterRestarts = $pc.RouterRestarts
        Rounds = $run.Rounds; NoPanel = $run.NoPanel; BackupWritten = $run.BackupWritten; RestorePending = $run.RestorePending
        PanelBefore = "$($run.PanelBefore.Plan) $($run.PanelBefore.Level) $($run.PanelBefore.Own)".Trim()
        Progress = Read-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension($logPath, ".progress.json"))
    }
    if ($last.Seconds -gt 900) { throw "The repair took longer than the scheduled task may run: $($last.Seconds) s" }
}
function Connect-Display {
    # Unplugs the XDR and connects it again, as the tray records it.
    Step-TestPc -Seconds 60
    Write-StudioDisplayStateFile -Path "$fixture\StudioDisplayPhysicalReenumerationState.json" -State ([ordered]@{
        Version = 2; UpdatedAt = $pc.Now.ToString("o"); Event = "Reconnected"
    })
    Step-TestPc -Seconds 1
}
function Restart-Windows {
    param([switch]$FastStartup)
    Step-TestPc -Seconds 60
    $pc.StartTime = $pc.Now
    if (-not $FastStartup) { $pc.BootTime = $pc.Now }
    Step-TestPc -Seconds 60
}

# --- the scripts as programs, their files and their texts
function Test-Program {
    New-TestPc # Its clock dates the files that are written here.
    # --- the scripts themselves, each in its own folder and process with a display that always
    # answers the same. They run while the checks below run
    $display = @'
$ErrorActionPreference = "Stop"
$hdrFile = Join-Path $PSScriptRoot "hdr-off"
function Get-StudioDisplayConnectionSnapshot {
    [pscustomobject]@{
        Known = $true; StudioActive = $true; StudioAvailable = $true; ExternalOnly = -not [IO.File]::Exists((Join-Path $PSScriptRoot "both-lit")); CanSwitch = $true
        StudioTargetKey = "00000000:00000001:1"; StudioSourceName = "\\.\DISPLAY1"; StudioMonitorDevicePath = "test"
    }
}
function Get-StudioDisplayModeState {
    param($Connection)
    $listed = -not [IO.File]::Exists((Join-Path $PSScriptRoot "no-5k60"))
    [pscustomobject]@{ Known = $true; HasCurrent5K = $listed; HasCurrent5K60OrHigher = $listed; Has5K60Enumerated = $listed; Summary = "test mode" }
}
function Get-StudioDisplayColorState {
    param($Connection)
    [pscustomobject]@{ Known = $true; HdrSupported = $true; HdrUnsupported = $false; HdrActive = -not [IO.File]::Exists($hdrFile); Summary = "test colour" }
}
function Get-StudioDisplayBrightnessPercent { 50 }
function Get-StudioDisplayMonitorIdentity { param($Connection) [pscustomobject]@{ InstanceId = "test"; Known = $true; IsFallback = $false; NeedsDriver = $false; Summary = "test" } }
function Get-StudioDisplayRuntimeState {
    $mode = Get-StudioDisplayModeState
    $color = Get-StudioDisplayColorState
    [pscustomobject]@{
        Ready = $mode.HasCurrent5K -and $color.HdrActive; Connection = Get-StudioDisplayConnectionSnapshot; ExternalOnly = (Get-StudioDisplayConnectionSnapshot).ExternalOnly; ModeKnown = $true; Current5K = $mode.HasCurrent5K
        FiveK60Enumerated = $mode.Has5K60Enumerated; HdrKnown = $true; HdrSupported = $true; HdrUnsupported = $false; HdrActive = $color.HdrActive
        BrightnessOk = $true; BrightnessPercent = 50; Detail = "test"
    }
}
if ([IO.File]::Exists((Join-Path $PSScriptRoot "no-answer"))) {
    # Unlike a throw, such an error ends only its own statement, and the scripts go on.
    function Get-StudioDisplayRuntimeState { [int]::Parse("no answer") }
}
'@
    $mutexName = "StudioDisplayRepairFlowTest-" + [Guid]::NewGuid().ToString("N")
    $programs = @(
        @{ Name = "ready"; Script = "Invoke-StudioDisplayAutoRepair.ps1"; Files = @() }
        @{ Name = "hdr-off"; Script = "Invoke-StudioDisplayAutoRepair.ps1"; Files = @("hdr-off") }
        @{ Name = "no-answer"; Script = "Invoke-StudioDisplayAutoRepair.ps1"; Files = @("no-answer") }
        @{ Name = "validate"; Script = "Invoke-StudioDisplayAutoRepair.ps1"; Arguments = "-ValidateOnly"; Files = @("hdr-off") }
        @{ Name = "validate-no-answer"; Script = "Invoke-StudioDisplayAutoRepair.ps1"; Arguments = "-ValidateOnly"; Files = @("no-answer") }
        @{ Name = "dry-run"; Script = "Repair-StudioDisplayIntegrated.ps1"; Files = @("hdr-off") }
        @{ Name = "busy"; Script = "Repair-StudioDisplayIntegrated.ps1"; Arguments = "-Apply"; Files = @("hdr-off"); Mutex = "$mutexName-held" }
        @{ Name = "stopped"; Script = "Repair-StudioDisplayIntegrated.ps1"; Files = @("hdr-off") }
        @{ Name = "refresh"; Script = "Refresh-StudioDisplayXdrLink.ps1"; Files = @() }
        @{ Name = "refresh-no-rights"; Script = "Refresh-StudioDisplayXdrLink.ps1"; Files = @("no-5k60", "no-rights") }
        @{ Name = "check"; Script = "Test-StudioDisplayHotplugAutomation.ps1"; Files = @() }
        @{ Name = "check-bad"; Script = "Test-StudioDisplayHotplugAutomation.ps1"; Files = @("hdr-off", "no-tray") }
        @{ Name = "check-own"; Script = "Test-StudioDisplayHotplugAutomation.ps1"; Files = @("hdr-off", "no-workers", "both-lit") }
        @{ Name = "check-busy"; Script = "Test-StudioDisplayHotplugAutomation.ps1"; Files = @("repairing") }
    )
    $held = New-Object System.Threading.Mutex($true, "$mutexName-held")
    foreach ($program in $programs) {
        # A space in the path checks the quoting as well.
        $program.Folder = Join-Path $fixture "program $($program.Name)"
        [void][IO.Directory]::CreateDirectory($program.Folder)
        if ($program.Name -like "check*") { $program.Arguments = "-InstallRoot `"$($program.Folder)`" -ReportPath `"$($program.Folder)\check.json`"" }
        if ($program.Name -eq "stopped") {
            # The tray knows the log by its full name, whatever name the repair was given.
            $program.Arguments = "-Apply -LogPath `"$($program.Folder)\reports\..\reports\StudioDisplayStopped.log`""
            [void][IO.Directory]::CreateDirectory("$($program.Folder)\reports")
            Save-StudioDisplayRepairStop -Root $program.Folder -LogPath "$($program.Folder)\reports\StudioDisplayStopped.log"
        }
        foreach ($name in "Invoke-StudioDisplayAutoRepair.ps1", "Repair-StudioDisplayIntegrated.ps1", "Refresh-StudioDisplayXdrLink.ps1", "Test-StudioDisplayHotplugAutomation.ps1",
            "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplaySettings.ps1", "StudioDisplayRepairStatus.ps1", "StudioDisplayXdrNativeRecovery.ps1", "StudioDisplayXdrLinkCycle.ps1",
            "StudioDisplayXdrFallbackMonitor.ps1") {
            $text = [IO.File]::ReadAllText((Join-Path $SourceRoot $name))
            # Neither the running tray nor its workers may notice these repairs.
            $text = $text.Replace("StudioDisplayXdrTargetRefresh", $(if ($program.Mutex) { $program.Mutex } else { "$mutexName-$($program.Name)" }))
            if ($name -eq "StudioDisplayProcess.ps1") {
                $text += @'

function Test-IsAdministrator { -not [IO.File]::Exists((Join-Path $PSScriptRoot "no-rights")) }
function Test-StudioDisplayWorker { $false }
function Stop-StudioDisplayWorker { throw "The test must not stop a worker." }
function Start-StudioDisplayWorker { throw "The test must not start a worker." }
if ((Split-Path -Leaf $PSScriptRoot) -like "program check*") {
    function Test-StudioDisplayMutexHeld {
        param([string]$Name)
        if ($Name -like "StudioDisplayRepairFlowTest-*") { [IO.File]::Exists((Join-Path $PSScriptRoot "repairing")) } # the mutex of the repairs
        elseif ($Name -ne "StudioDisplayManager" -and [IO.File]::Exists((Join-Path $PSScriptRoot "no-workers"))) { $false }
        else { -not [IO.File]::Exists((Join-Path $PSScriptRoot "no-tray")) }
    }
    function Get-ScheduledTask {
        param($TaskPath, $TaskName, $ErrorAction)
        [pscustomobject]@{
            State = if (Test-StudioDisplayMutexHeld) { "Ready" } else { "Disabled" }
            Principal = [pscustomobject]@{ RunLevel = "Highest" }; Settings = [pscustomobject]@{ ExecutionTimeLimit = "PT15M" }
            Actions = @([pscustomobject]@{ Arguments = "-NoProfile -File `"$PSScriptRoot\Invoke-StudioDisplayAutoRepair.ps1`"" })
        }
    }
}
'@
            }
            [IO.File]::WriteAllText((Join-Path $program.Folder $name), $text, (New-Object Text.UTF8Encoding($true)))
        }
        [IO.File]::WriteAllText((Join-Path $program.Folder "StudioDisplayHid.ps1"), $display)
        [IO.File]::WriteAllText((Join-Path $program.Folder "Set-StudioDisplayHdrState.ps1"),
            'param([switch]$Enable, [switch]$RequireStudioDisplayOnly) [IO.File]::Delete((Join-Path $PSScriptRoot "hdr-off")); "HDR set: $Enable $RequireStudioDisplayOnly"; exit 0')
        [IO.File]::WriteAllText((Join-Path $program.Folder "Repair-StudioDisplayExternalMode.ps1"), '"mode repair: $args"; exit 0')
        foreach ($name in $program.Files) { [IO.File]::WriteAllText((Join-Path $program.Folder $name), "") }
        if ($program.Name -eq "check-own") { [IO.File]::WriteAllText((Join-Path $program.Folder "StudioDisplaySettings.json"), '{ "HdrOffByUser": true, "BrightnessKeys": false, "ScreenshotGuard": false, "AutoRepair": false, "LitDisplays": "Both" }') }
        $program.Process = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -ArgumentList @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$(Join-Path $program.Folder $program.Script)`"", $program.Arguments | Where-Object { $_ })
        $null = $program.Process.Handle
        $startedPrograms.Add($program.Process)
    }

    # --- state files and logs
    New-TestPc
    $file = "$fixture\state.json"
    $broken = foreach ($content in "", ([string][char]0 * 64), '{"Version":1,"Sta', "[1,2]") {
        [IO.File]::WriteAllText($file, $content)
        $null -ne (Read-StudioDisplayStateFile -Path $file)
    }
    [IO.File]::Delete($file)
    Assert-Value "A missing or damaged state file reads as nothing" @{ Read = "False" } @{ Read = (@($broken) + ($null -ne (Read-StudioDisplayStateFile -Path $file)) | Select-Object -Unique) -join "," }

    $stream = $null
    Write-StudioDisplayStateFile -Path $file -State @{ Text = "first" }
    try {
        $stream = New-Object IO.FileStream($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]"ReadWrite, Delete")
        Write-StudioDisplayStateFile -Path $file -State ([ordered]@{ Text = "修复完成"; Time = $pc.Now.ToString("o") })
    }
    finally { if ($stream) { $stream.Dispose() } }
    $state = Read-StudioDisplayStateFile -Path $file
    Assert-Value "A state file is replaced as a whole and stays readable in every code page" @{ Text = "修复完成"; Time = $pc.Now; Ascii = $true; Files = 1 } @{
        Text = $state.Text; Time = Get-StudioDisplayStateTime -State $state -Name Time
        Ascii = -not ([IO.File]::ReadAllBytes($file) -gt 127); Files = @(Get-ChildItem -LiteralPath $fixture -Filter "state.json*").Count
    }
    [IO.File]::Delete($file)

    $log = "$fixture\test.log"
    foreach ($line in 1..30) { Add-StudioDisplayLogLine -Path $log -Line "第 $line 行" -MaximumBytes 100 }
    $kept = @(Get-Content -LiteralPath "$log.old") + @(Get-Content -LiteralPath $log)
    for ($attempt = 1; $true; $attempt++) {
        # A virus scanner can still have the new file open.
        try { $stream = [IO.File]::Open($log, "Open", "Read", "None"); break }
        catch { if ($attempt -eq 40) { throw } else { [Threading.Thread]::Sleep(50) } }
    }
    try { Add-StudioDisplayLogLine -Path $log -Line "while the log is locked" }
    finally { $stream.Dispose() }
    [IO.File]::Create("$fixture\empty.log").Dispose()
    Add-StudioDisplayLogLine -Path "$fixture\empty.log" -Line "第一行"
    Assert-Value "A log goes on in a new file, keeps one old one and never stops its writer" @{ Last = "第 30 行"; Files = 2; Gap = $false; Mark = "EF-BB-BF" } @{
        Mark = [BitConverter]::ToString([IO.File]::ReadAllBytes("$fixture\empty.log"), 0, 3)
        Last = $kept[-1]; Files = @(Get-ChildItem -LiteralPath $fixture -Filter "test.log*").Count
        Gap = ($kept -join "") -ne (((30 - $kept.Count + 1)..30 | ForEach-Object { "第 $_ 行" }) -join "")
    }
    Get-ChildItem -LiteralPath $fixture -Filter "test.log*" | Remove-Item

    foreach ($number in 1..60) {
        $name = "StudioDisplayAutoIntegratedRepair-20261201-{0:000000}" -f $number
        [IO.File]::WriteAllText("$reportsRoot\$name.log", "")
        [IO.File]::WriteAllText("$reportsRoot\$name.timings.json", "")
    }
    [IO.File]::WriteAllText("$reportsRoot\StudioDisplayAutoRepairTask.log", "")
    Write-StudioDisplayStateFile -Path "$fixture\StudioDisplayKnownGoodState.json" -State @{ RepairLog = "$reportsRoot\StudioDisplayAutoIntegratedRepair-20261201-000003.log" }
    Remove-StudioDisplayOldReport -Root $fixture
    $left = @(Get-ChildItem -LiteralPath $reportsRoot).Name
    Assert-Value "The newest 50 reports stay, and so does the one of the last good repair" @{ Logs = 51; Files = 103; Good = $true; Oldest = $false } @{
        Logs = @($left -like "StudioDisplayAutoIntegratedRepair-*.log").Count; Files = $left.Count
        Good = "StudioDisplayAutoIntegratedRepair-20261201-000003.timings.json" -in $left; Oldest = "StudioDisplayAutoIntegratedRepair-20261201-000010.log" -in $left
    }

    # --- the driver of the generic monitor
    . ([scriptblock]::Create((Get-FunctionSource -Path "$SourceRoot\Install-StudioDisplayBootCampStyleMonitorDriver.ps1" -Name "Split-EdidBlocks", "Format-InfBinaryBytes", "New-MonitorInfContent", "Invoke-MonitorDriverInstall") -join "`n"))
    Start-Case
    $versions = foreach ($time in "2026-12-30T00:00:01", "2026-12-30T00:00:04", "2026-12-30T23:59:59") {
        $pc.Now = [DateTime]$time
        if ((New-MonitorInfContent -Edid ([byte[]]::new(512)) -HardwareId 'MONITOR\MS_0001') -match 'DriverVer=12/30/2026,0\.1\.3\.(\d+)\r?\n') { [int]$Matches[1] }
    }
    Assert-Value "Every driver package is newer than the one before, also on the same day" @{ Count = 3; Rising = $true; Allowed = $true } @{
        Count = @($versions).Count; Rising = $versions[0] -lt $versions[1] -and $versions[1] -lt $versions[2]; Allowed = $versions[2] -le 65535
    }

    $installed = foreach ($code in 0, 259, 3010, 5) {
        & {
            $repairScript = "$fixture\none"
            function Write-InstallLog {}
            function pnputil.exe { $global:LASTEXITCODE = if ($args[0] -eq "/add-driver") { $code } else { 0 } }
            try { Invoke-MonitorDriverInstall -InfPath "test.inf"; "$code ok" } catch { "$code failed" }
        }
    }
    Assert-Value "A driver package that Windows has already, or finishes with a restart, is no failure in any language of Windows" @{ Result = "0 ok, 259 ok, 3010 ok, 5 failed" } @{ Result = $installed -join ", " }

    # --- the simple mode that the progress window offers while it repairs 5K60
    $window = "$SourceRoot\Show-StudioDisplayRepairProgress.ps1"
    # The window remembers the choice in the settings of the tray, or in a file of its own if it is an older one.
    $source = @(Get-FunctionSource -Path $window)
    $older = [bool]($source -match '^function Write-FastFallbackState\b')
    . ([scriptblock]::Create(($source -match '^function (Start-FastVisibleFallback|Write-FastFallbackState|Save-FastFallback)\b') -join "`n"))
    $tick = [System.Management.Automation.Language.Parser]::ParseFile($window, [ref]$null, [ref]$null).Find({
        param($node) $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and "$($node.Expression).$($node.Member)" -eq '$timer.Add_Tick' }, $true)
    $tick = [scriptblock]::Create($tick.Arguments[0].ScriptBlock.EndBlock.Extent.Text)
    function Play-RepairAudioFeedback {}
    function Stop-StudioDisplayProcessTree { $true }
    function Start-StudioDisplayScript {
        param([string]$Path, [string[]]$Arguments)
        $switches.Add("$Arguments")
        # The real switch ends with 4 while Windows shows no XDR.
        [pscustomobject]@{ HasExited = $true; ExitCode = if ((Get-StudioDisplayConnectionSnapshot).CanSwitch) { 0 } else { 4 } }
    }
    $RecoverXdrNativeHdr = $false
    $Reason = "test"
    $fastFallbackStateFile = "$fixture\StudioDisplayFastVisibleFallbackState.json"
    [IO.File]::WriteAllText($externalModeRepairScript, "")
    foreach ($seconds in 0, 20, 300) {
        Start-Case -With @{ Link = $seconds -eq 0 }
        $null = Add-TestEvent -InSeconds $seconds -Action { $pc.Link = $true }
        $switches = New-Object System.Collections.Generic.List[string]
        $fallbackButton, $stageLabel, $hint, $progress, $closeButton = 1..5 | ForEach-Object { @{} }
        # The repair has ended, and with it the timer.
        $timer = [pscustomobject]@{ Runs = $false }
        $timer | Add-Member ScriptMethod Start { $this.Runs = $true }
        $timer | Add-Member ScriptMethod Stop { $this.Runs = $false }
        $script:fastFallbackRequested = $false
        $script:repairProcess = [pscustomobject]@{ HasExited = $true }
        $startedAt = $pc.Now
        Start-FastVisibleFallback
        for ($second = 1; $timer.Runs -and $second -le 120; $second++) { Step-TestPc -Seconds 1; & $tick }
        $status, $percent, $wait = if ($seconds -le 60) { "Completed", 100, $seconds } else { "Failed", 0, 60 }
        Assert-Value "Space waits up to a minute for the XDR and never switches the built-in panel ($seconds s)" @{ Status = $status; Percent = $percent; InTime = $true; Close = $true; Wrong = 0 } @{
            Status = if ($older) { (Read-StudioDisplayStateFile -Path $fastFallbackStateFile).Status } elseif ((Get-StudioDisplaySettings -Root $fixture).Accepted -eq "Fallback") { "Completed" } else { "Failed" }
            Percent = $progress.Value; Close = $closeButton.Enabled
            InTime = [Math]::Abs(($pc.Now - $startedAt).TotalSeconds - $wait) -le 3
            Wrong = @($switches | Where-Object { $_ -notmatch '-Topology External .*-AppleDisplayProfile StudioDisplayXDR ' }).Count
        }
    }

    # --- the results of the scripts started above
    $ran = @{}
    foreach ($program in $programs) {
        if (-not $program.Process.WaitForExit(60000)) { $program.Process.Kill(); throw "The script for '$($program.Name)' did not end." }
        $folder = $program.Folder
        $progress = Get-ChildItem -LiteralPath "$folder\reports" -Filter "*.progress.json" -ErrorAction SilentlyContinue | Select-Object -First 1
        $progress = if ($progress) { Read-StudioDisplayStateFile -Path $progress.FullName }
        $run = Get-StudioDisplayRepairRun -Root $folder
        $logs = @(Get-ChildItem -LiteralPath "$folder\reports" -Filter "*.log" -ErrorAction SilentlyContinue | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
        $ran[$program.Name] = @{
            Exit = $program.Process.ExitCode; Progress = "$($progress.Status) $($progress.Stage)"; Run = "$($run.State) $($run.ExitCode) $($run.Reason)"
            KnownGood = [IO.File]::Exists("$folder\StudioDisplayKnownGoodState.json"); HdrSet = [regex]::Matches($logs, "HDR set: True True").Count
            ModeRepair = $logs -match "mode repair: .*-RequireExternalOnly"
            Wrong = @((Read-StudioDisplayStateFile -Path "$folder\check.json").Checks | Where-Object { $_ -like "?异常?*" } | ForEach-Object { ($_ -split "[ ：]")[1] }) -join ","
            Checks = @((Read-StudioDisplayStateFile -Path "$folder\check.json").Checks | Where-Object { $_ }).Count
        }
    }
    $held.ReleaseMutex()
    $held.Dispose()
    Assert-Value "The automatic repair as a program: nothing to do" @{ Exit = 0; Progress = "Succeeded 当前显示状态正常"; Run = "Finished 0 AlreadyReady"; KnownGood = $true } $ran["ready"]
    Assert-Value "The automatic repair as a program: runs the repair and takes over its result" @{ Exit = 0; Progress = "Succeeded 修复完成"; Run = "Finished 0 Ready"; KnownGood = $true; HdrSet = 1 } $ran["hdr-off"]
    Assert-Value "The check without repair changes nothing" @{ Exit = 6; Progress = " "; Run = "  "; KnownGood = $false; HdrSet = 0 } $ran["validate"]
    Assert-Value "The automatic repair as a program ends when Windows does not tell the state" @{ Exit = 1; Progress = "Failed 修复未完成"; KnownGood = $false; HdrSet = 0 } $ran["no-answer"]
    Assert-Value "The check without repair ends then, too" @{ Exit = 1; Progress = " "; Run = "  "; KnownGood = $false } $ran["validate-no-answer"]
    Assert-Value "The repair as a program without -Apply changes nothing" @{ Exit = 3; Progress = " "; Run = "  "; HdrSet = 0 } $ran["dry-run"]
    Assert-Value "The repair as a program waits for no other repair" @{ Exit = 8; Progress = "Waiting 另一个修复正在进行"; Run = "  "; HdrSet = 0 } $ran["busy"]
    Assert-Value "The repair as a program ends when it is asked to" @{ Exit = 8; Progress = "Waiting 已经结束这次修复"; Run = "Finished 8 Cancelled"; HdrSet = 0 } $ran["stopped"]
    Assert-Value "The link refresh as a program restores the 5K mode" @{ Exit = 0; ModeRepair = $true } $ran["refresh"]
    Assert-Value "The link refresh as a program says that it needs administrator rights" @{ Exit = 3; ModeRepair = $false } $ran["refresh-no-rights"]

    Assert-Value "The check for this PC finds nothing wrong" @{ Exit = 0; Wrong = ""; Checks = 9; Run = "  " } $ran["check"]
    Assert-Value "The check for this PC names what is wrong and changes nothing" @{ Exit = 1; Wrong = "托盘控件,亮度控制,截图防过曝,自动修复任务,HDR"; HdrSet = 0; Run = "  " } $ran["check-bad"]

    Assert-Value "The check for this PC only tells what the user has switched off or wanted" @{ Exit = 0; Wrong = ""; Checks = 9; HdrSet = 0 } $ran["check-own"]
    Assert-Value "The check for this PC waits for the end of a repair" @{ Exit = 1; Checks = 0 } $ran["check-busy"]

    # --- a tool that is cut off, with real processes: the tool starts another program and then waits
    $tool = "$fixture\Tool that waits.ps1"
    $child = "$fixture\child.txt"
    [IO.File]::WriteAllText($tool, 'param([string]$Note) $ping = Start-Process ping.exe -ArgumentList "-n", "60", "127.0.0.1" -NoNewWindow -PassThru; [IO.File]::WriteAllText($Note, $ping.Id); Start-Sleep -Seconds 60')
    $cut = & {
        . ([scriptblock]::Create((@(
            Get-FunctionSource -Path "$SourceRoot\Repair-StudioDisplayIntegrated.ps1" -Name "ConvertTo-ToolArgument", "Invoke-Tool"
            Get-FunctionSource -Path "$SourceRoot\StudioDisplayProcess.ps1" -Name "Stop-StudioDisplayProcessTree"
        ) -join "`n")))
        function Start-Sleep { param([int]$Milliseconds) [Threading.Thread]::Sleep($Milliseconds) }
        function Write-RepairLog {}
        function Add-RepairStageTiming { $script:cutFiles = (Get-Variable -Name capturePath -Scope 1).Value }
        function Invoke-StudioDisplayRepairCheckpoint { if ([IO.File]::Exists($child)) { throw [StudioDisplayRepairStop]::new("Cancelled", "test") } }
        $script:repairWatch = New-RepairWatch
        try { $null = Invoke-Tool -Label "tool" -Script $tool -Arguments "-Note", $child -TimeoutSeconds 40; "went on" }
        catch { "$($_.Exception.GetType().Name) $($_.Exception.Reason)" }
    }
    $left = Get-Process -Id ([int][IO.File]::ReadAllText($child)) -ErrorAction SilentlyContinue
    if ($left) { Stop-Process -Id $left.Id -Force }
    Assert-Value "A stop ends the tool that runs, with everything that it has started" @{ Ended = "StudioDisplayRepairStop Cancelled"; Left = $false; Files = 0; CutOff = $true } @{
        Ended = $cut -join ", "; Left = [bool]$left; Files = @(Get-ChildItem -Path "$script:cutFiles.*").Count; CutOff = $script:repairWatch.CutOff
    }

    # --- the time limit of a tool, with real processes. The clock jumps by an hour while the first one runs, as it does when
    # the PC sleeps. The second one takes too long.
    $short = "$fixture\Tool that ends.ps1"
    [IO.File]::WriteAllText($short, 'Start-Sleep -Seconds 2; exit 3')
    $limited = & {
        . ([scriptblock]::Create((@(
            Get-FunctionSource -Path "$SourceRoot\Repair-StudioDisplayIntegrated.ps1" -Name "ConvertTo-ToolArgument", "Invoke-Tool"
            Get-FunctionSource -Path "$SourceRoot\StudioDisplayProcess.ps1" -Name "Stop-StudioDisplayProcessTree"
        ) -join "`n")))
        function Start-Sleep { param([int]$Milliseconds) [Threading.Thread]::Sleep($Milliseconds) }
        function Write-RepairLog {}
        function Add-RepairStageTiming {}
        function Invoke-StudioDisplayRepairCheckpoint {}
        function Invoke-StudioDisplayXdrCyclePnp { param([string]$Action, [string]$InstanceId, [scriptblock]$Log) $clock.Done += " $Action"; 0 }
        function Get-Date { $clock.Looks++; [DateTime]::Now.AddHours([int]($clock.Sleeps -and $clock.Looks -ge 5)) }
        foreach ($case in @{ Script = $short; Limit = 100; Sleeps = $true }, @{ Script = $tool; Arguments = "-Note", $child; Limit = 2 }) {
            $clock = @{ Looks = 0; Done = ""; Sleeps = $false }
            $script:repairWatch = New-RepairWatch
            $clock.Looks = 0
            $clock.Sleeps = $case.Sleeps
            $result = Invoke-Tool -Label "tool" -Script $case.Script -Arguments $case.Arguments -TimeoutSeconds $case.Limit
            "$($result.ExitCode)$($clock.Done)"
        }
    }
    Assert-Value "Time that the PC sleeps does not count for a tool, and after one that took too long Windows looks for devices again" @{ Ended = "3, 124 scan-devices" } @{ Ended = $limited -join ", " }

    # --- the source: after some dozens of calls, Windows PowerShell 5.1 takes an error without a type to the wrong one of
    # two typed catch clauses that stand before a general one
    $confused = foreach ($file in Get-ChildItem -LiteralPath $SourceRoot -Filter "*.ps1") {
        [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null).FindAll({
            param($node) $node -is [System.Management.Automation.Language.TryStatementAst] -and $node.CatchClauses.Count -gt 2 -and $node.CatchClauses[-1].IsCatchAll }, $true) |
            ForEach-Object { "$($file.Name):$($_.Extent.StartLineNumber)" }
    }
    Assert-Value "No general catch follows two typed ones, which Windows PowerShell confuses" @{ Confused = "" } @{ Confused = $confused -join ", " }
    # The form of the serial number that the display has at its USB port. The only one here is an invented one.
    $public = @(Get-ChildItem -LiteralPath $SourceRoot -File) + @(foreach ($folder in "docs", "design") { if (Test-Path -LiteralPath "$SourceRoot\$folder") { Get-ChildItem -LiteralPath "$SourceRoot\$folder" -Recurse -File } })
    $serials = foreach ($file in $public | Where-Object { $_.Extension -in ".ps1", ".json", ".md", ".bat", ".xaml", ".cs", ".html", ".js", ".css", ".svg", ".txt", ".pl" }) {
        [regex]::Matches([IO.File]::ReadAllText($file.FullName), '(?<![0-9A-Fa-f])0000[0-9A-Fa-f]{4}-[0-9A-Fa-f]{16}(?![0-9A-Fa-f])') | Where-Object { $_.Value -ne "00001234-0123456789ABCDEF" } | ForEach-Object { $file.Name }
    }
    Assert-Value "No file names a real display by its serial number" @{ Named = "" } @{ Named = @($serials | Sort-Object -Unique) -join ", " }

    # --- texts
    $sources = "Invoke-StudioDisplayAutoRepair.ps1", "Repair-StudioDisplayIntegrated.ps1", "StudioDisplayXdrNativeRecovery.ps1", "StudioDisplayRepairStatus.ps1" |
        ForEach-Object { [IO.File]::ReadAllText((Join-Path $SourceRoot $_)) }
    $reasons = [regex]::Matches($sources -join "`n", '(?:Reason = |AutoRepairOutcome \d |\{ \d, )["''](\w+)["'']') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    $unknownText = (Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ ExitCode = 9; Reason = "?"; Detail = "" })).Stage
    # The simulated PC replaces the first of these functions, so here it runs itself, but without a device.
    $refused = & {
        . ([scriptblock]::Create((Get-FunctionSource -Path "$SourceRoot\StudioDisplayXdrFallbackMonitor.ps1" -Name "Open-XdrFallbackParameters")))
        foreach ($call in { Open-XdrFallbackParameters "DISPLAY\MS_0001\TEST&UID1" $false }, { Invoke-XdrFallbackPnp "/restart-device" "DISPLAY\MS_0001\TEST&UID1" },
            { Invoke-XdrFallbackPnp "/scan-devices" "USB4\TEST&UID1;x" }) {
            try { & $call; $false } catch { "$($_.Exception.Message)" -match "^(Expected the verified|Invalid target)" }
        }
    }
    Assert-Value "The name of the generic monitor is valid in every regional format" @{ Refused = "False, False, True" } @{ Refused = $refused -join ", " }

    # --- pnputil: a program of the same name says what it was given, and ends, fails or hangs as it is told
    $windows = $env:WINDIR
    $fake = "$fixture\windows\System32\pnputil.exe"
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $fake))
    Add-Type -OutputType ConsoleApplication -OutputAssembly $fake -TypeDefinition @"
public static class FakePnpUtil {
    public static int Main(string[] words) {
        System.Console.WriteLine(string.Join("|", words));
        System.Console.Error.WriteLine("an error");
        if (System.Array.IndexOf(words, "hang") >= 0) System.Threading.Thread.Sleep(60000);
        return System.Array.IndexOf(words, "fail") >= 0 ? 5 : 0;
    }
}
"@
    $ended = & {
        . ([scriptblock]::Create((Get-FunctionSource -Path "$SourceRoot\StudioDisplayHid.ps1" -Name "Invoke-StudioDisplayPnpUtil")))
        function Get-Date { $clock.Now = $clock.Now.AddSeconds($(if ($clock.Sleeps -and $clock.Looks -eq 1) { 3600 } else { 1 })); $clock.Looks++; $clock.Now }
        $env:WINDIR = "$fixture\windows"
        try {
            foreach ($case in @{ Text = '/scan-devices /instanceid "A B"' }, @{ Text = "fail" }, @{ Text = "hang" }, @{ Text = "hang"; Sleeps = $true }) {
                $clock = @{ Now = [DateTime]"2026-12-30"; Looks = 0; Sleeps = $case.Sleeps }
                $calls = @{ Count = 0 }
                $result = Invoke-StudioDisplayPnpUtil -Arguments $case.Text -EachSecond { $calls.Count++; "noise" } -TimeoutSeconds 2
                "$($result.ExitCode) $($result.Output -join ' + ') $(if ($case.Text -eq 'hang') { $calls.Count })".Trim()
            }
        }
        finally { $env:WINDIR = $windows }
    }
    foreach ($attempt in 1..40) {
        # Windows refuses this while one of them still runs. A virus scanner can hold the file for a moment.
        try { [IO.File]::Delete($fake); break } catch { [Threading.Thread]::Sleep(50) }
    }
    Assert-Value "A device operation says how it ended, and one that hangs is ended; time that the PC slept does not count" @{
        Ended = "0 /scan-devices|/instanceid|A B + an error; 5 fail + an error; 1460 hang + an error 3; 1460 hang + an error 4"; Left = $false
    } @{ Ended = $ended -join "; "; Left = [IO.File]::Exists($fake) }

    $untold = @($reasons | Where-Object { $_ -ne "Error" -and (Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ ExitCode = 9; Reason = $_; Detail = "" })).Stage -eq $unknownText })
    Assert-Value "Every result has a text of its own" @{ Enough = $true; Untold = "" } @{ Enough = @($reasons).Count -ge 13; Untold = $untold -join "," }
}

# --- HDR
function Test-Hdr {
    # --- nothing to do, or nothing that can be done
    Start-Case
    Invoke-Repair
    Assert-Value "A display that works is left alone" @{ Outcome = "0 AlreadyReady"; Actions = ""; KnownGood = $true; Run = "Finished 0 AlreadyReady" }

    Start-Case -With $hdrClosed
    Invoke-Repair
    Assert-Value "Without a new connection, missing HDR support starts no repair" @{ Outcome = "3 Hdr"; Actions = ""; Failure = ""; Services = $true }

    Start-Case -With (@{ LidOpen = $true; Desktop = "Extended" } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "An extended desktop is left alone and the request stays" @{ Outcome = "8 LayoutChanged"; Actions = ""; Request = $true; Failure = "" }

    foreach ($unknown in "ModeKnown", "ColorKnown", "LayoutKnown") {
        Start-Case -With (@{ $unknown = $false } + $hdrClosed) -Request
        Invoke-Repair
        $reason = if ($unknown -eq "LayoutKnown") { "LayoutChanged" } else { "ProbeUnreadable" }
        Assert-Value "Without an answer from Windows ($unknown) nothing is changed" @{ Outcome = "8 $reason"; Actions = ""; Request = $true; Failure = "" }
    }

    Start-Case -With @{ ModeKnown = $false; BrightnessReadable = $false }
    $null = Add-TestEvent -InSeconds 3 -Action { $pc.ModeKnown = $true; $pc.BrightnessReadable = $true }
    Invoke-Repair
    Assert-Value "A late answer from Windows is waited for" @{ Outcome = "0 AlreadyReady"; Actions = "" }

    Start-Case -With (@{ Mutexes = @("StudioDisplayManager", "StudioDisplayXdrTargetRefresh") } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "A second repair does not start next to a running one" @{ Outcome = "8 Busy"; Actions = ""; Request = $true; Run = "  " }

    # --- HDR
    Start-Case -With @{ HdrActive = $false }
    Invoke-Repair
    Assert-Value "HDR that is only switched off is switched on, nothing else" @{ Outcome = "0 Ready"; Actions = "HDR on"; Services = $true; Disruptive = $false }

    Start-Case -With @{ HdrActive = $false; HdrSwitchWorks = $false }
    Invoke-Repair
    Assert-Value "HDR that Windows refuses is reported" @{ Outcome = "3 Hdr"; Actions = "HDR on"; Failure = "Hdr" }

    Start-Case -With (@{ AfterRouterRestart = @($native) } + $hdrClosed) -Request
    Invoke-Repair -Progress
    Assert-Value "HDR comes back with the restart of the router, lid closed" @{
        Outcome = "0 Ready"; Actions = "$prepared, monitor restart, router restart"; Hdr = $true; Mode = "5120x2880@60"
        Request = $false; KnownGood = $true; Failure = ""; Backup = "Completed"; Run = "Finished 0 Ready"
    }
    Assert-Value "The recovery takes less than a minute and its progress ends at 97 percent" @{ InTime = $true; Percent = 97 } @{ InTime = $last.Seconds -lt 60; Percent = $script:studioRepairStatus.Percent }

    Start-Case -With (@{ AfterRouterRestart = @(@{ Monitor = "APPAE3A"; HdrSupported = $true; Mode = "2560x1440@60" }) } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "A low mode after the recovery is corrected before HDR is switched on" @{ Outcome = "0 Ready"; Mode = "5120x2880@60"; Hdr = $true; Ending = $true } (
        $last + @{ Ending = $last.Actions.EndsWith("router restart, external desktop, HDR on") })

    Start-Case -With $hdrClosed -Request
    Restart-Windows -FastStartup
    Invoke-Repair
    Assert-Value "A request ends when Windows is switched off" @{ Outcome = "3 Hdr"; Actions = "" }

    Start-Case -With (@{ LidOpen = $true; AfterRouterRestart = @(@{}, $native) } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "The second round also extends the desktop to an open built-in panel" @{
        Outcome = "0 Ready"; Actions = "$prepared, monitor restart, router restart, extended desktop, monitor restart, router restart"
    }

    Start-Case -With (@{ AfterRouterRestart = @(@{}, $native) } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "With the lid closed the second round goes on without the panel" @{
        Outcome = "0 Ready"; Actions = "$prepared, monitor restart, router restart, monitor restart, router restart"
    }

    Start-Case -With $hdrClosed -Request
    Invoke-Repair
    Assert-Value "Without success the monitor settings are put back" @{
        Outcome = "3 Hdr"; RouterRestarts = 2; Backup = "Restored"; Override = "4 blocks"; Mode = "5120x2880@60"
        Request = $false; Failure = "Hdr"; Hold = $false; KnownGood = $false
    }
    Step-TestPc -Seconds 600
    Invoke-Repair
    Assert-Value "The recovery is not repeated without a new request" @{ Outcome = "3 Hdr"; Actions = ""; RouterRestarts = 2 }

    Start-Case -With (@{ AfterMonitorRestart = $native } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "If Windows changes to the display's own identity at once, the generic monitor gets its settings back" @{
        Outcome = "0 Ready"; Actions = "brightness services paused, monitor restart"; RouterRestarts = 0; Backup = "Completed"; Override = "4 blocks"
    }

    $write = ${function:Set-StudioDisplayRepairRun}
    function Set-StudioDisplayRepairRun {
        param([string]$Root, [switch]$New, [hashtable]$Change)
        if ($Change.Step) { throw "test" }
        & $write @PSBoundParameters
    }
    Start-Case -With $hdrClosed -Request
    Invoke-Repair
    ${function:Set-StudioDisplayRepairRun} = $write
    Assert-Value "The rebuild uses up its request even if its record cannot be written" @{ Outcome = "3 Hdr"; Request = $false }
    Start-Case -With (@{ AfterRouterRestart = @($native) } + $hdrClosed) -Request
    & {
        function Remove-StudioDisplayNativeHdrRequest { throw "The file is in use." }
        Invoke-Repair
    }
    Assert-Value "It does not begin if its request cannot be removed" @{ Outcome = "1 Error"; RouterRestarts = 0; Request = $true }

    Start-Case -With (@{ AfterMonitorRemoval = @{ Link = $false }; AfterRouterRestart = @($native) } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "A lost picture path does not keep the router from being restarted" @{ Outcome = "0 Ready"; Actions = "$prepared, router restart" }

    Start-Case -With (@{ RouterExitCode = 5 } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "A router that Windows cannot restart is reported as an error" @{ Outcome = "1 Error"; Backup = "Restored"; Override = "4 blocks"; Failure = "Error" }

    Start-Case -With (@{ PnpSeconds = 999 } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "Devices that never answer do not keep the repair forever" @{ Outcome = "1 RestoreIncomplete"; RouterRestarts = 0; Run = "Finished 1 RestoreIncomplete"; RestorePending = $true }

    Start-Case -With $hdrClosed -Request
    $null = Add-TestEvent -InSeconds 6 -Action { $pc.OtherExternal = $true }
    Invoke-Repair
    Assert-Value "The recovery stops when another display is connected" @{ Outcome = "8 LayoutChanged"; RouterRestarts = 0; Failure = "" }

    Start-Case -With $hdrClosed -Request
    $null = Add-TestEvent -InSeconds 6 -Action { $pc.Plugged = $false }
    Invoke-Repair
    Assert-Value "The recovery stops when the display is unplugged and keeps the backup" @{ Outcome = "8 Unplugged"; RouterRestarts = 0; Backup = "Pending"; Override = "removed" }
    Restart-Windows
    Set-TestPcState -Change @{ Plugged = $true; Adapter = "00000000:000147C6"; LidOpen = $true }
    Save-StudioDisplayNativeHdrRequest -Root $fixture -Reason "reconnect"
    Invoke-Repair
    Assert-Value "The next recovery first puts the settings of the earlier one back" @{ Outcome = "3 Hdr"; Backup = "Restored,Restored"; Override = "4 blocks" }

    Start-Case -With $hdrClosed -Request
    $null = Add-TestEvent -InSeconds 60 -Action { $testHive.DeleteSubKeyTree("Enum") }
    Invoke-Repair
    $text = Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ ExitCode = 3; Reason = "RestoreIncomplete"; Detail = $last.Detail })
    Assert-Value "Settings that cannot be put back are reported with their backup" @{ Outcome = "3 RestoreIncomplete"; Backup = "Pending"; Named = $true } (
        $last + @{ Named = $last.Detail -like "*\backups\XdrFallbackMonitor\*.json" -and $text.Description.Contains($last.Detail) })
}

# --- short gaps in what Windows tells
function Test-Outage {
    # The outage begins with the repair (-1) or so many seconds after the request was used up.
    $remove = ${function:Remove-StudioDisplayNativeHdrRequest}
    function Start-Outage {
        if ($outage.Begun) { return }
        $outage.Begun = $true
        $from = [Math]::Max(0, $second)
        if ($from -eq 0) { $pc[$unknown] = $false }
        else { $null = Add-TestEvent -InSeconds $from -Action { param($name) $pc[$name] = $false } -Argument $unknown }
        $null = Add-TestEvent -InSeconds ($from + 2) -Action { param($name) $pc[$name] = $true } -Argument $unknown
    }
    function Remove-StudioDisplayNativeHdrRequest { param([string]$Root) & $remove @PSBoundParameters; Start-Outage }
    $lost = foreach ($unknown in "ColorKnown", "LayoutKnown", "Router") {
        foreach ($second in -1..11) {
            $outage = @{ Begun = $false }
            Start-Case -With (@{ AfterRouterRestart = @($native) } + $hdrClosed) -Request
            if ($second -lt 0) { Start-Outage }
            Invoke-Repair
            if ($last.Outcome -ne "0 Ready" -or -not $outage.Begun) { "$unknown $second ($($last.Outcome))" }
        }
    }
    ${function:Remove-StudioDisplayNativeHdrRequest} = $remove
    Assert-Value "Windows may leave a question unanswered for two seconds without costing the only rebuild" @{ Lost = "" } @{ Lost = $lost -join ", " }
}

# --- everything else that a repair does
function Test-Other {
    # --- 5K60
    Start-Case -With (@{ AfterRouterRestart = @($native + @{ FiveK60Listed = $true }) } + $noFiveK)
    Invoke-Repair
    Assert-Value "A missing 5K60 mode comes back with the display link, without the driver" @{
        Outcome = "0 Ready"; Actions = "brightness services paused, monitor restart, router restart, external desktop"; Mode = "5120x2880@60"
    }

    Start-Case -With @{ FiveK60Listed = $false; Mode = "2560x1440@60"; AfterScan = @{ FiveK60Listed = $true } }
    Invoke-Repair
    Assert-Value "If a device scan brings 5K60 back, no device is restarted" @{ Outcome = "0 Ready"; Actions = "brightness services paused, external desktop" }

    Start-Case -With (@{ DriverInstalled = $false; AfterRouterRestart = @($native + @{ FiveK60Listed = $true }) } + $noFiveK)
    Invoke-Repair
    Assert-Value "A generic monitor without this project's driver gets it first" @{
        Outcome = "0 Ready"; Actions = "brightness services paused, driver, monitor restart, router restart, external desktop"
    }

    Start-Case -With (@{ AfterRouterRestart = @(@{}, ($native + @{ FiveK60Listed = $true })) } + $noFiveK)
    Invoke-Repair
    Assert-Value "The second attempt on 5K60 installs the driver again" @{
        Outcome = "0 Ready"; RouterRestarts = 2
        Actions = "brightness services paused, monitor restart, router restart, external desktop, driver, monitor restart, router restart, external desktop"
    }

    Start-Case -With (@{ AfterRouterRestart = @(@{ Link = $false }, ($native + @{ FiveK60Listed = $true })) } + $noFiveK)
    Invoke-Repair
    Assert-Value "If the screen stays black after the first restart of the router, a second one follows, without the driver" @{
        Outcome = "0 Ready"; Actions = "brightness services paused, monitor restart, router restart, router restart, external desktop"; Mode = "5120x2880@60"
    }

    Start-Case -With $noFiveK -Request
    Invoke-Repair
    Assert-Value "Without 5K60 the repair does not go on to HDR" @{ Outcome = "2 Video"; Failure = "Video"; RouterRestarts = 2; Request = $true; Backup = "" }

    Start-Case -With @{ FiveK60Listed = $false; Monitor = "APPAE3A"; AfterModeInRegistry = @{ FiveK60Listed = $true } }
    Invoke-Repair
    Assert-Value "A 5K picture with an old mode list gets 5K60 into the list" @{ Outcome = "0 Ready"; RouterRestarts = 1; Hdr = $true }

    Start-Case -With (@{ AfterRouterRestart = @(@{ FiveK60Listed = $true }, $native) } + $noFiveK) -Request
    Invoke-Repair
    Assert-Value "The repair of 5K60 leaves the request for HDR open" @{ Outcome = "3 Hdr"; Request = $true; RouterRestarts = 1; Mode = "5120x2880@60" }
    Invoke-Repair
    Assert-Value "The next run uses the request" @{ Outcome = "0 Ready"; Request = $false; Hdr = $true }

    # --- brightness and code 3010
    Start-Case -With @{ BrightnessReadable = $false; AfterUsbRepair = @{ BrightnessReadable = $true } }
    Invoke-Repair
    Assert-Value "Only unreadable brightness starts the repair of the USB interfaces" @{ Outcome = "0 Ready"; Actions = "brightness services paused, USB repair" }

    $needsRestart = @{ BrightnessReadable = $false; UsbRepairExitCode = 3010 }
    Start-Case -With $needsRestart
    Invoke-Repair
    Assert-Value "Code 3010 holds further repairs" @{ Outcome = "5 RestartRequired"; Hold = $true; Failure = "RestartRequired" }
    Invoke-Repair
    Assert-Value "During the hold nothing is repeated" @{ Outcome = "7 RestartRequired"; Actions = ""; Hold = $true }
    Restart-Windows -FastStartup
    Assert-Value "Fast Startup does not end the hold" @{ Hold = $true } @{ Hold = [bool](Get-StudioDisplayRestartHold -Root $fixture) }
    $pc.AfterUsbRepair = @{ BrightnessReadable = $true }
    $pc.UsbRepairExitCode = 0
    Connect-Display
    Invoke-Repair
    Assert-Value "A new connection ends the hold" @{ Outcome = "0 Ready"; Actions = "brightness services paused, USB repair"; Hold = $false }

    Start-Case -With $needsRestart
    Invoke-Repair
    Restart-Windows
    Assert-Value "A restart of Windows ends the hold" @{ Hold = $false } @{ Hold = [bool](Get-StudioDisplayRestartHold -Root $fixture) }

    Start-Case -With $needsRestart
    Invoke-Repair
    $firstFailure = $last.FailedAt
    Set-TestPcState -Change (@{ AfterRouterRestart = @(@{ FiveK60Listed = $true }) } + $noFiveK)
    Save-StudioDisplayNativeHdrRequest -Root $fixture -Reason "wake"
    Invoke-Repair
    Assert-Value "During the hold a lost 5K60 mode is still repaired, but HDR is not rebuilt" @{
        Outcome = "3 RestartRequired"; Mode = "5120x2880@60"; RouterRestarts = 1; Hold = $true; Request = $true; FailedAt = $firstFailure
    }

    Start-Case -With $needsRestart
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    $manual = $last.Outcome
    Invoke-Repair
    Assert-Value "Code 3010 of a repair by the user holds further ones as well" @{ Manual = "5 RestartRequired"; Outcome = "7 RestartRequired"; Actions = "" } ($last + @{ Manual = $manual })

    # --- the brightness services and the built-in panel
    foreach ($desktop in "External", "Extended") {
        Start-Case -With (@{ LidOpen = $desktop -eq "Extended"; Desktop = $desktop; AfterRouterRestart = @($native) } + $hdrClosed)
        $null = Add-TestEvent -InSeconds 20 -Action { $pc.PanelLevel = 30 }
        Invoke-Repair -Manual "-RecoverXdrNativeHdr"
        Assert-Value "Brightness keys during a repair do not change the level of the dark built-in panel (was: $desktop)" @{ Outcome = "0 Ready"; Level = 60 } ($last + @{ Level = $pc.PanelLevel })
    }
    $atRest = @{ PanelLevel = 85; PanelHold = @{ plan = @{ Own = 100; Resting = 85 } } }
    $levels = foreach ($meanwhile in {}, { $pc.PanelHold = @{} }, { $pc.PowerPlan = "other" }) {
        Start-Case -With ($atRest + @{ AfterRouterRestart = @($native) } + $hdrClosed)
        $null = Add-TestEvent -InSeconds 20 -Action { param($meanwhile) $pc.PanelLevel = 55; & $meanwhile } -Argument $meanwhile
        Invoke-Repair -Manual "-RecoverXdrNativeHdr"
        $pc.PanelLevel
    }
    Assert-Value "A panel at rest goes on resting, gets its own level if the tray has ended, and is left alone in another power plan" @{ Levels = "85 100 55" } @{ Levels = "$levels" }
    Start-Case -With (@{ LidOpen = $true; Desktop = "Extended"; ExternalModeWorks = $false } + $hdrClosed)
    $null = Add-TestEvent -InSeconds 2 -Action { $pc.PanelLevel = 30 }
    Invoke-Repair -Manual "-RecoverXdrNativeHdr"
    Assert-Value "The level that the user gives a lit panel stays" @{ Outcome = "4 LayoutChanged"; Level = 30 } ($last + @{ Level = $pc.PanelLevel })

    Start-Case -With (@{ AfterRouterRestart = @($native) } + $hdrClosed) -Request
    $null = Add-TestEvent -InSeconds 20 -Action { $pc.Mutexes = @($pc.Mutexes | Where-Object { $_ -ne "StudioDisplayManager" }) }
    Invoke-Repair
    Assert-Value "If the user ends the tray during a repair, the repair does not start its brightness services" @{ Outcome = "0 Ready"; Services = $false }
    Start-Case -With (@{ Mutexes = @(); AfterRouterRestart = @($native) } + $hdrClosed) -Request
    $null = Add-TestEvent -InSeconds 20 -Action { $pc.Mutexes += "StudioDisplayManager" }
    Invoke-Repair
    Assert-Value "Nor if the tray was started during the repair, because it starts them itself" @{ Outcome = "0 Ready"; Services = $false }

    # --- interrupted repairs
    Start-Case -With (@{ AfterRouterRestart = @($native) } + $hdrClosed) -Request
    Set-StudioDisplayRepairRun -Root $fixture -New -Change @{ Disruptive = $true; Step = "native HDR recovery" }
    Restart-Windows
    Save-StudioDisplayNativeHdrRequest -Root $fixture -Reason "Windows start"
    Invoke-Repair
    Invoke-Repair
    Assert-Value "A repair that Windows did not survive is not started again" @{ Outcome = "7 InterruptedRepair"; Actions = ""; Run = "Running  "; Request = $true }
    Connect-Display
    Invoke-Repair
    Assert-Value "It runs again after a new connection" @{ Outcome = "0 Ready"; Run = "Finished 0 Ready" }

    Start-Case
    [IO.File]::WriteAllText("$fixture\StudioDisplayRepairRun.json", [string][char]0 * 200)
    [IO.File]::SetLastWriteTime("$fixture\StudioDisplayRepairRun.json", $pc.BootTime.AddMinutes(-2))
    $pc.HdrActive = $false
    Invoke-Repair
    Assert-Value "A damaged record counts as an interrupted repair" @{ Outcome = "7 InterruptedRepair"; Actions = "" }

    Start-Case -With (@{ RepairCrash = $true } + $hdrClosed) -Request
    Invoke-Repair
    Assert-Value "A repair that ends without a result is recorded" @{ Outcome = "1 Stopped"; Run = "Finished 1 Stopped"; Failure = "Stopped" }

    # --- started by hand
    Start-Case -With (@{ LidOpen = $true; Desktop = "Extended"; AfterRouterRestart = @($native) } + $hdrClosed)
    Invoke-Repair -Manual "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
    Assert-Value "The manual repair switches to the XDR and needs no request" @{ Outcome = "0 Ready"; Hdr = $true; RouterRestarts = 1; Services = $false }
    Assert-Value "The desktop is on the XDR alone before anything else changes" @{ First = $true } @{ First = $last.Actions.StartsWith("brightness services paused, external desktop, monitor restart") }

    Start-Case -With $noFiveK
    Invoke-Repair -Manual "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
    Assert-Value "The manual repair does not rebuild HDR without 5K60 either" @{ Outcome = "2 Video"; Backup = ""; RouterRestarts = 2 }

    Start-Case -With (@{ LidOpen = $true; Desktop = "Extended" } + $noFiveK)
    Invoke-Repair -Manual "-RequireConfirmedXdr", "-RestartAppleUsb4Router"
    Assert-Value "An automatic repair stops if the desktop was extended just before it" @{ Outcome = "8 LayoutChanged"; Actions = "" }

    Start-Case -With (@{ Mutexes = @(); AfterRouterRestart = @($native) } + $hdrClosed)
    Invoke-Repair -Manual "-RecoverXdrNativeHdr"
    Assert-Value "Without the tray the repair starts the brightness services again" @{ Outcome = "0 Ready"; Services = $true }

    Start-Case -With (@{ OtherExternal = $true } + $hdrClosed)
    Invoke-Repair -Manual "-RecoverXdrNativeHdr"
    Assert-Value "With a second external display the manual repair changes nothing" @{ Outcome = "4 LayoutChanged"; Actions = "" }

    Start-Case
    Invoke-Repair -Manual "-ForceLinkRefresh", "-RestartAppleUsb4Router"
    Assert-Value "A forced link refresh restarts the router although 5K60 is listed" @{ Outcome = "0 Ready"; RouterRestarts = 1 }

    Start-Case -With $hdrClosed
    Invoke-Repair -Manual "-SkipHdr"
    Assert-Value "Skipped parts are not called checked" @{ Outcome = "0 PartReady"; Actions = "" }

    Start-Case -With @{ HdrActive = $false }
    function Invoke-HdrRepair { throw "test" }
    Invoke-Repair
    . ([scriptblock]::Create((Get-FunctionSource -Path "$SourceRoot\Repair-StudioDisplayIntegrated.ps1" -Name "Invoke-HdrRepair")))
    Assert-Value "An unexpected error ends the repair with a report" @{ Outcome = "1 Error"; Detail = "test"; Run = "Finished 1 Error"; Failure = "Error" }
}

# --- a repair that the user ends
$waits = "Invoke-RepairStage", "Invoke-Tool", "Wait-RepairVideoMode", "Wait-RepairColorState", "Test-RepairBrightness", "Install-RepairMonitorDriver", "Invoke-XdrNativeHdrRecovery",
    "Wait-XdrNativeHdrObservation", "Wait-XdrNativeVideoMode", "Wait-StudioDisplayXdrCycleTopology", "Invoke-StudioDisplayXdrLinkCycle"
$noticed = @{}
$askForStop = ${function:Get-StudioDisplayRepairStop}
function Get-StudioDisplayRepairStop {
    param([string]$Root, [string]$LogPath)
    $request = & $askForStop @PSBoundParameters
    # Notes which wait has noticed the request.
    if ($request) { $noticed["$(Get-PSCallStack | ForEach-Object { $_.FunctionName } | Where-Object { $_ -in $waits } | Select-Object -First 1)"] = $true }
    $request
}
function Add-StopRequest {
    # The tray asks the repair to end after so many seconds.
    param([double]$InSeconds, [string]$LogPath = "$reportsRoot\manual.log")
    $null = Add-TestEvent -InSeconds $InSeconds -Argument $LogPath -Action {
        param($path)
        Save-StudioDisplayRepairStop -Root $fixture -LogPath $path
        $pc.StopAt = $pc.Now
        $pc.ActionsBefore = $pc.Actions.Count + [int]$pc.PnpBusy # Nothing calls pnputil back once it works.
    }
}
function Test-EveryMoment {
    # Runs the same repair again and again and asks it to end a little later each time, until it has ended by itself.
    param([string]$Name, [hashtable]$With, [string[]]$Manual, [double]$Step)

    $wrong = New-Object System.Collections.Generic.List[string]
    $stops = $longest = 0
    for ($second = 0.0; $second -lt 900; $second += $Step) {
        Start-Case -With $With
        $null = Add-TestEvent -InSeconds 1 -Action { $pc.PanelLevel = 30 } # A brightness key reaches the dark built-in panel.
        Add-StopRequest -InSeconds $second
        Invoke-Repair -Manual $Manual
        if (-not $pc.StopAt) { break }

        $took = ($pc.Now - $pc.StopAt).TotalSeconds
        $longest = [Math]::Max($longest, $took)
        $after = @($pc.Actions | Select-Object -Skip $pc.ActionsBefore | Where-Object { $_ -ne "monitor restart" }) -join ", "
        $problems = @(
            # A repair that is putting things back already ends as it would have ended anyway.
            if ($last.Outcome -eq "8 Cancelled") { $stops++ } elseif ($took -gt 15) { "$($last.Outcome) after $took s" }
            if ($after) { "still did: $after" }
            if ($last.Backup -like "*Pending*" -or $last.Override -ne "4 blocks" -or $last.RestorePending) { "settings: $($last.Backup), $($last.Override), pending $($last.RestorePending)" }
            if ($last.Run -ne "Finished $($last.Outcome)") { "record: $($last.Run)" }
            if ($pc.Desktop -ne "External") { "desktop: $($pc.Desktop)" }
            if ($last.PanelBefore -and $pc.PanelLevel -ne 60 -and $pc.Now -gt $pc.StopAt) { "panel: $($pc.PanelLevel)" }
        )
        if ($problems) { $wrong.Add("$second s: $($problems -join ' / ')") }
    }
    Assert-Value "A repair ends at every moment, does nothing new and leaves the settings as they were: $Name" @{ Wrong = ""; Enough = $true; InTime = $true } @{
        Wrong = @($wrong | Select-Object -First 6) -join "; "; Enough = $stops -ge 15; InTime = $longest -le 60
    }
}
function Test-StopHdr {
    Test-EveryMoment "HDR and the brightness, lid open" -Step 5.1 -Manual "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr" -With ($hdrClosed + @{ LidOpen = $true; BrightnessReadable = $false })
    $missed = "Invoke-Tool", "Test-RepairBrightness", "Wait-XdrNativeHdrObservation", "Wait-StudioDisplayXdrCycleTopology", "Invoke-StudioDisplayXdrLinkCycle" | Where-Object { -not $noticed[$_] }
    Assert-Value "Each kind of wait has ended one of them" @{ Missed = "" } @{ Missed = $missed -join ", " }
}
function Test-StopVideo {
    Test-EveryMoment "5K60 with the driver" -Step 4.3 -Manual "-RestartAppleUsb4Router" -With ($noFiveK + @{ DriverInstalled = $false })
    Test-EveryMoment "5K60 that is only missing in the list" -Step 4.3 -Manual "-RestartAppleUsb4Router" -With @{ FiveK60Listed = $false; Monitor = "APPAE3A" }
    $missed = "Invoke-Tool", "Invoke-RepairStage", "Wait-RepairVideoMode" | Where-Object { -not $noticed[$_] }
    Assert-Value "Each kind of wait has ended one of them, also for 5K60" @{ Missed = "" } @{ Missed = $missed -join ", " }

    # --- the waits that are usually short
    $lowMode = @{ Monitor = "APPAE3A"; HdrSupported = $true; Mode = "2560x1440@60" }
    foreach ($case in @(
            @{ In = "Invoke-XdrNativeHdrRecovery"; Second = 2.5; With = $hdrClosed + @{ Router = $false }; Backup = "" }
            @{ In = "Wait-XdrNativeVideoMode"; Second = 45; With = $hdrClosed + @{ ExternalModeWorks = $false; AfterRouterRestart = @($lowMode) }; Backup = "Pending" }
            @{ In = "Install-RepairMonitorDriver"; Second = 25; With = $noFiveK + @{ DriverInstalled = $false; AfterDriver = @{ DriverInstalled = $false } }; Backup = "" }
            @{ In = "Wait-RepairColorState"; Second = 60; With = $noFiveK + @{ AfterRouterRestart = @(@{ FiveK60Listed = $true }) }; Backup = "" }
        )) {
        $noticed.Clear()
        Start-Case -With $case.With
        Add-StopRequest -InSeconds $case.Second
        Invoke-Repair -Manual "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
        # Where Windows uses the display's own identity by now, the settings of the generic monitor wait for that one.
        Assert-Value "A stop is noticed in $($case.In)" @{ In = $case.In; Outcome = "8 Cancelled"; Backup = $case.Backup; RestorePending = $false; InTime = $true } (
            $last + @{ In = $noticed.Keys -join ", "; InTime = ($pc.Now - $pc.StopAt).TotalSeconds -le 15 })
    }

    # --- what the end leaves behind
    $manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
    Start-Case -With ($hdrClosed + @{ LinkSeconds = 600 })
    Add-StopRequest -InSeconds 20
    Invoke-Repair -Manual $manual -Progress
    $text = Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ ExitCode = 8; Reason = "RestoreIncomplete"; Detail = $last.Detail })
    Assert-Value "A display that does not come back in time leaves its settings to the next repair, and the user hears of it" @{
        Outcome = "8 RestoreIncomplete"; Backup = "Pending"; Override = "removed"; RestorePending = $true; InTime = $true; Named = $true; Shown = "Failed $($text.Stage)"
    } ($last + @{ InTime = [int]($pc.Now - $pc.StopAt).TotalSeconds -in 30..60; Named = $last.Detail -like "*\backups\XdrFallbackMonitor\*.json"; Shown = "$($last.Progress.Status) $($last.Progress.Stage)" })

    # While settings are being written back, a request waits until that is done. First by a repair that has failed, then by
    # one that begins with what the last one left behind.
    Start-Case -With $hdrClosed
    $begunAt = $pc.Now
    Invoke-Repair -Manual $manual -Progress
    $from = ((Get-StudioDisplayStateTime -State ($last.Progress.History | Where-Object { $_.StageId -eq "undo" })) - $begunAt).TotalSeconds
    $ended = foreach ($later in 0..9) { # It takes about three and a half seconds.
        Start-Case -With $hdrClosed
        Add-StopRequest -InSeconds ($from - 0.3 + 0.4 * $later)
        Invoke-Repair -Manual $manual
        "$($last.Outcome), $($last.Backup), $($last.Override), pending $($last.RestorePending)"
    }
    Assert-Value "A repair that is writing back finishes that before it obeys" @{ Ended = "8 Cancelled, Restored, 4 blocks, pending False" } @{ Ended = ($ended | Sort-Object -Unique) -join "; " }
    $ended = foreach ($later in 0..7) {
        Start-Case -With $hdrClosed
        $null = Add-TestEvent -InSeconds 6 -Action { $pc.Plugged = $false }
        Invoke-Repair -Manual $manual
        Step-TestPc -Seconds 60
        $pc.Plugged = $true
        Add-StopRequest -InSeconds (0.1 + 0.5 * $later)
        Invoke-Repair -Manual $manual
        "$($last.Outcome), $($last.Backup), $($last.Override), pending $($last.RestorePending)"
    }
    Assert-Value "So does one that begins with the settings of an earlier repair" @{ Ended = "8 Cancelled, Restored, 4 blocks, pending False" } @{ Ended = ($ended | Sort-Object -Unique) -join "; " }

    Start-Case -With $hdrClosed
    Add-StopRequest -InSeconds 20 -LogPath "$reportsRoot\another.log"
    Invoke-Repair -Manual $manual
    Assert-Value "A request for another repair changes nothing" @{ Outcome = "3 Hdr"; RouterRestarts = 2 }

    Start-Case -With ($hdrClosed + @{ Mutexes = @() })
    Add-StopRequest -InSeconds 20
    Invoke-Repair -Manual $manual
    Assert-Value "Without the tray, the brightness services start again after a stop as well" @{ Outcome = "8 Cancelled"; Services = $true }

    . "$SourceRoot\StudioDisplayPanelState.ps1"
    Start-Case -With $hdrClosed -Request
    Add-StopRequest -InSeconds 30 -LogPath "$reportsRoot\StudioDisplayAutoIntegratedRepair-$($pc.Now.ToString('yyyyMMdd-HHmmss')).log"
    Invoke-Repair -Progress
    Assert-Value "An automatic repair can be ended as well, which is no failure" @{ Outcome = "8 Cancelled"; Run = "Finished 8 Cancelled"; Failure = ""; Rounds = 1; Course = "check target backup link wait undo" } (
        $last + @{ Course = @(Get-StudioDisplayRepairCourse $last.Progress | ForEach-Object { $_.Id }) -join " " })
}

# --- the cable comes out, the screen stays dark, and what an earlier repair left behind
function Test-Cable {
    # Unplugs the display at every moment of a repair.
    foreach ($case in @(
            @{ Name = "HDR"; With = $hdrClosed; Manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"; Step = 6.1 }
            @{ Name = "5K60"; With = $noFiveK + @{ DriverInstalled = $false }; Manual = "-RestartAppleUsb4Router"; Step = 5.3 }
            @{ Name = "the brightness"; With = @{ BrightnessReadable = $false }; Manual = "-RestartAppleUsb4Router"; Step = 23 }
        )) {
        $wrong = New-Object System.Collections.Generic.List[string]
        $stops = $longest = 0
        for ($second = 0.0; $second -lt 900; $second += $case.Step) {
            Start-Case -With $case.With
            $null = Add-TestEvent -InSeconds $second -Action { $pc.Plugged = $false; $pc.UnpluggedAt = $pc.Now; $pc.RestartsBefore = $pc.RouterRestarts }
            Invoke-Repair -Manual $case.Manual
            if (-not $pc.UnpluggedAt) { break }
            $took = ($pc.Now - $pc.UnpluggedAt).TotalSeconds
            $longest = [Math]::Max($longest, $took)
            $stops++
            $problems = @(
                if ($last.Outcome -ne "8 Unplugged") { "$($last.Outcome) after $took s" }
                if ($pc.RouterRestarts -gt $pc.RestartsBefore + 1) { "restarted the router $($pc.RouterRestarts - $pc.RestartsBefore) times" }
                if ($last.RestorePending -ne ($last.Backup -like "*Pending*")) { "settings: $($last.Backup), pending $($last.RestorePending)" }
                if ($last.Run -ne "Finished $($last.Outcome)") { "record: $($last.Run)" }
            )
            if ($problems) { $wrong.Add("$second s: $($problems -join ' / ')") }
        }
        Assert-Value "The repair says at every moment that the display was unplugged: $($case.Name)" @{ Wrong = ""; Enough = $true; InTime = $true } @{
            Wrong = @($wrong | Select-Object -First 8) -join "; "; Enough = $stops -ge 5; InTime = $longest -le 90
        }
    }
}

# --- what only looks as if the cable came out, and a screen that stays dark
function Test-Dark {
    $manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
    $working = $native + @{ FiveK60Listed = $true }
    foreach ($broken in $noFiveK, $hdrClosed) {
        Start-Case -With ($broken + @{ AfterRouterRestart = @($working); LinkSeconds = 29; RouterSeconds = 25 })
        Invoke-Repair -Manual $manual
        Assert-Value "The repair does not take its own restart of the link for an unplugged cable (5K60: $($broken -ne $noFiveK))" @{ Outcome = "0 Ready"; RouterRestarts = 1 }
    }

    Start-Case -With ($noFiveK + @{ AfterRouterRestart = @($working); LinkSeconds = 100 })
    Invoke-Repair -Manual $manual
    Assert-Value "While Windows shows the display's router, a missing picture gets its second restart" @{ Outcome = "4 LayoutChanged"; RouterRestarts = 2 }

    $devices = ${function:Get-PnpDevice}
    & {
        function Get-PnpDevice { if (-not $pc.Plugged) { throw "The service does not answer." }; & $devices @args }
        Start-Case -With $noFiveK
        $null = Add-TestEvent -InSeconds 3 -Action { $pc.Plugged = $false }
        Invoke-Repair -Manual $manual
    }
    Assert-Value "Without an answer about the router, nobody is told that the cable is out" @{ Outcome = "4 LayoutChanged" }

    foreach ($second in 3, 14, 22, 40, 70) {
        Start-Case -With $hdrClosed
        $null = Add-TestEvent -InSeconds $second -Action {
            # The PC sleeps for an hour. When it wakes up, the display needs a while.
            $pc.Now = $pc.Now.AddHours(1)
            $pc.SleptSeconds = 3600
            foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours(1) }
            $pc.Plugged = $false
            $null = Add-TestEvent -InSeconds 25 -Action { $pc.Plugged = $true }
        }
        Invoke-Repair -Manual ($manual + "-TaskStartedAt", "2026-12-30T09:00:00")
        Assert-Value "Sleeping is neither an unplugged cable nor a dark screen ($second s)" @{ Early = $false } @{ Early = $last.Log -like "*The repair ends early*" }
    }

    # --- the screen stays dark
    $restart = ${function:Restart-TestRouter}
    function Restart-TestRouter { if (-not $pc.DarkAt) { $pc.DarkAt = $pc.Now }; & $restart }
    $task = "-RequireConfirmedXdr", "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr", "-TaskStartedAt", "2026-12-30T09:00:00"
    foreach ($case in @{ Name = "5K60"; With = $noFiveK; Slow = 20; Backup = ""; Pending = $false }, @{ Name = "HDR"; With = $hdrClosed; Slow = 1; Backup = "Pending"; Pending = $true }) {
        # With quick devices, the repair of 5K60 gives up by itself before the three minutes are over.
        $dark = $case.With + @{ AfterRouterRestart = @(@{ Link = $false }); PnpSeconds = $case.Slow }
        Start-Case -With $dark
        Invoke-Repair -Manual $task
        $seconds = [int]($pc.Now - $pc.DarkAt).TotalSeconds
        Assert-Value "A repair that nobody can see ends after three minutes without a picture: $($case.Name)" @{
            Outcome = "1 Stopped"; Run = "Finished 1 Stopped"; InTime = $true; Backup = $case.Backup; RestorePending = $case.Pending
        } ($last + @{ InTime = $seconds -in 180..240 })
        Start-Case -With $dark
        Invoke-Repair -Manual $manual
        Assert-Value "One that the user has started goes on, because the user can end it: $($case.Name)" @{ Early = $false } @{ Early = $last.Log -like "*The repair ends early*" }

        Start-Case -With ($case.With + @{ AfterRouterRestart = @(@{ Link = $false }, $working) })
        Invoke-Repair -Manual $task
        Assert-Value "Three minutes are enough for the second restart, which brings the picture back: $($case.Name)" @{ Outcome = "0 Ready"; RouterRestarts = 2 }
    }
}

# --- what an earlier repair left behind: it lost the display after it had taken the settings of the generic monitor away
function Test-Leftover {
    $manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
    $working = $native + @{ FiveK60Listed = $true }
    function Start-Leftover {
        param([hashtable]$Then = @{})
        Start-Case -With $hdrClosed
        $null = Add-TestEvent -InSeconds 6 -Action { $pc.Plugged = $false }
        Invoke-Repair -Manual "-RecoverXdrNativeHdr"
        if ($last.Backup -ne "Pending" -or $last.Override -ne "removed") { throw "Nothing was left behind: $($last.Backup) $($last.Override)" }
        Step-TestPc -Seconds 60
        Set-TestPcState -Change (@{ Plugged = $true } + $Then)
    }
    $hdrOff = @{ HdrSupported = $true; HdrActive = $false }
    Start-Leftover -Then $hdrOff
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    Assert-Value "The next repair first writes back what the last one could not" @{
        Outcome = "0 Ready"; Actions = "brightness services paused, monitor restart, HDR on"; Backup = "Restored"; Override = "4 blocks"; RestorePending = $false
    }
    Start-Leftover -Then @{ FiveK60Listed = $false; Mode = "2560x1440@60"; AfterMonitorRestart = $native + @{ FiveK60Listed = $true } }
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    Assert-Value "If that brings 5K60 back, the link is not restarted" @{ Outcome = "0 Ready"; RouterRestarts = 0; Backup = "Restored" }

    Start-Leftover -Then ($hdrOff + @{ OtherDark = $true })
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    Assert-Value "If it cannot be written back, HDR is switched on all the same" @{ Outcome = "0 Ready"; Actions = "HDR on"; Backup = "Pending"; RestorePending = $true }
    Start-Leftover -Then ($noFiveK + @{ AfterRouterRestart = @($working) })
    $testHive.DeleteSubKeyTree("Enum")
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    Assert-Value "And so is 5K60 repaired" @{ Outcome = "0 Ready"; RouterRestarts = 1; Backup = "Pending"; RestorePending = $true }
    Start-Leftover
    $testHive.DeleteSubKeyTree("Enum")
    Invoke-Repair -Manual $manual
    Assert-Value "But the link is not rebuilt for HDR" @{ Outcome = "1 RestoreIncomplete"; RouterRestarts = 0; Backup = "Pending"; RestorePending = $true }

    Start-Leftover -Then ($hdrOff + @{ Monitor = "APPAE3A" })
    Invoke-Repair -Manual "-RestartAppleUsb4Router"
    Assert-Value "The settings of a monitor that Windows does not show wait for it, and nothing is paused for them" @{ Outcome = "0 Ready"; Actions = "HDR on"; Backup = "Pending"; RestorePending = $false }

    # --- nothing stays behind only because the display is not there in the moment when its settings are written back
    $ended = foreach ($seconds in 85, 110, 130) {
        Start-Case -With ($hdrClosed + @{ LinkSeconds = $seconds })
        Invoke-Repair -Manual $manual
        "$($last.Outcome), $($last.Backup), $($last.Override), pending $($last.RestorePending)"
    }
    Assert-Value "A display that comes back late from the last rebuild gets its settings back, and the result says what is really missing" @{
        Ended = "3 Hdr, Restored, 4 blocks, pending False" } @{ Ended = ($ended | Sort-Object -Unique) -join "; " }
    $bringBack = ${function:Restore-RepairDisplay}
    $ended = foreach ($seconds in 2, 5) {
        $gap = @{ Begun = $false }
        function Restore-RepairDisplay {
            param([AllowNull()][object]$Scope)
            & $bringBack @PSBoundParameters
            if ($gap.Begun) { return }
            $gap.Begun = $true
            $pc.Router = $false
            $null = Add-TestEvent -InSeconds $seconds -Action { $pc.Router = $true }
        }
        Start-Case -With $hdrClosed
        Invoke-Repair -Manual $manual
        "$($gap.Begun), $($last.Outcome), $($last.Backup), $($last.Override), pending $($last.RestorePending)"
    }
    ${function:Restore-RepairDisplay} = $bringBack
    Assert-Value "The same if Windows lists the display's router some seconds after its picture" @{ Ended = "True, 3 Hdr, Restored, 4 blocks, pending False" } @{ Ended = ($ended | Sort-Object -Unique) -join "; " }
    foreach ($away in 12, 25) {
        $ended = for ($second = 1; $second -lt 130; $second += 7) {
            Start-Case -With $hdrClosed
            $null = Add-TestEvent -InSeconds $second -Argument $away -Action {
                param($away)
                $pc.Now = $pc.Now.AddHours(1)
                $pc.SleptSeconds = 3600
                foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours(1) }
                $pc.Plugged = $false
                $null = Add-TestEvent -InSeconds $away -Action { $pc.Plugged = $true }
            }
            Invoke-Repair -Manual $manual
            "$($last.Outcome), $($last.Backup), $($last.Override), pending $($last.RestorePending)"
        }
        Assert-Value "So it does if the PC sleeps at any moment of the repair and the display takes $away seconds to wake up" @{
            Ended = "3 Hdr, Restored, 4 blocks, pending False" } @{ Ended = ($ended | Sort-Object -Unique) -join "; " }
    }
}

# --- what the progress and the record say about a repair
function Test-Stage {
    . "$SourceRoot\StudioDisplayPanelState.ps1"
    $reported = New-Object System.Collections.Generic.List[string]
    $report = ${function:Set-StudioDisplayRepairStatus}
    function Set-StudioDisplayRepairStatus {
        param([string]$Status, [int]$Percent, [string]$Stage, [string]$Description, [string]$StageId, [int]$Round, [int]$LimitSeconds)
        $reported.Add("$Stage = $StageId $Round $LimitSeconds")
        & $report @PSBoundParameters
    }

    # The course is what the window of the panel makes of the progress file. The names stand in section 7.1 of its design.
    $lidOpen = @{ LidOpen = $true; Desktop = "Extended" }
    foreach ($case in @(
            @{ Name = "HDR that does not come back"; With = $hdrClosed; Request = $true
                Course = "check target backup link/1 wait/1 again/2 wait2/2 undo keys verify"
                Run = @{ Rounds = 2; NoPanel = $true; BackupWritten = $true; RestorePending = $false; PanelBefore = "plan 60 60" } }
            @{ Name = "HDR that comes back"; With = $hdrClosed + @{ LidOpen = $true; AfterRouterRestart = @($native) }; Request = $true
                Course = "check target backup link/1 wait/1 apply verify"
                Run = @{ Rounds = 1; NoPanel = $false; BackupWritten = $true; RestorePending = $false } }
            @{ Name = "HDR that comes back in the second round, lid open"; With = $hdrClosed + @{ LidOpen = $true; AfterRouterRestart = @(@{}, $native) }; Request = $true
                Course = "check target backup link/1 wait/1 again/2 wait2/2 apply verify"
                Run = @{ Rounds = 2; NoPanel = $false; BackupWritten = $true; RestorePending = $false } }
            @{ Name = "Windows changes to the display's own identity at once"; With = $hdrClosed + @{ Monitor = "APPAE3A"; AfterMonitorRestart = $native }; Request = $true
                Course = "check target backup link/1 wait/1 again/2 wait2/2 keys verify"
                Run = @{ Rounds = 2; BackupWritten = $false; RestorePending = $false } }
            @{ Name = "HDR that is only switched off"; With = @{ HdrActive = $false }; Course = "check apply verify"; Run = @{ Rounds = 0; BackupWritten = $false; PanelBefore = "" } }
            @{ Name = "5K60 with the driver, both displays lit"; With = $noFiveK + $lidOpen + @{ DriverInstalled = $false; AfterRouterRestart = @($native + @{ FiveK60Listed = $true }) }
                Manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"; Course = "check driver link verify"; Run = @{ Rounds = 0; NoPanel = $false; BackupWritten = $false } }
            @{ Name = "5K60 while the user keeps HDR off"; With = $noFiveK + @{ AfterRouterRestart = @(@{ FiveK60Listed = $true }) }
                Manual = "-RestartAppleUsb4Router", "-SkipHdr"; Course = "check link applyOff verify"; Run = @{ Rounds = 0 } }
            @{ Name = "5K60, then HDR in the same repair, then the brightness"; With = $noFiveK + @{ BrightnessReadable = $false; AfterRouterRestart = @(@{ FiveK60Listed = $true }) }
                Manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"
                Course = "check link target backup link/1 wait/1 again/2 wait2/2 undo usb keys verify"; Run = @{ Rounds = 2; BackupWritten = $true } }
            @{ Name = "Only the brightness"; With = @{ BrightnessReadable = $false; AfterUsbRepair = @{ BrightnessReadable = $true } }; Course = "check usb verify"; Run = @{ Rounds = 0 } }
            @{ Name = "Another resolution"; With = @{ Mode = "3840x2160@60" }; Course = "check link verify"; Run = @{ Rounds = 0 } }
        )) {
        Start-Case -With $case.With -Request:([bool]$case.Request)
        Invoke-Repair -Manual $case.Manual -Progress
        $progress = $last.Progress
        $course = Get-StudioDisplayRepairCourse $progress
        # The window says when a step began, so the first entry of the repair must not get lost.
        $history = @($progress.History)
        $twice = @(for ($i = 1; $i -lt $history.Count; $i++) { if ("$($history[$i].Stage)$($history[$i].Round)" -eq "$($history[$i - 1].Stage)$($history[$i - 1].Round)") { $history[$i].Stage } })
        $back = @(for ($i = 1; $i -lt $course.Count; $i++) { if ($course[$i].At -lt $course[$i - 1].At) { $course[$i].Id } })
        Assert-Value "The progress names every stage: $($case.Name)" (@{ Course = $case.Course; Twice = ""; Back = "" } + $case.Run) ($last + @{
            Course = @($course | ForEach-Object { if ($_.Round) { "$($_.Id)/$($_.Round)" } else { $_.Id } }) -join " "; Twice = $twice -join ","; Back = $back -join ","
        })
    }

    $table = @(
        "检查当前显示状态 = check 0 0", "检查外屏拓扑 = check 0 0", "检查外屏拓扑 = link 0 0", "检查 HDR 能力 = check 0 0", "检查 HDR 能力 =  0 0"
        "核对恢复目标 = target 0 0", "备份并重新枚举监视器 = backup 0 0", "检查显示器驱动与身份 = driver 0 0", "检查雷电视频链路 = link 0 0", "恢复 5K60 模式 = link 0 0"
        "第 1 轮 · 重建显示链路 = link 1 0", "第 1 轮 · 等待 HDR 枚举 = wait 1 30", "第 2 轮 · 重建显示链路 = again 2 0", "第 2 轮 · 等待 HDR 枚举 = wait2 2 30"
        "验证显示模式并启用 HDR = apply 0 0", "恢复 HDR = apply 0 0", "恢复原监视器配置 = undo 0 0", "恢复 Apple USB 控制接口 = usb 0 0"
        "恢复亮度服务 =  0 0", "恢复亮度服务 = applyOff 0 0", "恢复亮度服务 = keys 0 0", "核对最终显示状态 = verify 0 0", "核对自动修复结果 = verify 0 0"
    )
    # The result has no stage of its own: the panel stays at the last one.
    $ends = "Ready", "PartReady", "Hdr", "RestartRequired", "Brightness" | ForEach-Object { "$((Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ Reason = $_ })).Stage) =  0 0" }
    Assert-Value "The stages have the names of the design, no more and no less" @{ Missing = ""; Strange = "" } @{
        Missing = @($table | Where-Object { $_ -notin $reported }) -join "; "; Strange = @($reported | Sort-Object -Unique | Where-Object { $_ -notin $table + $ends }) -join "; "
    }

    # --- whose progress it is. Windows does not tell a tray with normal rights when a process with administrator rights began
    $log = "$reportsRoot\manual.log"
    $owns = foreach ($case in @(
            @{ Name = "same time"; Began = 0 }, @{ Name = "other time"; Began = -60 }, @{ Name = "gone"; Gone = $true }
            @{ Name = "not told"; State = "Running" }, @{ Name = "refused"; Refused = $true; State = "Running" }, @{ Name = "not told, ended"; State = "Finished" }
            @{ Name = "not told, another program"; State = "Running"; Program = "notepad" }
            @{ Name = "not told, no record yet"; State = "Running"; Log = "$reportsRoot\earlier.log" }, @{ Name = "not told, no record, old"; Log = "$reportsRoot\earlier.log"; Age = 10 }
        )) {
        New-TestPc
        Set-StudioDisplayRepairRun -Root $fixture -New -Change @{ LogPath = if ($case.Log) { $case.Log } else { $log }; State = if ($case.State) { $case.State } else { "Finished" } }
        $progress = [pscustomobject]@{ ProcessId = 4711; ProcessStartedAt = $pc.Now.AddMinutes(-20).ToString("o"); UpdatedAt = $pc.Now.AddMinutes(-[int]$case.Age).ToString("o"); LogPath = $log }
        $answer = & {
            function Get-Process {
                param([int]$Id, $ErrorAction)
                if ($case.Gone) { throw "There is no process with this id." }
                $process = [pscustomobject]@{ ProcessName = if ($case.Program) { $case.Program } else { "powershell" } }
                if ($case.Refused) { $process | Add-Member -MemberType ScriptProperty -Name StartTime -Value { throw "Access is denied." } -PassThru }
                else { $process | Add-Member -MemberType NoteProperty -Name StartTime -Value $(if ($null -ne $case.Began) { $pc.Now.AddMinutes(-20).AddSeconds($case.Began) }) -PassThru }
            }
            Test-StudioDisplayProgressOwner $progress
        }
        "$($case.Name): $answer"
    }
    Assert-Value "The tray knows the progress of a running repair, also of one with more rights than its own" @{
        Owns = "same time: True, other time: False, gone: False, not told: True, refused: True, not told, ended: False, not told, another program: False, not told, no record yet: True, not told, no record, old: False"
    } @{ Owns = $owns -join ", " }

    # Those that this test cannot reach, because the program itself writes them.
    $unnamed = foreach ($name in "Repair-StudioDisplayIntegrated.ps1", "StudioDisplayXdrNativeRecovery.ps1") {
        [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot $name), [ref]$null, [ref]$null).FindAll({
            param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -in "Set-StudioDisplayRepairStatus", "Write-XdrNativeProgress" }, $true) |
            Where-Object { $_.Extent.Text -notmatch '-StageId ' } | ForEach-Object { if ($_.Extent.Text -match '-Stage (\S+)') { $Matches[1] } else { $_.Extent.Text } }
    }
    $noStage = '"等待管理员权限"', '"无法开始修复"', '$text.Stage'
    Assert-Value "Only what is no stage has no name" @{ Unnamed = ""; Found = 3 } @{ Unnamed = @($unnamed | Where-Object { $_ -notin $noStage }) -join ", "; Found = @($unnamed).Count }
}

try {
    try { & "Test-$Part" }
    catch { $results.Add([pscustomobject]@{ Name = "The part $Part runs to its end"; Ok = $false; Detail = "$($_.Exception.Message) $($_.ScriptStackTrace)" }) }
    $results
}
finally { Remove-Fixture }
