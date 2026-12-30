function Get-StudioDisplayXdrCyclePhysicalDevices {
    $usb = @(Get-PnpDevice -PresentOnly -Class USB -ErrorAction Stop)
    $routers = @($usb | Where-Object {
        $_.InstanceId -match '^USB4\\VID_8087&PID_5786\\[\w&.-]+$' -and
        $_.FriendlyName -match '\bApple\s*-\s*Studio Display XDR\s*$'
    })
    if ($routers.Count -ne 1) { throw "Expected one present Apple Studio Display XDR USB4 device router; found $($routers.Count)." }
    $router = $routers[0]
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

function Get-StudioDisplayXdrCycleRouter {
    (Get-StudioDisplayXdrCyclePhysicalDevices).RouterInstanceId
}

function Get-StudioDisplayXdrCycleScope {
    param([Parameter(Mandatory = $true)][string]$ExpectedAdapter)

    $physical = Get-StudioDisplayXdrCyclePhysicalDevices
    $xdr = Get-StudioDisplayScopedXdrConnection -ExpectedAdapter $ExpectedAdapter
    if (-not $xdr -or $xdr.UsbPresent -ne $true) {
        throw "The XDR is no longer the sole verified active display with its USB endpoint present."
    }
    if ($xdr.AvailableInternalTargetCount -ne 1 -or -not $xdr.InternalTargetKey) {
        throw "Windows must expose exactly one available built-in panel to extend the XDR desktop."
    }
    $validation = [StudioDisplayHdrSdrNative]::SetXdrExtendedByTargets($xdr.StudioTargetKey, $xdr.InternalTargetKey, $true)
    if ($validation -ne 0) { throw "Windows could not validate a desktop extended to these two targets (Win32 $validation)." }
    [pscustomobject]@{
        ExpectedAdapter = $ExpectedAdapter
        TargetKey = $xdr.StudioTargetKey
        MonitorDevicePath = $xdr.StudioMonitorDevicePath
        InternalTargetKey = $xdr.InternalTargetKey
        RouterInstanceId = $physical.RouterInstanceId
        UsbInstanceId = $physical.UsbInstanceId
        OriginalMonitorDevicePath = $xdr.StudioMonitorDevicePath
        RecheckPhysical = $false
    }
}

function Get-StudioDisplayXdrRecoveryConnection {
    param([Parameter(Mandatory = $true)]$Scope, [switch]$AllowOtherTopology, [switch]$VerifyPhysical)

    $s = Get-StudioDisplayConnectionSnapshot
    if (-not ($s.Known -and $s.StudioAvailable -and $s.UsbPresent -eq $true -and $s.StudioTargetKey -and $s.StudioMonitorDevicePath)) {
        $Scope.RecheckPhysical = $true
        return
    }
    if (-not $s.CanSwitch -or ($s.AvailableInternalTargetCount -gt 0 -and $s.InternalTargetKey -ne $Scope.InternalTargetKey)) {
        throw [OperationCanceledException]::new('A different internal panel or an additional external display is present.')
    }

    $remapped = $s.StudioTargetKey -ne $Scope.TargetKey -or $s.StudioMonitorDevicePath -ne $Scope.MonitorDevicePath
    if ($remapped -or $Scope.RecheckPhysical -or $VerifyPhysical) {
        # Hybrid graphics may switch GPU LUID and target ID while the same physical
        # display is connected. Corroborate its PnP monitor, router, USB serial and panel.
        if ($s.InternalTargetKey -ne $Scope.InternalTargetKey) { return }
        $physical = Get-StudioDisplayXdrCyclePhysicalDevices
        if ($physical.RouterInstanceId -ne $Scope.RouterInstanceId -or $physical.UsbInstanceId -ne $Scope.UsbInstanceId) {
            throw [OperationCanceledException]::new('The XDR USB serial or device-router instance changed.')
        }
        $instance = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $s.StudioMonitorDevicePath
        $sameInterface = $s.StudioMonitorDevicePath -in @($Scope.OriginalMonitorDevicePath, $Scope.MonitorDevicePath)
        if (-not $sameInterface -and $instance -notmatch '^DISPLAY\\APPAE3A\\') {
            throw [OperationCanceledException]::new('An unfamiliar fallback monitor replaced the pinned XDR interface.')
        }
        $check = Get-StudioDisplayConnectionSnapshot
        if (-not ($check.Known -and $check.CanSwitch -and $check.UsbPresent -eq $true -and
                $check.InternalTargetKey -eq $Scope.InternalTargetKey -and $check.StudioTargetKey -eq $s.StudioTargetKey -and
                $check.StudioMonitorDevicePath -eq $s.StudioMonitorDevicePath)) {
            $Scope.RecheckPhysical = $true
            return
        }
        $s = $check
        $Scope.TargetKey = $s.StudioTargetKey
        $Scope.ExpectedAdapter = $s.StudioTargetKey -replace ':\d+$', ''
        $Scope.MonitorDevicePath = $s.StudioMonitorDevicePath
        $Scope.RecheckPhysical = $false
    }
    if ($AllowOtherTopology -or ($s.ExternalOnly -and $s.StudioActive -and $s.StudioSourceName)) { return $s }
}

function Wait-StudioDisplayXdrCycleTopology {
    param($Scope, [switch]$Extended, [switch]$RestoreExternal, [int]$TimeoutSeconds = 15)

    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previousKey = $null
    $stableSamples = 0
    $requiredSamples = if ($RestoreExternal) { 6 } else { 2 }
    $restoreAttempts = 0
    $lastRestorePoll = -4
    $poll = 0
    $code = $null
    do {
        $poll++
        $s = $null
        try { $s = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -AllowOtherTopology }
        catch [OperationCanceledException] { throw }
        catch { Write-Verbose "Waiting for the CCD and PnP observations to agree: $($_.Exception.Message)" }
        if ($s) {
            $correct = if ($Extended) {
                $s.ExtendedToInternal -and $s.InternalTargetKey -eq $Scope.InternalTargetKey
            } else { $s.ExternalOnly -and $s.StudioActive }
            if ($correct -and $s.StudioMonitorDevicePath) {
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
        Start-Sleep -Milliseconds 500
    } while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds)
    throw "The XDR display topology did not settle within $TimeoutSeconds seconds. External restore attempts=$restoreAttempts, last CCD result=$code."
}

function Send-StudioDisplayXdrGraphicsRefresh {
    if (-not ('StudioDisplayXdrGraphicsRefresh' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class StudioDisplayXdrGraphicsRefresh {
    [StructLayout(LayoutKind.Sequential)]
    private struct Keyboard { public ushort Key, Scan; public uint Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Mouse { public int X, Y; public uint Data, Flags, Time; public UIntPtr Extra; }
    [StructLayout(LayoutKind.Explicit)]
    private struct Data { [FieldOffset(0)] public Keyboard Keyboard; [FieldOffset(0)] public Mouse Mouse; }
    [StructLayout(LayoutKind.Sequential)]
    private struct Input { public uint Type; public Data Data; }
    [DllImport("user32.dll", SetLastError=true)]
    private static extern uint SendInput(uint count, Input[] events, int size);
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    public static void Send() {
        ushort[] chord = { 0x5B, 0x11, 0x10, 0x42 }; // Win, Ctrl, Shift, B
        foreach (int key in new int[] { 0x5B, 0x5C, 0x11, 0x10, 0x12, 0x42 }) {
            if (GetAsyncKeyState(key) < 0) throw new InvalidOperationException("A modifier or B key is held down.");
        }
        Input[] events = new Input[8];
        for (int i = 0; i < 8; i++) {
            events[i].Type = 1;
            events[i].Data.Keyboard.Key = chord[i < 4 ? i : 7 - i];
            events[i].Data.Keyboard.Flags = i < 4 ? 0u : 2u;
        }
        int size = Marshal.SizeOf(typeof(Input));
        uint sent = SendInput(8, events, size);
        if (sent != 8) {
            int error = Marshal.GetLastWin32Error();
            if (sent > 0) {
                int held = (int)Math.Min(sent, 8u - sent);
                Input[] release = new Input[held];
                Array.Copy(events, 8 - held, release, 0, held);
                SendInput((uint)held, release, size);
            }
            throw new InvalidOperationException("Sending the graphics refresh shortcut failed (Win32 " + error + ").");
        }
    }
}
'@ -ErrorAction Stop
    }
    [StudioDisplayXdrGraphicsRefresh]::Send()
}

function Invoke-StudioDisplayXdrCyclePnp {
    param([ValidateSet('restart-device','scan-devices')][string]$Action, [string]$InstanceId, [scriptblock]$Log)

    $exe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    $arguments = if ($Action -eq 'scan-devices') { '/scan-devices', '/instanceid', $InstanceId } else { '/restart-device', $InstanceId }
    $output = @(& $exe @arguments)
    $code = $LASTEXITCODE
    [void](& $Log "XDR link cycle: pnputil /$Action target=$InstanceId result=$code output=$($output -join ' ')")
    return $code
}

function Invoke-StudioDisplayXdrLinkCycle {
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'Adapter')][string]$ExpectedAdapter,
        [Parameter(Mandatory = $true, ParameterSetName = 'Scope')]$Scope,
        [Parameter(Mandatory = $true)][scriptblock]$CheckHdr,
        [Parameter(Mandatory = $true)][scriptblock]$Log
    )

    $result = [pscustomobject]@{ Status = 'ScopeLost'; Detail = ''; RouterRestarted = $false; RouterExitCode = $null; Scope = $Scope }
    $restoreNeeded = $false
    try {
        if (-not $Scope) { $Scope = Get-StudioDisplayXdrCycleScope -ExpectedAdapter $ExpectedAdapter }
        $result.Scope = $Scope
        $xdr = Get-StudioDisplayXdrRecoveryConnection -Scope $scope -VerifyPhysical
        if (-not $xdr) { throw "The XDR path changed before the display cycle." }
        if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }

        $result.Status = 'Failed'
        [void](& $Log "XDR topology: external target=$($scope.TargetKey); extending to built-in target=$($scope.InternalTargetKey).")
        $restoreNeeded = $true
        $code = [StudioDisplayHdrSdrNative]::SetXdrExtendedByTargets($scope.TargetKey, $scope.InternalTargetKey, $false)
        if ($code -ne 0) { throw "Extending the XDR desktop failed (Win32 $code)." }
        $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -Extended
        [void](& $Log "XDR topology: extended desktop verified; restoring the XDR-only desktop.")
        $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal
        $restoreNeeded = $false
        if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }

        if (-not (Get-StudioDisplayScopedXdrConnection -ExpectedTargetKey $xdr.StudioTargetKey -ExpectedMonitorDevicePath $xdr.StudioMonitorDevicePath)) {
            throw "The display path changed before the graphics refresh."
        }
        [void](& $Log "XDR graphics: sending Win+Ctrl+Shift+B on the verified XDR-only desktop.")
        $restoreNeeded = $true
        Send-StudioDisplayXdrGraphicsRefresh
        Start-Sleep -Seconds 5
        $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal
        $restoreNeeded = $false
        if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }

        # The historical cycle restarted the fallback monitor, then the video-link router.
        # Allow Windows to adopt the native Apple identity as soon as it appears.
        $monitor = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $xdr.StudioMonitorDevicePath
        if ($monitor -match '^DISPLAY\\MS_0001\\') {
            $restoreNeeded = $true
            $restart = Restart-StudioDisplayXdrMonitor -ExpectedTargetKey $xdr.StudioTargetKey -ExpectedMonitorDevicePath $xdr.StudioMonitorDevicePath
            [void](& $Log "XDR fallback monitor: instance=$($restart.InstanceId) result=$($restart.ExitCode)")
            if ($restart.ExitCode -ne 0) { throw "The scoped XDR monitor restart returned $($restart.ExitCode)." }
            [void](Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -InstanceId $restart.InstanceId -Log $Log)
            $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal
            $restoreNeeded = $false
            if (& $CheckHdr $xdr) { $result.Status = 'HdrReady'; return $result }
        }

        $router = $scope.RouterInstanceId
        if (-not (Get-StudioDisplayXdrRecoveryConnection -Scope $scope -VerifyPhysical)) {
            throw "The XDR or its USB4 device router changed before the router restart."
        }
        $restoreNeeded = $true
        $result.RouterExitCode = Invoke-StudioDisplayXdrCyclePnp -Action restart-device -InstanceId $router -Log $Log
        $result.RouterRestarted = $result.RouterExitCode -eq 0
        if (-not $result.RouterRestarted) { throw "XDR USB4 device-router restart returned $($result.RouterExitCode)." }
        Start-Sleep -Seconds 10
        # Scan only the exact original device router. It can still be returning at this point.
        [void](Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -InstanceId $router -Log $Log)
        $xdr = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 30
        $restoreNeeded = $false
        if (& $CheckHdr $xdr) { $result.Status = 'HdrReady' } else { $result.Status = 'CycleComplete' }
    }
    catch [OperationCanceledException] {
        $result.Status = 'ScopeLost'
        $result.Detail = $_.Exception.Message
        [void](& $Log "XDR link cycle lost the physical target: $($result.Detail)")
    }
    catch {
        $result.Detail = $_.Exception.Message
        [void](& $Log "XDR link cycle stopped: $($result.Detail)")
    }
    finally {
        if ($restoreNeeded -and $scope) {
            try { $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 10 }
            catch {
                $result.Detail += " External topology restoration: $($_.Exception.Message)"
                [void](& $Log $result.Detail)
            }
        }
    }
    return $result
}
