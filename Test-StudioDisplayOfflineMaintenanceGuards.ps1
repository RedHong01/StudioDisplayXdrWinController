[CmdletBinding()]
param(
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"),
    [string]$SourceRoot = $PSScriptRoot,
    [string]$ReportPath
)

$ErrorActionPreference = "Continue"

if ([string]::IsNullOrWhiteSpace($SourceRoot)) {
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $SourceRoot = $PSScriptRoot
    }
    elseif ($MyInvocation.MyCommand.Path) {
        $SourceRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
    }
}

$reportsRoot = Join-Path $InstallRoot "reports"
if (-not $ReportPath) {
    $ReportPath = Join-Path $reportsRoot ("StudioDisplayOfflineMaintenanceGuards-{0}.json" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
}

New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null

function New-GuardResult {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        [bool]$Passed,
        [string]$Detail = "",
        [object]$Data = $null
    )

    return [pscustomobject]@{
        Name = $Name
        Passed = $Passed
        Detail = $Detail
        Data = $Data
    }
}

function Test-PowerShellSyntax {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return New-GuardResult -Name ("syntax:" + [System.IO.Path]::GetFileName($Path)) -Passed $false -Detail "file missing" -Data @{ Path = $Path }
    }

    try {
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$errors) | Out-Null
        if ($errors) {
            return New-GuardResult -Name ("syntax:" + [System.IO.Path]::GetFileName($Path)) -Passed $false -Detail "parse errors" -Data $errors
        }

        return New-GuardResult -Name ("syntax:" + [System.IO.Path]::GetFileName($Path)) -Passed $true -Detail "parser OK" -Data @{ Path = $Path }
    }
    catch {
        return New-GuardResult -Name ("syntax:" + [System.IO.Path]::GetFileName($Path)) -Passed $false -Detail $_.Exception.Message -Data @{ Path = $Path }
    }
}

function Test-FileContains {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Pattern,
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [string]$Detail = ""
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return New-GuardResult -Name $Name -Passed $false -Detail "file missing" -Data @{ Path = $Path; Pattern = $Pattern }
    }

    try {
        $text = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
        $passed = [bool]($text -match $Pattern)
        $resultDetail = if ($passed) { $Detail } else { "pattern not found" }
        return New-GuardResult -Name $Name -Passed $passed -Detail $resultDetail -Data @{ Path = $Path; Pattern = $Pattern }
    }
    catch {
        return New-GuardResult -Name $Name -Passed $false -Detail $_.Exception.Message -Data @{ Path = $Path; Pattern = $Pattern }
    }
}

function Test-InstalledFileHashMatches {
    param([string]$FileName)

    $sourcePath = Join-Path $SourceRoot $FileName
    $installPath = Join-Path $InstallRoot $FileName

    if (-not (Test-Path -LiteralPath $sourcePath) -or -not (Test-Path -LiteralPath $installPath)) {
        return New-GuardResult -Name "hash:$FileName" -Passed $false -Detail "source or installed file missing" -Data @{
            Source = $sourcePath
            Installed = $installPath
        }
    }

    try {
        $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256 -ErrorAction Stop).Hash
        $installHash = (Get-FileHash -LiteralPath $installPath -Algorithm SHA256 -ErrorAction Stop).Hash
        return New-GuardResult -Name "hash:$FileName" -Passed ([bool]($sourceHash -eq $installHash)) -Detail "source and installed SHA256 compared" -Data @{
            Source = $sourcePath
            Installed = $installPath
            SourceHash = $sourceHash
            InstalledHash = $installHash
        }
    }
    catch {
        return New-GuardResult -Name "hash:$FileName" -Passed $false -Detail $_.Exception.Message -Data @{
            Source = $sourcePath
            Installed = $installPath
        }
    }
}

