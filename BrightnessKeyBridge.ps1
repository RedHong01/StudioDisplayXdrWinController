[CmdletBinding()]
param(
    [switch]$EnableLogging,
    [switch]$CaptureF1F2BrightnessKeys,
    [switch]$SelfTestUp,
    [switch]$SelfTestDown,
    [ValidateRange(0,100)]
    [int]$StepPercent # 0: as the user has set it in the panel
)

$ErrorActionPreference = "Stop"

$bridgeRoot = $PSScriptRoot
$pidFile = Join-Path $bridgeRoot "BrightnessKeyBridge.pid"
$logPath = Join-Path $bridgeRoot "SystemBrightnessMirror.log" # The one log that the tray opens for the user.
$mutexName = "StudioDisplayBrightnessKeyBridge"
$coordinationRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared"
$suppressionFile = Join-Path $coordinationRoot "BrightnessKeySuppression.txt"
$xdrOwnsKeys = $false

Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $bridgeRoot "StudioDisplayState.ps1")
. (Join-Path $bridgeRoot "StudioDisplaySettings.ps1")
. (Join-Path $bridgeRoot "StudioDisplayHid.ps1")

function Write-BridgeLog {
    param([string]$Message)

    if ($EnableLogging) { Add-StudioDisplayLogLine -Path $logPath -Line "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff') $Message" }
}

function Invoke-BrightnessKey {
    param([bool]$Increase, [bool]$WindowsActsToo)

    if ($WindowsActsToo) {
        # Windows applies this key to a lit built-in panel, and then it is not meant for the XDR.
        $script:xdrOwnsKeys = Test-StudioDisplayOwnsBrightnessKeys -Previous $script:xdrOwnsKeys
        if (-not $script:xdrOwnsKeys) {
            return
        }

        # Windows also moves the level of a dark panel. Tell the mirror that this press is taken.
        if (-not (Test-Path $coordinationRoot)) {
            New-Item -ItemType Directory -Force -Path $coordinationRoot | Out-Null
        }
        # The mirror may be reading the file right now. Sharing it and writing the same length over the old line
        # never costs a press and never shows half a line.
        $line = "{0}|{1,-4}" -f [DateTime]::UtcNow.ToString("o"), $(if ($Increase) { "up" } else { "down" })
        $bytes = [Text.Encoding]::ASCII.GetBytes($line)
        $stream = New-Object IO.FileStream($suppressionFile, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::Write, [IO.FileShare]"ReadWrite, Delete")
        try { $stream.Write($bytes, 0, $bytes.Length) }
        finally { $stream.Dispose() }
    }

    $percent = if ($StepPercent) { $StepPercent } else { Get-StudioDisplayKeyStep -Root $bridgeRoot }
    $step = Step-StudioDisplayBrightness -Change $(if ($Increase) { $percent } else { -$percent })
    if ($step.To -ne $step.From) {
        Write-BridgeLog "Applied $($step.Control) brightness step: $($step.From)% -> $($step.To)%."
    }
}

