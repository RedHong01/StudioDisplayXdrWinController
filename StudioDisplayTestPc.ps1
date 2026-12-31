# A simulated PC with a Studio Display XDR for the tests: the lid, the display link, the monitor identity, HDR, the
# brightness and the brightness services. Its clock moves only with Start-Sleep and with simulated work, so a repair
# of several minutes takes a moment. Dot-source this file, load the code under test, then call New-TestPc.

# Returns the source text of a script's functions, so that a test can run them without starting the script. A name
# that does not exist is an error; without names, every function is returned.
function Get-FunctionSource {
    param([Parameter(Mandatory = $true)][string]$Path, [string[]]$Name, [string[]]$Except)

    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
    $functions = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    foreach ($missing in @(@($Name) + $Except | Where-Object { $_ -and $_ -notin $functions.Name })) { throw "Missing function $missing in $Path" }
    $functions | Where-Object { (-not $Name -or $_.Name -in $Name) -and $_.Name -notin $Except } | ForEach-Object { $_.Extent.Text }
}

if (-not ("StudioDisplayHdrSdrNative" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

// Stands in for the display API of StudioDisplayHid.ps1.
public static class StudioDisplayHdrSdrNative {
    public static Func<string, object> Modes;
    public static Func<string, int, int, int, bool> Accepts;
    public static Func<string, string, bool, int> Extend;
    public static object GetDisplayModes(string deviceName) { return Modes(deviceName); }
    public static bool AcceptsDisplayMode(string deviceName, int width, int height, int refreshRate) { return Accepts(deviceName, width, height, refreshRate); }
    public static int SetXdrExtendedByTargets(string xdrKey, string internalKey, bool validateOnly) { return Extend(xdrKey, internalKey, validateOnly); }
}

// A registry of its own in a file. It needs no administrator rights and leaves nothing behind in Windows.
public static class StudioDisplayTestHive {
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int RegLoadAppKeyW(string file, out SafeRegistryHandle key, int access, int options, int reserved);
    public static RegistryKey Load(string file) {
        SafeRegistryHandle handle;
        int error = RegLoadAppKeyW(file, out handle, 0xF003F, 0, 0);
        if (error != 0) throw new System.ComponentModel.Win32Exception(error);
        return RegistryKey.FromHandle(handle);
    }
}
"@
}

function New-TestPc {
    param([hashtable]$Change = @{})

    $script:pc = @{
        Now = [DateTime]"2026-12-30T09:00:00"
        BootTime = [DateTime]"2026-12-20T14:00:00"
        StartTime = [DateTime]"2026-12-20T14:00:00"
        Events = New-Object System.Collections.Generic.List[object]
        Actions = New-Object System.Collections.Generic.List[string] # everything that changed the display

        ScreenLit = $true
        Locked = $false
        DesktopCovered = $false # by the PIN page or a UAC prompt; Windows then refuses to change the layout, the mode and HDR
        LidOpen = $false
        OtherExternal = $false  # another external display is lit
        OtherDark = $false      # another external display is connected but dark
        LayoutKnown = $true
        Plugged = $true
        Link = $true            # Windows shows a picture path to the XDR
        NoPicture = $false      # that path is missing although the display's USB devices are there
        Router = $true          # Windows shows the display's USB4 router
        Desktop = "External"    # External, Internal or Extended
        Adapter = "00000000:000173CB"
        MonitorPresent = $true
        Monitor = "MS_0001"     # the generic identity, or the display's own: APPAE3A
        DriverInstalled = $true # this project's driver for the generic identity

        ModeKnown = $true
        Mode = "5120x2880@60"
        FiveK60Listed = $true
        FiveK60Accepted = $true
        ColorKnown = $true
        HdrSupported = $true
        HdrActive = $true
        BrightnessReadable = $true
        PanelLevel = 60         # the brightness of the built-in panel
        PanelHold = @{}         # the panel's own level while the mirror rests it at another one
        PowerPlan = "plan"

        # What the PC does. AfterRouterRestart lists the changes after the first, second ... restart.
        PnpSeconds = 1          # how long a device operation takes; pnputil is ended after 45
        PnpBusy = $false        # one is under way, and nothing calls it back
        LookIsFree = $false     # reading the connection does not move the clock now
        DuringTool = $null      # what the repair does every other second while one of its tools runs
        RouterRestarts = 0
        RouterExitCode = 0
        AfterRouterRestart = @(@{})
        AfterMonitorRestart = @{}
        AfterMonitorRemoval = @{}
        AfterScan = @{}
        AfterDriver = @{}
        AfterModeInRegistry = @{}
        AfterUsbRepair = @{}
        UsbRepairExitCode = 0
        RepairCrash = $false    # the repair ends without a result
        HdrSwitchWorks = $true
        ExternalModeWorks = $true
        AfterExternalMode = @{}
        LinkSeconds = 12        # how long the picture is away after a restart of the router
        RouterSeconds = 5       # and how long the router itself
        LinkReturns = $null     # the planned end of that

        Workers = @{ SystemBrightnessMirror = $true; BrightnessKeyBridge = $true }
        Mutexes = @("StudioDisplayManager")
    }
    foreach ($name in $Change.Keys) {
        if (-not $pc.ContainsKey($name)) { throw "The simulated PC has no $name." }
        $pc[$name] = $Change[$name]
    }

    [StudioDisplayHdrSdrNative]::Modes = {
        param($deviceName)
        if ($pc.ModeKnown -and $pc.Mode -match '^(\d+)x(\d+)@(\d+)$') {
            [pscustomobject]@{
                Width = [int]$Matches[1]; Height = [int]$Matches[2]; RefreshRate = [int]$Matches[3]
                FiveKRefreshRates = [int[]]@(if ($pc.FiveK60Listed) { 60 })
            }
        }
    }
    [StudioDisplayHdrSdrNative]::Accepts = { param($deviceName, $width, $height, $refreshRate) $pc.FiveK60Accepted -and -not $pc.DesktopCovered }
    [StudioDisplayHdrSdrNative]::Extend = {
        param($xdrKey, $internalKey, $validateOnly)
        if ($pc.DesktopCovered) { return 5 }
        if (-not $pc.LidOpen) { return 87 }
        if (-not $validateOnly) {
            $pc.Actions.Add("extended desktop")
            $pc.Desktop = "Extended"
        }
        return 0
    }
}

# --- time
function Step-TestPc {
    param([double]$Seconds)

    if ($pc.DuringTool) {
        # Everything that this step runs sees the variables here, so their names must not be those of a test.
        $stepToolHook = $pc.DuringTool
        $pc.DuringTool = $null
        try {
            for ($stepSecondsLeft = $Seconds; $stepSecondsLeft -gt 0; $stepSecondsLeft -= 2) {
                Step-TestPc -Seconds ([Math]::Min(2, $stepSecondsLeft))
                & $stepToolHook
            }
        }
        finally { $pc.DuringTool = $stepToolHook }
        return
    }

    $end = $pc.Now.AddSeconds($Seconds)
    while ($true) {
        $next = $null
        foreach ($planned in $pc.Events) { if ($planned.At -le $end -and (-not $next -or $planned.At -lt $next.At)) { $next = $planned } }
        if (-not $next) { break }
        [void]$pc.Events.Remove($next)
        if ($next.At -gt $pc.Now) { $pc.Now = $next.At }
        & $next.Action $next.Argument
    }
    # An event can take longer than this step, for example a repair that runs next to the tray.
    if ($pc.Now -lt $end) { $pc.Now = $end }
}
# Lets something happen later, for example the user unplugging the display during a repair, and returns the event.
function Add-TestEvent {
    param([double]$InSeconds, [scriptblock]$Action, [object]$Argument)
    $new = [pscustomobject]@{ At = $pc.Now.AddSeconds($InSeconds); Action = $Action; Argument = $Argument }
    $pc.Events.Add($new)
    $new
}
function Get-Date { param([string]$Format) if ($Format) { $pc.Now.ToString($Format) } else { $pc.Now } }
function Start-Sleep { param([double]$Seconds, [double]$Milliseconds) Step-TestPc -Seconds ($Seconds + $Milliseconds / 1000) }
function Get-StudioDisplayBootTime { $pc.BootTime }
function Get-StudioDisplayStartTime { $pc.StartTime }

# --- what Windows does
function Set-TestPcState {
    param([hashtable]$Change)
    foreach ($name in $Change.Keys) { $pc[$name] = $Change[$name] }
}
function Restart-TestRouter {
    $pc.Actions.Add("router restart")
    if ($pc.RouterExitCode -ne 0) { return $pc.RouterExitCode }
    $pc.RouterRestarts++
    $pc.Link = $pc.Router = $false
    $change = @{ Link = $true; MonitorPresent = $true }
    $after = $pc.AfterRouterRestart[[Math]::Min($pc.RouterRestarts, $pc.AfterRouterRestart.Count) - 1]
    foreach ($name in $after.Keys) { $change[$name] = $after[$name] }
    [void]$pc.Events.Remove($pc.LinkReturns)
    $null = Add-TestEvent -InSeconds ([Math]::Min($pc.RouterSeconds, $pc.LinkSeconds)) -Action { $pc.Router = $true }
    $pc.LinkReturns = Add-TestEvent -InSeconds $pc.LinkSeconds -Action { param($Change) Set-TestPcState -Change $Change } -Argument $change
    return 0
}
function Invoke-StudioDisplayPnpUtil {
    param([string]$Arguments, [scriptblock]$EachSecond, [int]$TimeoutSeconds = 45)
    if ($Arguments -notmatch '^/(restart-device|remove-device|scan-devices)(?: (?:/instanceid )?"([^"]+)")?$') { throw "Unexpected call of pnputil: $Arguments" }
    $action, $instance = $Matches[1], $Matches[2]
    $pc.PnpBusy = $true
    try {
        for ($second = 1; $second -le [Math]::Min($pc.PnpSeconds, $TimeoutSeconds); $second++) {
            Step-TestPc -Seconds 1
            if ($EachSecond) { $null = & $EachSecond }
        }
        [pscustomobject]@{ ExitCode = if ($pc.PnpSeconds -gt $TimeoutSeconds) { 1460 } else { Invoke-TestPnp -Action $action -Instance $instance }; Output = @() }
    }
    finally { $pc.PnpBusy = $false }
}
function Invoke-TestPnp {
    # What an operation of pnputil does. Returns the exit code.
    param([string]$Action, [string]$Instance)

    switch -Regex ("$Action $Instance") {
        '^restart-device USB4\\' { return Restart-TestRouter }
        '^restart-device DISPLAY\\' {
            $pc.Actions.Add("monitor restart")
            Set-TestPcState -Change $pc.AfterMonitorRestart
            return 0
        }
        '^remove-device DISPLAY\\' {
            $pc.Actions.Add("monitor removal")
            $pc.MonitorPresent = $false
            return 0
        }
        '^scan-devices' {
            Set-TestPcState -Change $pc.AfterScan
            if (-not $pc.MonitorPresent -and $pc.Link) {
                $null = Add-TestEvent -InSeconds 1 -Action {
                    $pc.MonitorPresent = $true
                    Set-TestPcState -Change $pc.AfterMonitorRemoval
                }
            }
            return 0
        }
        default { throw "Unexpected device operation: $Action $Instance" }
    }
}

# --- what Windows reports
function Get-TestTarget { if ($pc.Monitor -eq "MS_0001") { 69 } else { 71 } }
function Get-TestMonitorInstance { "DISPLAY\$($pc.Monitor)\4&1A2B3C4D&0&UID$(Get-TestTarget)" }
function Get-StudioDisplayConnectionSnapshot {
    if (-not $pc.LookIsFree) { Step-TestPc -Seconds 0.01 }
    $available = $pc.LayoutKnown -and $pc.Plugged -and $pc.Link -and $pc.MonitorPresent -and -not $pc.NoPicture
    $studioActive = $available -and $pc.Desktop -ne "Internal"
    $internalActive = $pc.LayoutKnown -and $pc.LidOpen -and ($pc.Desktop -ne "External" -or -not $available)
    $target = if ($available) { "$($pc.Adapter):$(Get-TestTarget)" }
    [pscustomobject]@{
        Known = $pc.LayoutKnown
        StudioActive = $studioActive
        StudioAvailable = $available
        InternalActive = $internalActive
        ExternalOnly = $studioActive -and -not $internalActive -and -not $pc.OtherExternal
        CanSwitch = $available -and -not ($pc.OtherExternal -or $pc.OtherDark)
        UsbPresent = $pc.Plugged -and $pc.Link
        AvailableInternalTargetCount = [int]$pc.LidOpen
        InternalTargetKey = $(if ($pc.LidOpen) { "00000000:00016086:7" })
        ExtendedToInternal = $studioActive -and $internalActive
        ActiveAvailableTargetCount = [int]$studioActive + [int]$internalActive + [int]$pc.OtherExternal
        StudioTargetKey = $target
        StudioSourceName = $(if ($studioActive) { "\\.\DISPLAY1" })
        StudioMonitorDevicePath = $(if ($available) { "\\?\DISPLAY#$($pc.Monitor)#4&1a2b3c4d&0&UID$(Get-TestTarget)#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}" })
        Signature = "$target/$($pc.Desktop)/$($pc.LidOpen)/$($pc.OtherExternal)/$($pc.OtherDark)"
        CcdStatus = if ($pc.LayoutKnown) { 0 } else { 31 }
        UsbStatus = 0
    }
}
function Resolve-StudioDisplayMonitorInstanceId {
    param([string]$DevicePath)
    if ($DevicePath -match '^\\\\\?\\DISPLAY#([^#]+)#([^#]+)#') { "DISPLAY\$($Matches[1])\$($Matches[2].ToUpperInvariant())" }
}
function Get-StudioDisplayScopedXdrColor {
    param($Connection)
    if (-not $pc.ColorKnown -or $Connection.StudioTargetKey -ne "$($pc.Adapter):$(Get-TestTarget)") { return }
    [pscustomobject]@{
        HighDynamicRangeSupported = $pc.HdrSupported
        ActiveColorMode = "DISPLAYCONFIG_ADVANCED_COLOR_MODE_$(if ($pc.HdrActive) { 'HDR' } else { 'WCG' })"
        WideColorUserEnabled = $true
        SdrWhiteLevelNits = 240
        RawFlags = 0
    }
}
function Get-StudioDisplayBrightnessPercent {
    if (-not ($pc.Plugged -and $pc.Link -and $pc.BrightnessReadable)) { throw "The XDR does not answer." }
    50
}
function Get-InternalPanelBrightness { [pscustomobject]@{ Percent = $pc.PanelLevel } }
function Set-InternalPanelBrightness { param([int]$Percent) $pc.PanelLevel = $Percent }
function Read-InternalPanelHold { $pc.PanelHold }
function Get-ActivePowerPlan { $pc.PowerPlan }
function Get-StudioDisplayMonitorIdentity {
    param($Connection)
    $instance = if ($Connection.StudioMonitorDevicePath) { Get-TestMonitorInstance } else { "" }
    $fallback = $instance -like 'DISPLAY\MS_0001\*'
    [pscustomobject]@{
        Known = [bool]$instance; InstanceId = $instance; IsFallback = $fallback
        NeedsDriver = $fallback -and -not $pc.DriverInstalled; Summary = "monitor $instance"
    }
}
function Get-PnpDevice {
    param([switch]$PresentOnly, [string]$Class, [string[]]$InstanceId)
    $devices = @(
        if ($pc.Plugged -and $pc.Router) {
            [pscustomobject]@{ InstanceId = "USB4\VID_8087&PID_5786\5&5E6F7A8B&0&1"; Class = "USB"; FriendlyName = "USB4 Router (2.0), Apple - Studio Display XDR"; Status = "OK"; Problem = "" }
            [pscustomobject]@{ InstanceId = "USB\VID_05AC&PID_1116\00001234-0123456789ABCDEF"; Class = "USB"; FriendlyName = "USB Composite Device"; Status = "OK"; Problem = "" }
        }
        # Another dock with the same Intel chip.
        [pscustomobject]@{ InstanceId = "USB4\VID_8087&PID_5786\5&5E6F7A8B&0&2"; Class = "USB"; FriendlyName = "USB4 Router (2.0), Contoso - TB5 Dock"; Status = "OK"; Problem = "" }
        if ($pc.Plugged -and $pc.Link -and $pc.MonitorPresent -and -not $pc.NoPicture) {
            [pscustomobject]@{ InstanceId = Get-TestMonitorInstance; Class = "Monitor"; FriendlyName = "XDR"; Status = "OK"; Problem = "" }
        }
    )
    $devices | Where-Object {
        $device = $_
        (-not $Class -or $device.Class -eq $Class) -and (-not $InstanceId -or @($InstanceId | Where-Object { $device.InstanceId -like $_ }))
    }
}
function Get-PnpDeviceProperty {
    param([string]$InstanceId, [string[]]$KeyName)
    foreach ($key in $KeyName) {
        $data = switch ($key) {
            "DEVPKEY_Device_Service" { "Usb4DeviceRouter" }
            "DEVPKEY_Device_CompatibleIds" { "USB4\DEVICE_ROUTER" }
            "DEVPKEY_Device_HardwareIds" { "USB4\VID_8087&PID_5786" }
            "DEVPKEY_Device_Parent" { "PCI\VEN_10DE&DEV_2C59\4&1C0A0B9&0&0008" }
        }
        [pscustomobject]@{ KeyName = $key; Data = $data }
    }
}
function Set-StudioDisplayExternalOnlyByTarget {
    param([string]$ExpectedKey, [switch]$ValidateOnly, [switch]$ForceApply)
    if ($pc.DesktopCovered) { return 5 }
    if (-not ($pc.Plugged -and $pc.Link)) { return 1169 }
    if (-not $ValidateOnly) { $pc.Desktop = "External" }
    return 0
}

# --- processes
function Test-StudioDisplayMutexHeld { param([string]$Name) $Name -in $pc.Mutexes }
function Test-StudioDisplayWorker { param([string[]]$Name, [string]$Root) -not @($Name | Where-Object { -not $pc.Workers[$_] }) }
function Stop-StudioDisplayWorker {
    param([string[]]$Name, [string]$Root)
    foreach ($worker in $Name) { $pc.Workers[$worker] = $false }
    $pc.Actions.Add("brightness services paused")
    $true
}
function Start-StudioDisplayWorker {
    param([string[]]$Name, [string]$Root)
    foreach ($worker in $Name) { $pc.Workers[$worker] = $true }
    $pc.Actions.Add("brightness services started")
    $true
}
