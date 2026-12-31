# Rebuilds the display link of the XDR. Dot-source it together with StudioDisplayHid.ps1. The caller holds the
# repair's mutex.

# Takes a repair that has to end early out of wherever it is. Whoever passes a cancelled operation on passes this one on
# as well.
if (-not ("StudioDisplayRepairStop" -as [type])) {
    Add-Type -TypeDefinition @"
public sealed class StudioDisplayRepairStop : System.OperationCanceledException
{
    public string Reason { get; private set; }
    public StudioDisplayRepairStop(string reason, string message) : base(message) { Reason = reason; }
}
"@
}

# Every wait calls the first of these and every device operation the second. Here they do nothing, for a caller that
# nobody stops. The integrated repair has its own: the first throws StudioDisplayRepairStop when the repair has to end,
# the second notes that the display can be away because of the repair itself.
function Invoke-StudioDisplayRepairCheckpoint {}
function Add-StudioDisplayRepairOutage {}

# Returns the display's USB4 device router. Its id is the one of the Intel chip inside, which other docks contain
# too, so the name that Windows takes from the display must match as well.
function Get-StudioDisplayXdrRouter {
    param([object[]]$UsbDevice = @(Get-PnpDevice -PresentOnly -Class USB -ErrorAction Stop))

    $routers = @($UsbDevice | Where-Object {
        $_.InstanceId -match '^USB4\\VID_8087&PID_5786\\[\w&.-]+$' -and
        $_.FriendlyName -match '\bApple\s*-\s*Studio Display XDR\s*$'
    })
    if ($routers.Count -ne 1) { throw "Expected one present Apple Studio Display XDR USB4 device router; found $($routers.Count)." }
    $routers[0]
}

function Get-StudioDisplayXdrCyclePhysicalDevices {
    $usb = @(Get-PnpDevice -PresentOnly -Class USB -ErrorAction Stop)
    $router = Get-StudioDisplayXdrRouter -UsbDevice $usb
    $props = @{}
    $keys = 'DEVPKEY_Device_Service', 'DEVPKEY_Device_CompatibleIds', 'DEVPKEY_Device_HardwareIds'
    foreach ($p in @(Get-PnpDeviceProperty -InstanceId $router.InstanceId -KeyName $keys -ErrorAction Stop)) {
        $props[$p.KeyName] = $p.Data
    }
    if ($props['DEVPKEY_Device_Service'] -ne 'Usb4DeviceRouter' -or
        'USB4\DEVICE_ROUTER' -notin $props['DEVPKEY_Device_CompatibleIds'] -or
        'USB4\VID_8087&PID_5786' -notin $props['DEVPKEY_Device_HardwareIds']) {
        throw "The XDR USB4 PnP device does not match the device-router service and hardware IDs."
    }
    $composites = @($usb | Where-Object { $_.InstanceId -match '^USB\\VID_05AC&PID_1116\\[\w&.-]+$' })
    if ($composites.Count -ne 1) { throw "Expected one present XDR USB composite identity; found $($composites.Count)." }
    [pscustomobject]@{ RouterInstanceId = $router.InstanceId; UsbInstanceId = $composites[0].InstanceId }
}

# Notes which display this repair works on: its USB serial number, its device router and its current path.
function Get-StudioDisplayXdrCycleScope {
    $physical = Get-StudioDisplayXdrCyclePhysicalDevices
    $xdr = Get-StudioDisplayScopedXdrConnection
    if (-not $xdr -or $xdr.UsbPresent -ne $true) {
        throw [OperationCanceledException]::new("The XDR is no longer the only lit display with its USB endpoint present.")
    }
    [pscustomobject]@{
        TargetKey = $xdr.StudioTargetKey
        MonitorDevicePath = $xdr.StudioMonitorDevicePath
        OriginalMonitorDevicePath = $xdr.StudioMonitorDevicePath
        RouterInstanceId = $physical.RouterInstanceId
        UsbInstanceId = $physical.UsbInstanceId
        RecheckPhysical = $false
    }
}