$typeDefinition = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class BrightnessKeyBridge : NativeWindow, IDisposable
{
    private const int WM_INPUT = 0x00FF;
    private const uint RID_INPUT = 0x10000003;
    private const uint RIDI_PREPARSEDDATA = 0x20000005;
    private const uint RIM_TYPEKEYBOARD = 1;
    private const uint RIM_TYPEHID = 2;
    private const uint RIDEV_INPUTSINK = 0x00000100;
    private const ushort RI_KEY_BREAK = 0x0001;

    private const ushort USAGE_PAGE_GENERIC_DESKTOP = 0x01;
    private const ushort USAGE_KEYBOARD = 0x06;
    private const ushort USAGE_PAGE_CONSUMER = 0x0C;
    private const ushort USAGE_CONSUMER_CONTROL = 0x01;
    private const ushort USAGE_BRIGHTNESS_INCREMENT = 0x006F;
    private const ushort USAGE_BRIGHTNESS_DECREMENT = 0x0070;
    private const ushort VK_F1 = 0x70;
    private const ushort VK_F2 = 0x71;
    private const ushort VK_F14 = 0x7D;
    private const ushort VK_F15 = 0x7E;

    private readonly Dictionary<IntPtr, IntPtr> preparsedDataCache = new Dictionary<IntPtr, IntPtr>();
    private readonly Action<bool, bool> onBrightnessUsage; // increase, Windows acts on the key too
    private readonly Action<string> log;
    private readonly bool captureF1F2BrightnessKeys;

    private bool consumerIncreaseActive = false;
    private bool consumerDecreaseActive = false;
    private bool pressSeen = false;
    private bool lastPressIncreases = false;
    private int lastPressTime = 0;
    private bool keyboardF1Active = false;
    private bool keyboardF2Active = false;
    private bool keyboardF14Active = false;
    private bool keyboardF15Active = false;

    public BrightnessKeyBridge(Action<bool, bool> onBrightnessUsage, Action<string> log, bool captureF1F2BrightnessKeys)
    {
        this.onBrightnessUsage = onBrightnessUsage;
        this.log = log;
        this.captureF1F2BrightnessKeys = captureF1F2BrightnessKeys;

        CreateHandle(new CreateParams());
        RegisterRawInput();
        log("Brightness key bridge started.");
    }

    public void Dispose()
    {
        foreach (IntPtr pointer in preparsedDataCache.Values)
        {
            if (pointer != IntPtr.Zero)
            {
                Marshal.FreeHGlobal(pointer);
            }
        }

        preparsedDataCache.Clear();

        if (Handle != IntPtr.Zero)
        {
            DestroyHandle();
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_INPUT)
        {
            try
            {
                ProcessRawInput(m.LParam);
            }
            catch (Exception ex)
            {
                log("Raw input processing error: " + ex.Message);
            }
        }

        base.WndProc(ref m);
    }

    private void RegisterRawInput()
    {
        RAWINPUTDEVICE[] devices = new RAWINPUTDEVICE[]
        {
            new RAWINPUTDEVICE
            {
                usUsagePage = USAGE_PAGE_CONSUMER,
                usUsage = USAGE_CONSUMER_CONTROL,
                dwFlags = RIDEV_INPUTSINK,
                hwndTarget = Handle
            },
            new RAWINPUTDEVICE
            {
                usUsagePage = USAGE_PAGE_GENERIC_DESKTOP,
                usUsage = USAGE_KEYBOARD,
                dwFlags = RIDEV_INPUTSINK,
                hwndTarget = Handle
            }
        };

        if (!RegisterRawInputDevices(devices, (uint)devices.Length, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE))))
        {
            throw new InvalidOperationException("RegisterRawInputDevices failed.");
        }
    }

    private void ProcessRawInput(IntPtr rawInputHandle)
    {
        uint size = 0;
        uint headerSize = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
        uint result = GetRawInputData(rawInputHandle, RID_INPUT, IntPtr.Zero, ref size, headerSize);
        if (result == 0xFFFFFFFF || size == 0)
        {
            return;
        }

        IntPtr buffer = Marshal.AllocHGlobal((int)size);
        try
        {
            result = GetRawInputData(rawInputHandle, RID_INPUT, buffer, ref size, headerSize);
            if (result == 0xFFFFFFFF)
            {
                return;
            }

            RAWINPUTHEADER header = (RAWINPUTHEADER)Marshal.PtrToStructure(buffer, typeof(RAWINPUTHEADER));
            if (header.dwType == RIM_TYPEKEYBOARD)
            {
                IntPtr keyboardPointer = IntPtr.Add(buffer, Marshal.SizeOf(typeof(RAWINPUTHEADER)));
                RAWKEYBOARD keyboard = (RAWKEYBOARD)Marshal.PtrToStructure(keyboardPointer, typeof(RAWKEYBOARD));
                HandleKeyboardUsage(keyboard);
                return;
            }

            if (header.dwType != RIM_TYPEHID)
            {
                return;
            }

            IntPtr hidHeader = IntPtr.Add(buffer, Marshal.SizeOf(typeof(RAWINPUTHEADER)));
            int sizeHid = Marshal.ReadInt32(hidHeader, 0);
            int count = Marshal.ReadInt32(hidHeader, 4);
            IntPtr rawData = IntPtr.Add(hidHeader, 8);
            IntPtr preparsedData = GetPreparsedData(header.hDevice);

            if (preparsedData == IntPtr.Zero || sizeHid <= 0 || count <= 0)
            {
                return;
            }

            for (int index = 0; index < count; index++)
            {
                IntPtr report = IntPtr.Add(rawData, index * sizeHid);
                ushort[] usages = new ushort[16];
                uint usageLength = (uint)usages.Length;

                int status = HidP_GetUsages(
                    HIDP_REPORT_TYPE.HidP_Input,
                    USAGE_PAGE_CONSUMER,
                    0,
                    usages,
                    ref usageLength,
                    preparsedData,
                    report,
                    (uint)sizeHid);

                if (status < 0)
                {
                    continue;
                }

                bool sawBrightnessUsage = false;
                for (int usageIndex = 0; usageIndex < usageLength; usageIndex++)
                {
                    if (HandleConsumerUsage(usages[usageIndex], GetMessageTime()))
                    {
                        sawBrightnessUsage = true;
                    }
                }

                if (!sawBrightnessUsage)
                {
                    ReleaseConsumerBrightnessKeys();
                }
            }
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    private IntPtr GetPreparsedData(IntPtr deviceHandle)
    {
        if (deviceHandle == IntPtr.Zero)
        {
            return IntPtr.Zero;
        }

        IntPtr cached;
        if (preparsedDataCache.TryGetValue(deviceHandle, out cached))
        {
            return cached;
        }

        uint size = 0;
        uint result = GetRawInputDeviceInfo(deviceHandle, RIDI_PREPARSEDDATA, IntPtr.Zero, ref size);
        if (result == 0xFFFFFFFF || size == 0)
        {
            return IntPtr.Zero;
        }

        IntPtr buffer = Marshal.AllocHGlobal((int)size);
        result = GetRawInputDeviceInfo(deviceHandle, RIDI_PREPARSEDDATA, buffer, ref size);
        if (result == 0xFFFFFFFF)
        {
            Marshal.FreeHGlobal(buffer);
            return IntPtr.Zero;
        }

        preparsedDataCache[deviceHandle] = buffer;
        return buffer;
    }

    // Time is that of the message, not of now, because presses wait here while the display takes the last one.
    private bool HandleConsumerUsage(ushort usage, int time)
    {
        if (usage == USAGE_BRIGHTNESS_INCREMENT)
        {
            consumerDecreaseActive = false;
            if (!consumerIncreaseActive)
            {
                consumerIncreaseActive = true;
                HandleConsumerPress(true, time);
            }
            return true;
        }

        if (usage == USAGE_BRIGHTNESS_DECREMENT)
        {
            consumerIncreaseActive = false;
            if (!consumerDecreaseActive)
            {
                consumerDecreaseActive = true;
                HandleConsumerPress(false, time);
            }
            return true;
        }

        return false;
    }

    private void HandleConsumerPress(bool increase, int time)
    {
        string key = increase ? "Brightness increment key" : "Brightness decrement key";
        int gap = unchecked(time - lastPressTime);
        bool again = pressSeen && increase == lastPressIncreases && gap >= 0 && gap < 50;
        pressSeen = true;
        lastPressIncreases = increase;
        lastPressTime = time;
        // A keyboard can report one press twice, for which Windows moves the panel once. No finger is that fast.
        if (again)
        {
            log(key + " ignored " + gap + " ms after the same one.");
            return;
        }

        onBrightnessUsage(increase, true);
        log(key + " recognized.");
    }

    private void ReleaseConsumerBrightnessKeys()
    {
        consumerIncreaseActive = false;
        consumerDecreaseActive = false;
    }

    private void HandleKeyboardUsage(RAWKEYBOARD keyboard)
    {
        bool isKeyUp = (keyboard.Flags & RI_KEY_BREAK) == RI_KEY_BREAK;
        if (keyboard.VKey == VK_F14)
        {
            if (isKeyUp)
            {
                keyboardF14Active = false;
                return;
            }

            if (!keyboardF14Active)
            {
                keyboardF14Active = true;
                onBrightnessUsage(false, false);
                log("Brightness decrement key recognized from keyboard F14.");
            }
            return;
        }

        if (keyboard.VKey == VK_F15)
        {
            if (isKeyUp)
            {
                keyboardF15Active = false;
                return;
            }

            if (!keyboardF15Active)
            {
                keyboardF15Active = true;
                onBrightnessUsage(true, false);
                log("Brightness increment key recognized from keyboard F15.");
            }
            return;
        }

        if (!captureF1F2BrightnessKeys)
        {
            return;
        }

        if (keyboard.VKey == VK_F1)
        {
            if (isKeyUp)
            {
                keyboardF1Active = false;
                return;
            }

            if (!keyboardF1Active)
            {
                keyboardF1Active = true;
                onBrightnessUsage(false, false);
                log("Brightness decrement key recognized from keyboard F1.");
            }
            return;
        }

        if (keyboard.VKey == VK_F2)
        {
            if (isKeyUp)
            {
                keyboardF2Active = false;
                return;
            }

            if (!keyboardF2Active)
            {
                keyboardF2Active = true;
                onBrightnessUsage(true, false);
                log("Brightness increment key recognized from keyboard F2.");
            }
        }
    }


    [StructLayout(LayoutKind.Sequential)]
    private struct RAWINPUTDEVICE
    {
        public ushort usUsagePage;
        public ushort usUsage;
        public uint dwFlags;
        public IntPtr hwndTarget;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RAWINPUTHEADER
    {
        public uint dwType;
        public uint dwSize;
        public IntPtr hDevice;
        public IntPtr wParam;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RAWKEYBOARD
    {
        public ushort MakeCode;
        public ushort Flags;
        public ushort Reserved;
        public ushort VKey;
        public uint Message;
        public uint ExtraInformation;
    }

    private enum HIDP_REPORT_TYPE
    {
        HidP_Input = 0,
        HidP_Output = 1,
        HidP_Feature = 2
    }

    [DllImport("user32.dll")]
    private static extern int GetMessageTime();

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterRawInputDevices(
        [In] RAWINPUTDEVICE[] pRawInputDevices,
        uint uiNumDevices,
        uint cbSize);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint GetRawInputData(
        IntPtr hRawInput,
        uint uiCommand,
        IntPtr pData,
        ref uint pcbSize,
        uint cbSizeHeader);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint GetRawInputDeviceInfo(
        IntPtr hDevice,
        uint uiCommand,
        IntPtr pData,
        ref uint pcbSize);

    [DllImport("hid.dll", SetLastError = true)]
    private static extern int HidP_GetUsages(
        HIDP_REPORT_TYPE ReportType,
        ushort UsagePage,
        ushort LinkCollection,
        [Out] ushort[] UsageList,
        ref uint UsageLength,
        IntPtr PreparsedData,
        IntPtr Report,
        uint ReportLength);
}
"@

Add-Type -TypeDefinition $typeDefinition -ReferencedAssemblies @("System.Windows.Forms.dll")
Initialize-StudioDisplayHdrSdrNative

if ($SelfTestUp -or $SelfTestDown) {
    Invoke-BrightnessKey -Increase $SelfTestUp.IsPresent -WindowsActsToo $false
    exit 0
}

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)
if (-not $createdNew) {
    Write-BridgeLog "Another brightness key bridge instance is already running; exiting this duplicate instance."
    exit 2
}

Set-Content -LiteralPath $pidFile -Value $PID -Encoding ascii
$null = Get-StudioDisplayKeyStep -Root $bridgeRoot # The first time takes longer than a key should wait.

try {
    $callback = [System.Action[bool, bool]]{
        param($increase, $windowsActsToo)
        try {
            Invoke-BrightnessKey -Increase $increase -WindowsActsToo $windowsActsToo
        }
        catch {
            Write-BridgeLog ("Brightness step error: " + $_.Exception.Message)
        }
    }

    $writeLog = [System.Action[string]]{ param($message) Write-BridgeLog $message }
    $bridge = New-Object BrightnessKeyBridge($callback, $writeLog, $CaptureF1F2BrightnessKeys.IsPresent)
    try {
        [System.Windows.Forms.Application]::Run()
    }
    finally {
        $bridge.Dispose()
    }
}
finally {
    if (Test-Path $pidFile) {
        Remove-Item -LiteralPath $pidFile -Force
    }

    if ($mutex) {
        $mutex.ReleaseMutex() | Out-Null
        $mutex.Dispose()
    }
}