function Get-ManagedPidState {
    param([string]$FileName)

    $path = Join-Path $InstallRoot $FileName
    $pidValue = $null
    $process = $null

    if (Test-Path -LiteralPath $path) {
        $raw = Get-Content -LiteralPath $path -ErrorAction SilentlyContinue | Select-Object -First 1
        $parsed = 0
        if ([int]::TryParse([string]$raw, [ref]$parsed)) {
            $pidValue = $parsed
            $process = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
        }
    }

    return [pscustomobject]@{
        PidFile = $path
        Pid = $pidValue
        Running = [bool]$process
        ProcessName = if ($process) { $process.ProcessName } else { $null }
        StartTime = if ($process) { $process.StartTime.ToString("o") } else { $null }
    }
}

function Read-JsonFile {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    try {
        return Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        return $null
    }
}

function Test-RepairLogMarksAppleUsbRebootRequired {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    try {
        $text = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
        return [bool](
            $text -match 'APPLE_USB_REBOOT_REQUIRED=True' -or
            $text -match 'Restart result for Apple USB[^\r\n]*\bexitCode=3010\b' -or
            $text -match 'Apple USB/HID interface repair:\s*pnputil:\s*System reboot is needed to complete configuration operations'
        )
    }
    catch {
        return $false
    }
}

function Get-CurrentXdrGuardState {
    $ErrorActionPreference = 'Stop'
    try {
        . (Join-Path $InstallRoot 'StudioDisplayHid.ps1')
        $target = Get-StudioDisplayScopedXdrConnection
        if (-not $target) { throw 'Windows has no single verified active XDR target in this session.' }
        $color = Get-StudioDisplayScopedXdrColor -Connection $target
        if ($null -eq $color -or $color.HighDynamicRangeSupported -isnot [bool]) { throw 'No valid HDR capability readback for the XDR.' }
        $modes = (& (Join-Path $InstallRoot 'Test-StudioDisplayResolutionLadder.ps1') -DeviceName $target.StudioSourceName 6>&1 | Out-String -Width 260)
        $current = [regex]::Match($modes, '(?m)^Current mode:\s*(\d+)x(\d+)@(\d+)Hz')
        if (-not $current.Success) { throw 'No readable current output mode for the XDR source.' }
        $brightness = Get-StudioDisplayBrightnessPercent
        if ($null -eq $brightness -or [string]$brightness -notmatch '^\d{1,3}$' -or [int]$brightness -gt 100) { throw 'No valid hardware brightness readback for the XDR.' }
        $check = Get-StudioDisplayScopedXdrConnection -ExpectedTargetKey $target.StudioTargetKey -ExpectedMonitorDevicePath $target.StudioMonitorDevicePath
        if (-not $check -or $check.StudioSourceName -ne $target.StudioSourceName) { throw 'The XDR display path changed during the readback.' }
        $finalColor = Get-StudioDisplayScopedXdrColor -Connection $check
        if (-not $finalColor -or $finalColor.HighDynamicRangeSupported -ne $color.HighDynamicRangeSupported -or $finalColor.ActiveColorMode -ne $color.ActiveColorMode) {
            throw 'The XDR color state changed during the readback.'
        }
        $mode = [string]$color.ActiveColorMode
        $healthy = $color.HighDynamicRangeSupported -and $mode -eq 'DISPLAYCONFIG_ADVANCED_COLOR_MODE_HDR'
        $unsupported = -not $color.HighDynamicRangeSupported -and $mode -in 'DISPLAYCONFIG_ADVANCED_COLOR_MODE_WCG','DISPLAYCONFIG_ADVANCED_COLOR_MODE_SDR'
        return [pscustomobject]@{
            ReadAt=(Get-Date).ToString('o'); Target=$target.StudioTargetKey; Monitor=$target.StudioMonitorDevicePath
            CurrentMode=$current.Value; Current5K60OrHigher=($current.Groups[1].Value -eq '5120' -and $current.Groups[2].Value -eq '2880' -and [int]$current.Groups[3].Value -ge 59)
            FiveK60Enumerated=($modes -match '(?m)^5K 60Hz legacy Studio Display fallback\s+5120\s+2880\s+60\s+True(?:\s|$)')
            Mode=$mode; HdrActiveAndSupported=$healthy; HdrUnsupportedAndInactive=$unsupported; Brightness=[int]$brightness
        }
    }
    catch {
        return [pscustomobject]@{Error=$_.Exception.Message}
    }
}