function Confirm-StudioDisplayXdrCycleDevices {
    param([Parameter(Mandatory = $true)]$Scope)

    $physical = Get-StudioDisplayXdrCyclePhysicalDevices
    if ($physical.RouterInstanceId -ne $Scope.RouterInstanceId -or $physical.UsbInstanceId -ne $Scope.UsbInstanceId) {
        throw [OperationCanceledException]::new('The XDR USB serial or device-router instance changed.')
    }
}

# Returns the current path of the display in the scope, or nothing while Windows is still rearranging. The lid
# may be opened or closed meanwhile, so the built-in panel does not matter here.
function Get-StudioDisplayXdrRecoveryConnection {
    param([Parameter(Mandatory = $true)]$Scope, [switch]$AllowOtherTopology, [switch]$VerifyPhysical)

    $s = Get-StudioDisplayConnectionSnapshot
    if (-not ($s.Known -and $s.StudioAvailable -and $s.UsbPresent -eq $true -and $s.StudioTargetKey -and $s.StudioMonitorDevicePath)) {
        $Scope.RecheckPhysical = $true
        return
    }
    if (-not $s.CanSwitch) { throw [OperationCanceledException]::new('Another external display is connected.') }

    $remapped = $s.StudioTargetKey -ne $Scope.TargetKey -or $s.StudioMonitorDevicePath -ne $Scope.MonitorDevicePath
    if ($remapped -or $Scope.RecheckPhysical -or $VerifyPhysical) {
        # Hybrid graphics may switch GPU LUID and target ID while the same physical display is connected.
        # Corroborate its PnP monitor, router and USB serial.
        Confirm-StudioDisplayXdrCycleDevices -Scope $Scope
        $instance = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $s.StudioMonitorDevicePath
        $sameInterface = $s.StudioMonitorDevicePath -in @($Scope.OriginalMonitorDevicePath, $Scope.MonitorDevicePath)
        if (-not $sameInterface -and $instance -notmatch '^DISPLAY\\APPAE3A\\') {
            throw [OperationCanceledException]::new('An unfamiliar fallback monitor replaced the pinned XDR interface.')
        }
        $check = Get-StudioDisplayConnectionSnapshot
        if (-not ($check.Known -and $check.CanSwitch -and $check.UsbPresent -eq $true -and
                $check.StudioTargetKey -eq $s.StudioTargetKey -and $check.StudioMonitorDevicePath -eq $s.StudioMonitorDevicePath)) {
            $Scope.RecheckPhysical = $true
            return
        }
        $s = $check
        $Scope.TargetKey = $s.StudioTargetKey
        $Scope.MonitorDevicePath = $s.StudioMonitorDevicePath
        $Scope.RecheckPhysical = $false
    }
    if ($AllowOtherTopology -or ($s.ExternalOnly -and $s.StudioActive -and $s.StudioSourceName)) { return $s }
}