function Test-ReconnectAndHdrEvidence {
    $ErrorActionPreference = "Stop"
    $fixture = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayGateTest-" + [Guid]::NewGuid().ToString("N"))
    $lastFailureStateFile = Join-Path $fixture "failure.json"
    $hdrGateBlockStateFile = Join-Path $fixture "gate.json"
    $physicalReenumerationStateFile = Join-Path $fixture "connection.json"
    [IO.Directory]::CreateDirectory($fixture) | Out-Null
    try {
        # Load named functions only. Neither the tray nor the task's entry point runs.
        $definitions = @{
            $manager = @("New-StudioDisplayHotplugState", "Update-StudioDisplayHotplugState", "Invoke-StudioDisplayHotplugWatch",
                "Start-StudioDisplayHotplugRestore", "Save-StudioDisplayPhysicalReenumerationState", "Invoke-StudioDisplayHdrActivation",
                "Reset-StudioDisplayHdrGateBlock", "Clear-StudioDisplayHdrGateBlockState", "Clear-StudioDisplayLastFailureState")
            $autoRepair = @("Get-AutoRepairStateUpdatedAt", "Get-AutoRepairPhysicalReenumerationMarker", "Clear-AutoRepairPhysicalGateIfReenumerated")
        }
        foreach ($source in $definitions.Keys) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$null, [ref]$null)
            foreach ($name in $definitions[$source]) {
                $node = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
                if (-not $node) { throw "Missing fixture function $name" }
                . ([scriptblock]::Create($node.Extent.Text))
            }
        }
        function Get-StudioDisplayConnectionSnapshot { $connectionFixture }
        function Get-StudioDisplayResolutionRuntimeState { @{ Known=$true; HasCurrent5K=$true; Has5K60Enumerated=$false } }
        function Get-StudioDisplayHdrRuntimeState { @{ Known=$true; HdrActive=$false; HdrSupported=$true; HdrUnsupported=$false } }
        function Get-AutoRepairSystemBootTime { (Get-Date).AddDays(-1) }
        function Test-StudioDisplayTargetRefreshActive { $false }
        function Test-StudioDisplayPipelineStable { $false }
        function Update-StudioDisplayIntegratedRepairMonitor { "Idle" }
        function Clear-StudioDisplayExpiredRepairBackoffs {}
        function Get-DisplayRepairBlockReason {}
        function Reset-StudioDisplayResolutionModeTableBlock {}
        function Start-StudioDisplayPassiveHotplugObserver {}
        function Start-BrightnessServices {}
        function Save-StudioDisplayPipelineDecision {}
        function Save-StudioDisplayAutomationMaintenanceState {}
        function Write-AppLog {}
        function Write-AutoRepairLog {}
        function Start-Process { throw "Unexpected process launch in offline guard" }

        $script:hotplugState = New-StudioDisplayHotplugState -SkipStartup
        $failure = [pscustomobject]@{ UpdatedAt=(Get-Date).AddMinutes(-2).ToString("o"); AppleUsbRebootRequired=$true }
        $failure | ConvertTo-Json | Set-Content -LiteralPath $lastFailureStateFile
        $failure | ConvertTo-Json | Set-Content -LiteralPath $hdrGateBlockStateFile
        $initialFailureHash = (Get-FileHash -LiteralPath $lastFailureStateFile).Hash
        $connectionFixture = @{ Known=$true; Signature="internal"; StudioActive=$false; StudioAvailable=$false; UsbPresent=$false }
        Invoke-StudioDisplayHotplugWatch
        Invoke-StudioDisplayHotplugWatch
        $retained = $script:hotplugState.ConfirmedAbsent -and (Test-Path $hdrGateBlockStateFile) -and
            (Test-Path $lastFailureStateFile) -and (Get-FileHash $lastFailureStateFile).Hash -eq $initialFailureHash -and
            -not (Test-Path $physicalReenumerationStateFile)
        New-GuardResult -Name "guard:disconnect-preserves-failure" -Passed $retained -Detail "Two confirmed absent samples must retain USB evidence and leave the reconnect marker absent."

        $connectionFixture = @{ Known=$true; Signature="external"; StudioActive=$true; StudioAvailable=$true; ExternalOnly=$true; UsbPresent=$true }
        Update-StudioDisplayHotplugState $script:hotplugState $connectionFixture
        Update-StudioDisplayHotplugState $script:hotplugState $connectionFixture
        Start-StudioDisplayHotplugRestore -Event $script:hotplugState.PendingReason
        $marker = Get-AutoRepairPhysicalReenumerationMarker
        $released = $script:hotplugState.PendingReason -eq "Reconnect" -and $marker -and
            (Get-FileHash $lastFailureStateFile).Hash -eq $initialFailureHash -and
            (Clear-AutoRepairPhysicalGateIfReenumerated -LastFailureState $failure) -and -not (Test-Path $lastFailureStateFile)
        New-GuardResult -Name "guard:verified-reconnect-releases-previous-failure" -Passed $released -Detail "Returning USB and video create a new marker that the worker can consume against older failure evidence."

        $nonPhysicalRejected = $true
        foreach ($event in "Disconnected", "PowerResume", "HdrGateOpened") {
            @{ Version=2; UpdatedAt=(Get-Date).ToString("o"); Event=$event } | ConvertTo-Json | Set-Content $physicalReenumerationStateFile
            if (Get-AutoRepairPhysicalReenumerationMarker) { $nonPhysicalRejected = $false }
        }
        New-GuardResult -Name "guard:worker-rejects-nonphysical-markers" -Passed $nonPhysicalRejected -Detail "Disconnect alone, resume, and HDR capability changes cannot certify a cable reconnect."

        [IO.File]::Delete($physicalReenumerationStateFile)
        $failure | ConvertTo-Json | Set-Content $lastFailureStateFile
        $failure | ConvertTo-Json | Set-Content $hdrGateBlockStateFile
        $script:hdrGateRequiresPhysicalReenumeration = $true
        $script:hotplugExternalReadyAt = [DateTime]::MinValue
        $script:hdrActiveResolutionSettleUntil = [DateTime]::MinValue
        $hdrActiveResolutionSettleSeconds = 60
        Invoke-StudioDisplayHdrActivation -Reason "offline fixture" | Out-Null
        $cleared = -not $script:hdrGateRequiresPhysicalReenumeration -and -not (Test-Path $hdrGateBlockStateFile) -and
            -not (Test-Path $lastFailureStateFile) -and -not (Test-Path $physicalReenumerationStateFile)
        New-GuardResult -Name "guard:hdr-open-during-settle-releases-gate" -Passed $cleared -Detail "Observed HDR support during mode-table recovery clears previous failures without creating a physical reconnect marker."
    }
    catch {
        New-GuardResult -Name "guard:reconnect-evidence-fixture" -Passed $false -Detail $_.Exception.Message
    }
    finally {
        foreach ($file in $lastFailureStateFile, $hdrGateBlockStateFile, $physicalReenumerationStateFile) {
            [IO.File]::Delete($file)
        }
        [IO.Directory]::Delete($fixture)
    }
}