# Waits until Windows keeps the desktop on the XDR alone, or on both displays with -Extended, and returns the
# path of the XDR. -RestoreExternal also asks Windows for the XDR-only desktop.
function Wait-StudioDisplayXdrCycleTopology {
    param([Parameter(Mandatory = $true)]$Scope, [switch]$Extended, [switch]$RestoreExternal, [int]$TimeoutSeconds = 15)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $previousKey = $null
    $stableSamples = 0
    $requiredSamples = if ($RestoreExternal) { 6 } else { 2 }
    $restoreAttempts = 0
    $lastRestorePoll = -4
    $poll = 0
    $code = $null
    do {
        Invoke-StudioDisplayRepairCheckpoint
        $poll++
        $s = $null
        try { $s = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -AllowOtherTopology }
        catch [OperationCanceledException] { throw }
        catch { Write-Verbose "Waiting for the CCD and PnP observations to agree: $($_.Exception.Message)" }
        if ($s) {
            $correct = if ($Extended) { $s.ExtendedToInternal } else { $s.ExternalOnly -and $s.StudioActive }
            if ($correct) {
                if ($previousKey -ne $s.StudioTargetKey) { $stableSamples = 0 }
                $previousKey = $s.StudioTargetKey
                $stableSamples++
                if ($stableSamples -ge $requiredSamples) { return $s }
            } else { $stableSamples = 0; $previousKey = $null }
            if ($RestoreExternal -and -not $correct -and $restoreAttempts -lt 3 -and $poll - $lastRestorePoll -ge 4) {
                $restoreAttempts++
                $lastRestorePoll = $poll
                $code = Set-StudioDisplayExternalOnlyByTarget -ExpectedKey $s.StudioTargetKey -ForceApply:($restoreAttempts -gt 1)
            }
        } else { $previousKey = $null; $stableSamples = 0 }
        $pausedAt = Get-Date
        Start-Sleep -Milliseconds 500
        # If this took half a minute, the PC has slept. The display needs its whole time again then.
        if ([Math]::Abs(((Get-Date) - $pausedAt).TotalSeconds) -gt 30) { $deadline = (Get-Date).AddSeconds($TimeoutSeconds) }
    } while ((Get-Date) -lt $deadline)
    throw "The XDR display topology did not settle within $TimeoutSeconds seconds. External restore attempts=$restoreAttempts, last CCD result=$code."
}