$integratedRepair = Join-Path $SourceRoot "Repair-StudioDisplayIntegrated.ps1"
$watcher = Join-Path $SourceRoot "Watch-StudioDisplayHotplugAutomation.ps1"
$manager = Join-Path $SourceRoot "StudioDisplayManager.ps1"
$autoRepair = Join-Path $SourceRoot "Invoke-StudioDisplayAutoRepair.ps1"
$offlineGuard = Join-Path $SourceRoot "Test-StudioDisplayOfflineMaintenanceGuards.ps1"

$results = New-Object System.Collections.Generic.List[object]

foreach ($path in @($integratedRepair, $watcher, $manager, $autoRepair, $offlineGuard)) {
    $results.Add((Test-PowerShellSyntax -Path $path)) | Out-Null
}

foreach ($file in @(
        "Repair-StudioDisplayIntegrated.ps1",
        "Watch-StudioDisplayHotplugAutomation.ps1",
        "StudioDisplayManager.ps1",
        "Invoke-StudioDisplayAutoRepair.ps1",
        "Test-StudioDisplayOfflineMaintenanceGuards.ps1"
    )) {
    $results.Add((Test-InstalledFileHashMatches -FileName $file)) | Out-Null
}

$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'AllowHdrIdentityRollback' -Name "guard:hdr-identity-rollback-opt-in" -Detail "HDR identity rollback is explicit opt-in")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'HDR identity rollback skipped by default' -Name "guard:hdr-identity-rollback-default-skip" -Detail "default path avoids monitor-INF churn")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Existing Apple USB reboot-required HDR gate is active' -Name "guard:persisted-apple-usb-gate-skip" -Detail "persisted reboot-required gate skips repeated USB repair")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Apple USB/HID interface repair skipped because \$appleUsbRepairSkipReason' -Name "guard:accurate-apple-usb-skip-reason" -Detail "skip logging preserves the true gate reason")) | Out-Null
$results.Add((Test-FileContains -Path $watcher -Pattern 'skipped because an existing Apple USB reboot-required HDR gate is active' -Name "guard:observer-classifies-persisted-gate-skip" -Detail "observer classifies persisted gate skips as reboot-required")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Clear-StudioDisplayLastFailureState' -Name "guard:clear-stale-last-failure-function" -Detail "manager can clear stale failure evidence after physical re-enumeration")) | Out-Null
foreach ($check in Test-ReconnectAndHdrEvidence) {
    $results.Add($check) | Out-Null
}
$results.Add((Test-FileContains -Path $manager -Pattern 'Save-StudioDisplayPhysicalReenumerationState' -Name "guard:manager-records-physical-reenumeration-marker" -Detail "manager persists true disconnect/reconnect/resume evidence for offline repair workers")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Clear-StudioDisplayLastFailureState -Reason \$hdrOpenedGateReason' -Name "guard:hdr-open-during-settle-clears-last-failure" -Detail "HDR visible during 5K mode-table settle clears stale Apple USB 3010 failure evidence")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'WindowsRestartRequired' -Name "guard:auto-repair-classifies-reboot-after-physical-marker" -Detail "Apple USB 3010 after physical re-enumeration is classified as waiting for Windows restart, not more hot-plug loops")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern '\$physicalMarker = \$script:reconnectUsedForRepair' -Name "guard:auto-repair-records-consumed-reconnect" -Detail "a confirmed reconnect belongs only to the repair attempt that consumed it")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern '\$marker\.UpdatedAt -gt \$updatedAt' -Name "guard:manager-supersedes-older-failure" -Detail "a newer verified connection supersedes the previous failure without changing the recorded USB result")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern '\$marker\.Version -ne 2' -Name "guard:auto-repair-requires-confirmed-marker" -Detail "older markers that could be produced during device repair cannot reopen a USB gate")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Cleared stale Studio Display failure state from before current boot' -Name "guard:manager-clears-stale-failure-after-reboot" -Detail "manager deletes pre-reboot Apple USB failure JSON instead of only ignoring it in memory")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Clear-StudioDisplayStaleLastFailureStateAfterBoot -Reason "tray startup"' -Name "guard:manager-clears-stale-failure-during-tray-startup" -Detail "tray startup clears pre-reboot Apple USB failure JSON before restoring persisted HDR gates")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'Cleared stale Studio Display last failure state because the machine rebooted after it was recorded' -Name "guard:auto-repair-clears-stale-failure-after-reboot" -Detail "scheduled repair deletes pre-reboot Apple USB failure JSON before evaluating gates")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Cleared stale Studio Display automation maintenance state for \$Reason because the machine rebooted after it was recorded' -Name "guard:manager-clears-stale-maintenance-after-reboot" -Detail "manager deletes pre-reboot maintenance JSON before writing fresh post-reboot probe state")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'Cleared stale Studio Display automation maintenance state because the machine rebooted after it was recorded' -Name "guard:auto-repair-clears-stale-maintenance-after-reboot" -Detail "scheduled repair deletes pre-reboot maintenance JSON before evaluating gates")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'PostRebootRecoveryProbe' -Name "guard:manager-records-post-reboot-recovery-probe" -Detail "manager records an explicit post-reboot recovery probe after clearing stale restart-gate state")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern '\$staleFailureClearedAfterBoot -or \$staleMaintenanceClearedAfterBoot' -Name "guard:manager-probes-after-stale-failure-or-maintenance-clear" -Detail "post-reboot recovery probe is triggered when either failure or maintenance restart-gate state was cleared")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'HdrGateWaitingForWindowsRestart' -Name "guard:manager-reports-windows-restart-gate" -Detail "manager reports a distinct Windows restart gate after physical re-enumeration has already been tried")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'WaitForRestartOrReconnect' -Name "guard:auto-repair-waits-after-usb-3010" -Detail "scheduled repair preserves an Apple USB 3010 until a confirmed new connection or reboot")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'Restore-BrightnessServicesWhenSafe' -Name "guard:manager-restores-brightness-after-stale-repair" -Detail "manager restarts brightness workers after a stalled/non-active repair releases the display pipeline")) | Out-Null
$results.Add((Test-FileContains -Path $manager -Pattern 'pipeline was no longer actively repairing' -Name "guard:brightness-recovery-not-limited-to-physical-gate" -Detail "brightness worker recovery is not limited to the Apple USB physical-gate path")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'StudioDisplayPhysicalReenumerationState\.json' -Name "guard:auto-repair-reads-physical-reenumeration-marker" -Detail "scheduled repair can clear stale gates after a newer physical re-enumeration marker")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'marker is newer than the persisted gate/failure' -Name "guard:auto-repair-clears-stale-physical-gate" -Detail "auto repair refuses to reuse stale Apple USB reboot-required gates after real hot-plug")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Ignoring persisted .*physical re-enumeration marker is newer' -Name "guard:integrated-repair-ignores-stale-persisted-gate" -Detail "integrated repair allows one fresh pass after true physical re-enumeration")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Apple USB/HID interface repair.*TimeoutSeconds 210' -Name "guard:apple-usb-repair-timeout-covers-parent-3010" -Detail "integrated repair waits long enough for Apple USB parent 3010/reboot-required evidence")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'repair log contains pnputil 3010/reboot-required evidence' -Name "guard:integrated-repair-backfills-log-3010-gate" -Detail "persisted gates can be upgraded from repair-log 3010 evidence")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Invoke-HdrCapabilityNativeIdentityRefreshIfNeeded' -Name "guard:native-appa-refresh-before-apple-usb-deep-repair" -Detail "stable 5K60 plus MS_0001/HDR unsupported replays the known-good APPA identity refresh before Apple USB deep repair")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Native APPA Boot Camp-style monitor driver gate' -Name "guard:native-appa-refresh-replays-bootcamp-driver-gate" -Detail "native APPA recovery replays the successful driver-gate-then-link-refresh sequence from a07bebe")) | Out-Null
$results.Add((Test-FileContains -Path $integratedRepair -Pattern 'Native APPA identity USB4/link refresh' -Name "guard:native-appa-refresh-is-non-destructive-link-refresh" -Detail "native identity recovery uses a non-destructive monitor/router refresh rather than monitor-INF deletion")) | Out-Null
$results.Add((Test-FileContains -Path $watcher -Pattern 'Initialize-ObserverSingleton' -Name "guard:observer-singleton-pid-gate" -Detail "hot-plug observer avoids multiple concurrent JSONL evidence chains")) | Out-Null
$results.Add((Test-FileContains -Path $watcher -Pattern 'ReplaceExisting' -Name "guard:observer-replace-existing-for-fresh-tests" -Detail "manual test runs can replace the prior observer cleanly")) | Out-Null
$results.Add((Test-FileContains -Path $watcher -Pattern 'Stop-ObserverSiblingProcesses' -Name "guard:observer-replace-existing-cleans-stale-siblings" -Detail "fresh test runs can clean stale observer processes beyond the PID-file owner")) | Out-Null
$results.Add((Test-FileContains -Path $watcher -Pattern 'Cleared passive observer PID file after stale sibling replacement' -Name "guard:observer-clears-pid-after-sibling-replacement" -Detail "fresh test runs do not fail by reusing a PID file for a process already stopped during sibling cleanup")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'Wait-AutoRepairRepairLogQuiet' -Name "guard:auto-repair-waits-for-late-usb-evidence" -Detail "failure state is saved only after timed-out Apple USB logs settle")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'Preserved existing Studio Display last failure state' -Name "guard:auto-repair-preserves-last-failure-evidence" -Detail "physical-gate skips do not overwrite repair-log evidence with a preflight-only snapshot")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'Upgraded existing Studio Display last failure state to AppleUsbRebootRequired=True' -Name "guard:auto-repair-upgrades-last-failure-from-log-3010" -Detail "legacy false reboot-required state can be corrected from repair-log 3010 evidence")) | Out-Null
$results.Add((Test-FileContains -Path $autoRepair -Pattern 'persisted Apple USB reboot-required gate is still active' -Name "guard:auto-repair-persisted-3010-gate-blocks-deep-repair" -Detail "persisted Apple USB 3010 gate blocks deep repair even when the current probe is partially degraded")) | Out-Null

$maintenanceStatePath = Join-Path $InstallRoot "StudioDisplayAutomationMaintenanceState.json"
$maintenanceState = Read-JsonFile -Path $maintenanceStatePath
$managerPid = Get-ManagedPidState -FileName "StudioDisplayManager.pid"
$mirrorPid = Get-ManagedPidState -FileName "SystemBrightnessMirror.pid"
$bridgePid = Get-ManagedPidState -FileName "BrightnessKeyBridge.pid"
$live = Get-CurrentXdrGuardState
$brightnessWorkersReady = [bool]($managerPid.Running -and $mirrorPid.Running -and $bridgePid.Running)
$liveVideoReady = [bool](-not $live.Error -and $live.Current5K60OrHigher -and $live.FiveK60Enumerated)
$gateIsSafe = $false

if ($maintenanceState) {
    $failureRepairLog = if ($maintenanceState.Failure -and $maintenanceState.Failure.PSObject.Properties.Name -contains "RepairLog") {
        [string]$maintenanceState.Failure.RepairLog
    } else {
        ""
    }
    $failureRebootRequired = [bool](
        $maintenanceState.Failure.AppleUsbRebootRequired -or
        (Test-RepairLogMarksAppleUsbRebootRequired -Path $failureRepairLog)
    )
    $safeHoldStages = @("HdrGateWaitingForPhysicalReenumeration", "HdrGateWaitingForWindowsRestart")
    $gateIsSafe = [bool](
        ($safeHoldStages -contains [string]$maintenanceState.Stage) -and
        $maintenanceState.RequiresPhysicalReenumeration -eq $true -and
        $maintenanceState.Resolution.Current5K -eq $true -and
        $maintenanceState.Resolution.FiveK60Enumerated -eq $true -and
        $maintenanceState.Hdr.HdrUnsupported -eq $true -and
        $maintenanceState.Hdr.HdrSupported -eq $false -and
        $maintenanceState.Hdr.HdrActive -eq $false -and
        $failureRebootRequired
    )
    $healthyRecord = $maintenanceState.Resolution.Current5K -eq $true -and $maintenanceState.Resolution.FiveK60Enumerated -eq $true -and
        $maintenanceState.Hdr.HdrSupported -eq $true -and $maintenanceState.Hdr.HdrActive -eq $true -and
        $maintenanceState.Hdr.HdrUnsupported -eq $false -and $maintenanceState.RequiresPhysicalReenumeration -eq $false -and
        $maintenanceState.Stage -eq 'CodeZeroAlreadyHealthy' -and $maintenanceState.Action -eq 'Complete'
    $stateMatches = $liveVideoReady -and (($live.HdrActiveAndSupported -and $healthyRecord) -or ($live.HdrUnsupportedAndInactive -and $gateIsSafe))
    $detail = if ($stateMatches) { "maintenance stage '$($maintenanceState.Stage)' matches the current XDR readback" }
        else { "maintenance stage '$($maintenanceState.Stage)' does not describe a verified current healthy pipeline or an evidenced safe hold" }
    $results.Add((New-GuardResult -Name "runtime:maintenance-matches-current-xdr" -Passed $stateMatches -Detail $detail -Data @{ Maintenance=$maintenanceState; Current=$live })) | Out-Null
}
else {
    $results.Add((New-GuardResult -Name "runtime:maintenance-matches-current-xdr" -Passed $false -Detail "maintenance state missing" -Data @{ Path = $maintenanceStatePath })) | Out-Null
}