function Invoke-StudioDisplayXdrCyclePnp {
    param([ValidateSet('restart-device','scan-devices')][string]$Action, [string]$InstanceId, [scriptblock]$Log)

    $arguments = "/$Action"
    if ($InstanceId) { $arguments += "$(if ($Action -eq 'scan-devices') { ' /instanceid' }) `"$InstanceId`"" }
    $result = Invoke-StudioDisplayPnpUtil -Arguments $arguments -EachSecond { Add-StudioDisplayRepairOutage }
    $said = if ($result.ExitCode -eq 1460) { 'It did not answer in time and was ended.' } else { $result.Output -join ' ' }
    [void](& $Log "pnputil $arguments returned $($result.ExitCode). $said")
    return $result.ExitCode
}

# Extends the desktop to the built-in panel, which makes Windows set up the display path anew.
function Invoke-StudioDisplayXdrExtendStep {
    param($Scope, $Connection, [scriptblock]$Log)

    $target = $Connection.StudioTargetKey
    $panel = $Connection.InternalTargetKey
    foreach ($validateOnly in $true, $false) {
        $code = [StudioDisplayHdrSdrNative]::SetXdrExtendedByTargets($target, $panel, $validateOnly)
        if ($code -ne 0) { throw "Windows did not extend the desktop to the built-in panel (Win32 $code)." }
    }
    $null = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -Extended
    [void](& $Log "XDR topology: the desktop reached the built-in panel $panel and returns to the XDR.")
}

# Restarts the monitor device while Windows still uses the generic identity, so that it can read the display's own.
function Invoke-StudioDisplayXdrMonitorStep {
    param($Connection, [scriptblock]$Log)

    $monitor = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $Connection.StudioMonitorDevicePath
    if ($monitor -notmatch '^DISPLAY\\MS_0001\\') { return }
    $restart = Restart-StudioDisplayXdrMonitor -ExpectedTargetKey $Connection.StudioTargetKey -ExpectedMonitorDevicePath $Connection.StudioMonitorDevicePath `
        -EachSecond { Add-StudioDisplayRepairOutage }
    [void](& $Log "XDR fallback monitor: instance=$($restart.InstanceId) result=$($restart.ExitCode)")
    if ($restart.ExitCode -ne 0) { throw "The scoped XDR monitor restart returned $($restart.ExitCode)." }
    [void](Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -InstanceId $restart.InstanceId -Log $Log)
}

# Runs one rebuild. Status is HdrReady, CycleComplete, Failed, or ScopeLost when another display took over. Every
# time HDR came back, it did right after the restart of the display's USB4 device router. A problem in a step before
# that one is therefore only noted, even if it leaves the display without a picture.
function Invoke-StudioDisplayXdrLinkCycle {
    param(
        [Parameter(Mandatory = $true)]$Scope,
        [Parameter(Mandatory = $true)][scriptblock]$CheckHdr,
        [Parameter(Mandatory = $true)][scriptblock]$Log,
        [switch]$ExtendToPanel
    )

    $result = [pscustomobject]@{ Status = 'Failed'; Detail = ''; RouterRestarted = $false; RouterExitCode = $null }
    $restoreNeeded = $false
    try {
        $steps = @()
        $xdr = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -VerifyPhysical
        if ($xdr) {
            if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }
            if ($ExtendToPanel -and $xdr.InternalTargetKey) { $steps += 'desktop extension' }
            elseif ($ExtendToPanel) { [void](& $Log "XDR topology: no built-in panel is available, for example because the lid is closed. The desktop stays on the XDR.") }
            $steps += 'monitor restart'
        }
        foreach ($step in $steps) {
            $restoreNeeded = $true
            try {
                if ($step -eq 'monitor restart') { Invoke-StudioDisplayXdrMonitorStep -Connection $xdr -Log $Log }
                else { Invoke-StudioDisplayXdrExtendStep -Scope $Scope -Connection $xdr -Log $Log }
            }
            catch [OperationCanceledException] { throw }
            catch { [void](& $Log "XDR link cycle: the $step failed; going on without it. $($_.Exception.Message)") }
            try { $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal }
            catch [OperationCanceledException] { throw }
            catch { [void](& $Log "XDR link cycle: $($_.Exception.Message)"); break }
            $restoreNeeded = $false
            if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }
        }

        $router = $Scope.RouterInstanceId
        if (-not (Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -VerifyPhysical)) {
            [void](& $Log "XDR link cycle: Windows shows no settled picture path to the XDR. The restart of its router may bring it back.")
            Confirm-StudioDisplayXdrCycleDevices -Scope $Scope
        }
        $restoreNeeded = $true
        $result.RouterExitCode = Invoke-StudioDisplayXdrCyclePnp -Action restart-device -InstanceId $router -Log $Log
        $result.RouterRestarted = $result.RouterExitCode -eq 0
        if (-not $result.RouterRestarted) { throw "XDR USB4 device-router restart returned $($result.RouterExitCode)." }
        foreach ($second in 1..10) {
            Invoke-StudioDisplayRepairCheckpoint
            Start-Sleep -Seconds 1
        }
        # Scan only the exact original device router. It can still be returning at this point.
        [void](Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -InstanceId $router -Log $Log)
        $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 30
        $restoreNeeded = $false
        $result.Status = if (& $CheckHdr $xdr) { 'HdrReady' } else { 'CycleComplete' }
    }
    catch [OperationCanceledException] {
        if ($_.Exception -is [StudioDisplayRepairStop]) { throw }
        $result.Status = 'ScopeLost'
        $result.Detail = $_.Exception.Message
        [void](& $Log "XDR link cycle lost the physical target: $($result.Detail)")
    }
    catch {
        $result.Detail = $_.Exception.Message
        [void](& $Log "XDR link cycle stopped: $($result.Detail)")
    }
    finally {
        if ($restoreNeeded) {
            try { $null = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 10 }
            catch [StudioDisplayRepairStop] { [void](& $Log 'XDR link cycle: the end of the repair brings the desktop back.') }
            catch {
                $result.Detail = "$($result.Detail) External topology restoration: $($_.Exception.Message)".Trim()
                [void](& $Log $result.Detail)
            }
        }
    }
    return $result
}