$results.Add((New-GuardResult -Name "runtime:brightness-workers-running" -Passed $brightnessWorkersReady -Detail "manager, mirror, and brightness bridge PID files point to live processes" -Data @{
    Manager = $managerPid
    SystemBrightnessMirror = $mirrorPid
    BrightnessKeyBridge = $bridgePid
})) | Out-Null

$healthy = $liveVideoReady -and $live.HdrActiveAndSupported -and $brightnessWorkersReady
$holding = $liveVideoReady -and $live.HdrUnsupportedAndInactive -and $gateIsSafe -and $brightnessWorkersReady
$liveDetail = if ($healthy) { "verified current 5K60, HDR active and HID brightness $($live.Brightness)%" }
    elseif ($holding) { "verified current 5K60 and HID brightness $($live.Brightness)% while waiting for HDR support" }
    elseif ($live.Error) { $live.Error }
    else { "live XDR mode, HDR capability, worker state or hold evidence did not validate (mode=$($live.Mode))" }
$results.Add((New-GuardResult -Name "runtime:current-xdr-output-and-brightness" -Passed ($healthy -or $holding) -Detail $liveDetail -Data $live)) | Out-Null

$resultArray = @()
foreach ($result in $results) {
    $resultArray += $result
}

$failed = @($resultArray | Where-Object { -not $_.Passed })
$failedArray = @()
foreach ($result in $failed) {
    $failedArray += $result
}

$report = New-Object psobject
$report | Add-Member -NotePropertyName Version -NotePropertyValue 1
$report | Add-Member -NotePropertyName UpdatedAt -NotePropertyValue ((Get-Date).ToString("o"))
$report | Add-Member -NotePropertyName Passed -NotePropertyValue ([bool]($failedArray.Count -eq 0))
$report | Add-Member -NotePropertyName InstallRoot -NotePropertyValue $InstallRoot
$report | Add-Member -NotePropertyName SourceRoot -NotePropertyValue $SourceRoot
$report | Add-Member -NotePropertyName ReportPath -NotePropertyValue $ReportPath
$report | Add-Member -NotePropertyName Results -NotePropertyValue $resultArray
$report | Add-Member -NotePropertyName Failed -NotePropertyValue $failedArray

$report | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $ReportPath -Encoding ascii -ErrorAction SilentlyContinue

Write-Host ("Offline maintenance guard report: {0}" -f $ReportPath)
foreach ($result in $results) {
    $status = if ($result.Passed) { "PASS" } else { "FAIL" }
    Write-Host ("[{0}] {1} - {2}" -f $status, $result.Name, $result.Detail)
}

if ($failedArray.Count -gt 0) {
    exit 1
}

exit 0
