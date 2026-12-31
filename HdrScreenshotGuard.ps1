[CmdletBinding()]
param([ValidateRange(80, 480)][int]$SafeSdrWhiteNits = 240)

# Keeps screenshots from being overexposed. With HDR on, Windows shows normal content at the "SDR white" level, and
# a picture taken above $SafeSdrWhiteNits comes out too bright.
# - Win+Shift+S, and usually PrintScreen, opens the snipping overlay. SDR white is lowered at once, before the overlay
#   takes its picture, and put back when the capture is over. Such a picture is right and stays untouched.
# - Alt+PrintScreen copies the active window at the key press and again while the key is held, so lowering would come
#   too late. These pictures are corrected on the clipboard instead.
# The tray keeps this guard running, and this guard the tray. Another service does that, too, but not while the brightness keys
# are switched off or a repair is at work.

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "StudioDisplayState.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

$logPath = Join-Path $PSScriptRoot "SystemBrightnessMirror.log"
$pidPath = Join-Path $PSScriptRoot "HdrScreenshotGuard.pid"
$holdPath = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared\ScreenshotSdrWhite.txt"
$mutexName = "StudioDisplayHdrScreenshotGuard"
$writeMutexName = "StudioDisplayHdrSdrWhiteWrite" # StudioDisplayHid.ps1 takes it for a brightness key.
$safeLevel = [int]($SafeSdrWhiteNits * 12.5) # Windows counts 80 nits as 1000.
$traySeconds = 20
$traySeen = @{}
$nextTrayLook = 0

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms.dll, System.Drawing.dll -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Reports screenshot keys, Esc and clipboard changes one at a time, in the order in which they happened. Raw input
// only listens: it cannot delay typing, and Windows never removes it, as it does with a keyboard hook that was slow.
public sealed class StudioDisplayScreenshotSignals : NativeWindow
{
    private const int InputMessage = 0x00FF; // WM_INPUT
    private const int ClipboardMessage = 0x031D; // WM_CLIPBOARDUPDATE
    private const uint ReadInput = 0x10000003; // RID_INPUT
    private const uint InBackground = 0x100; // RIDEV_INPUTSINK
    private const uint AnyMessage = 0x04FF; // QS_ALLINPUT
    private const uint UnreadMessages = 4; // MWMO_INPUTAVAILABLE
    private const uint BitmapFormat = 2; // CF_BITMAP
    private const int HeldMilliseconds = 2000;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterRawInputDevices(ref RawInputDevice device, uint count, uint size);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool AddClipboardFormatListener(IntPtr window);

    [DllImport("user32.dll")]
    private static extern uint GetRawInputData(IntPtr input, uint command, out KeyboardInput data, ref uint size, uint headerSize);

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    [DllImport("user32.dll")]
    private static extern int GetMessageTime();

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint MsgWaitForMultipleObjectsEx(uint count, IntPtr handles, uint milliseconds, uint messages, uint flags);

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    [DllImport("user32.dll")]
    private static extern bool IsClipboardFormatAvailable(uint format);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [StructLayout(LayoutKind.Sequential)]
    private struct RawInputDevice
    {
        public ushort UsagePage;
        public ushort Usage;
        public uint Flags;
        public IntPtr Window;
    }

    // RAWINPUT for a keyboard, with room for the larger one of a mouse.
    [StructLayout(LayoutKind.Sequential, Size = 64)]
    private struct KeyboardInput
    {
        public uint Type;
        public uint Size;
        public IntPtr Device;
        public IntPtr WParam;
        public ushort MakeCode;
        public ushort Flags;
        public ushort Reserved;
        public ushort Key;
        public uint Message;
        public uint ExtraInformation;
    }

    private struct Signal
    {
        public int Time;
        public string Name;
    }

    private readonly List<Signal> signals = new List<Signal>();
    private readonly Dictionary<int, int> pressed = new Dictionary<int, int>(); // key -> time of its last press

    public StudioDisplayScreenshotSignals()
    {
        CreateHandle(new CreateParams { Parent = new IntPtr(-3) }); // HWND_MESSAGE
        RawInputDevice keyboards = new RawInputDevice { UsagePage = 1, Usage = 6, Flags = InBackground, Window = Handle };
        if (!RegisterRawInputDevices(ref keyboards, 1, (uint)Marshal.SizeOf(typeof(RawInputDevice))) || !AddClipboardFormatListener(Handle))
        {
            throw new Win32Exception();
        }
    }

    // Changes with every change of the clipboard.
    public static uint ClipboardNumber { get { return GetClipboardSequenceNumber(); } }

    public static bool ClipboardHasPicture { get { return IsClipboardFormatAvailable(BitmapFormat); } }

    public static IntPtr ActiveWindow { get { return GetForegroundWindow(); } }

    // Returns the next signal, or null when the time is up. A negative time has no limit.
    public string Next(int milliseconds)
    {
        Stopwatch waited = Stopwatch.StartNew();
        while (true)
        {
            Application.DoEvents();
            if (signals.Count > 0)
            {
                string name = signals[0].Name;
                signals.RemoveAt(0);
                return name;
            }

            uint left = uint.MaxValue;
            if (milliseconds >= 0)
            {
                if (waited.ElapsedMilliseconds >= milliseconds) return null;
                left = (uint)(milliseconds - waited.ElapsedMilliseconds);
            }
            if (MsgWaitForMultipleObjectsEx(0, IntPtr.Zero, left, AnyMessage, UnreadMessages) == uint.MaxValue)
            {
                throw new Win32Exception();
            }
        }
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == ClipboardMessage)
        {
            Add("Clipboard", GetMessageTime() + 1); // After a key of the same clock tick, which may have caused it.
        }
        else if (message.Msg == InputMessage)
        {
            KeyboardInput input;
            uint size = (uint)Marshal.SizeOf(typeof(KeyboardInput));
            if (GetRawInputData(message.LParam, ReadInput, out input, ref size, (uint)(8 + 2 * IntPtr.Size)) != uint.MaxValue)
            {
                string key = ReadKey(input.Key, (input.Flags & 1) != 0, GetMessageTime());
                if (key != null) Add(key, GetMessageTime());
            }
        }
        base.WndProc(ref message);
    }

    // Windows hands out clipboard changes before key presses, whichever came first.
    private void Add(string name, int time)
    {
        int index = signals.Count;
        while (index > 0 && signals[index - 1].Time - time > 0) index--;
        signals.Insert(index, new Signal { Time = time, Name = name });
    }

    // Returns the name of a screenshot key, or of Esc, when it goes down. A key that is held down repeats. That counts
    // only for PrintScreen, because Windows copies the screen again each time.
    private string ReadKey(int key, bool up, int time)
    {
        if (key >= 0xA0 && key <= 0xA5) key = 0x10 + (key - 0xA0) / 2; // left or right Shift, Ctrl, Alt
        int last;
        bool repeated = pressed.TryGetValue(key, out last) && time - last < HeldMilliseconds;
        if (up)
        {
            pressed.Remove(key);
            return null;
        }
        pressed[key] = time;
        if (repeated && key != 0x2C) return null;

        if (key == 0x1B) return "Esc";
        if (key != 0x2C && key != 0x53) return null;
        string modifiers = (IsHeld(0x11, time) ? "Ctrl+" : "") + (IsHeld(0x5B, time) || IsHeld(0x5C, time) ? "Win+" : "")
            + (IsHeld(0x12, time) ? "Alt+" : "") + (IsHeld(0x10, time) ? "Shift+" : "");
        if (key == 0x2C) return (repeated ? "repeated " : "") + modifiers + "PrintScreen";
        return modifiers == "Win+Shift+" ? "Win+Shift+S" : null;
    }

    // A release goes unnoticed while the lock screen is shown, so an old press alone does not count. A recent one
    // does, because a program that sends a key combination has released it before this window hears of it.
    private bool IsHeld(int key, int time)
    {
        int last;
        return pressed.TryGetValue(key, out last) && (time - last < HeldMilliseconds || GetAsyncKeyState(key) < 0);
    }
}

// Reads and sets SDR white on the displays that run in HDR.
public static class StudioDisplaySdrWhite
{
    private const uint ActivePaths = 2;
    private const int InsufficientBuffer = 122;
    private const uint GetSourceName = 1;
    private const uint GetTargetName = 2;
    private const uint GetSdrWhiteLevel = 11;
    private const uint GetAdvancedColorInfo2 = 15; // since Windows 11 24H2
    private const uint SetSdrWhiteLevel = 0xFFFFFFEE; // undocumented; StudioDisplayHid.ps1 uses it too
    private const uint HdrMode = 2;

    [DllImport("user32.dll")]
    private static extern int GetDisplayConfigBufferSizes(uint flags, out uint pathCount, out uint modeCount);

    [DllImport("user32.dll")]
    private static extern int QueryDisplayConfig(uint flags, ref uint pathCount, [Out] DisplayPath[] paths, ref uint modeCount, [Out] DisplayMode[] modes, IntPtr topology);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref SourceName packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref TargetName packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref AdvancedColorInfo packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigGetDeviceInfo(ref SdrWhiteLevel packet);

    [DllImport("user32.dll")]
    private static extern int DisplayConfigSetDeviceInfo(ref SdrWhiteLevelWrite packet);

    // Names the desktop area of a display (its source) or the display itself (its target).
    [StructLayout(LayoutKind.Sequential)]
    internal struct Address
    {
        public uint AdapterLow;
        public int AdapterHigh;
        public uint Id;
    }

    [StructLayout(LayoutKind.Explicit, Size = 72)]
    private struct DisplayPath
    {
        [FieldOffset(0)]
        public Address Source;
        [FieldOffset(20)]
        public Address Target;
    }

    [StructLayout(LayoutKind.Explicit, Size = 64)]
    private struct DisplayMode
    {
        [FieldOffset(0)]
        public uint InfoType;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Header
    {
        public uint Type;
        public uint Size;
        public Address Address;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct SourceName
    {
        public Header Header;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string Screen;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct TargetName
    {
        public Header Header;
        public uint Flags;
        public int OutputTechnology;
        public ushort EdidManufacturer;
        public ushort EdidProduct;
        public uint ConnectorInstance;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
        public string FriendlyName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string DevicePath;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct AdvancedColorInfo
    {
        public Header Header;
        public uint Flags;
        public uint ColorEncoding;
        public uint BitsPerChannel;
        public uint ActiveMode;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SdrWhiteLevel
    {
        public Header Header;
        public uint Level;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SdrWhiteLevelWrite
    {
        public Header Header;
        public uint Level;
        public byte Final;
    }

    public sealed class Display
    {
        public string DevicePath;
        public string Screen; // for example \\.\DISPLAY1
        public int Level;
        internal Address Target;
    }

    public static Display[] GetHdrDisplays()
    {
        uint pathCount, modeCount;
        DisplayPath[] paths;
        int result, attempts = 0;
        do
        {
            Check(GetDisplayConfigBufferSizes(ActivePaths, out pathCount, out modeCount), "Counting the displays");
            if (pathCount == 0) return new Display[0];
            paths = new DisplayPath[pathCount];
            result = QueryDisplayConfig(ActivePaths, ref pathCount, paths, ref modeCount, new DisplayMode[modeCount], IntPtr.Zero);
        }
        while (result == InsufficientBuffer && ++attempts < 3); // The displays changed between the two calls.
        Check(result, "Listing the displays");

        List<Display> displays = new List<Display>();
        for (int index = 0; index < pathCount; index++)
        {
            Address target = paths[index].Target;
            AdvancedColorInfo color = new AdvancedColorInfo { Header = NewHeader(GetAdvancedColorInfo2, typeof(AdvancedColorInfo), target) };
            if (DisplayConfigGetDeviceInfo(ref color) != 0 || color.ActiveMode != HdrMode) continue;

            TargetName name = new TargetName { Header = NewHeader(GetTargetName, typeof(TargetName), target) };
            Check(DisplayConfigGetDeviceInfo(ref name), "Reading a display's name");
            SourceName source = new SourceName { Header = NewHeader(GetSourceName, typeof(SourceName), paths[index].Source) };
            Check(DisplayConfigGetDeviceInfo(ref source), "Reading a display's screen");
            displays.Add(new Display { DevicePath = name.DevicePath, Screen = source.Screen, Level = ReadLevel(target), Target = target });
        }
        return displays.ToArray();
    }

    public static void SetLevel(Display display, int level)
    {
        SdrWhiteLevelWrite packet = new SdrWhiteLevelWrite {
            Header = NewHeader(SetSdrWhiteLevel, typeof(SdrWhiteLevelWrite), display.Target), Level = (uint)level, Final = 1
        };
        Check(DisplayConfigSetDeviceInfo(ref packet), "Setting SDR white");
        int actual = ReadLevel(display.Target);
        if (actual != level)
        {
            throw new InvalidOperationException("Windows reports SDR white level " + actual + " after setting " + level + ".");
        }
    }

    private static int ReadLevel(Address target)
    {
        SdrWhiteLevel packet = new SdrWhiteLevel { Header = NewHeader(GetSdrWhiteLevel, typeof(SdrWhiteLevel), target) };
        Check(DisplayConfigGetDeviceInfo(ref packet), "Reading SDR white");
        return (int)packet.Level;
    }

    private static Header NewHeader(uint type, Type packet, Address address)
    {
        return new Header { Type = type, Size = (uint)Marshal.SizeOf(packet), Address = address };
    }

    private static void Check(int result, string operation)
    {
        if (result != 0) throw new Win32Exception(result, operation + " failed (Win32 " + result + ").");
    }
}

public static class StudioDisplayScreenshotToneMap
{
    // Moves every colour but near-white away from white by the given factor.
    public static void Apply(Bitmap picture, double boost)
    {
        byte[] map = new byte[256];
        for (int value = 0; value < 256; value++)
        {
            map[value] = (byte)Math.Round(Math.Max(0.0, 255.0 - (255.0 - value) * boost));
        }

        Rectangle all = new Rectangle(0, 0, picture.Width, picture.Height);
        BitmapData data = picture.LockBits(all, ImageLockMode.ReadWrite, PixelFormat.Format32bppRgb);
        byte[] row = new byte[data.Width * 4];
        for (int y = 0; y < data.Height; y++)
        {
            IntPtr start = IntPtr.Add(data.Scan0, y * data.Stride);
            Marshal.Copy(start, row, 0, row.Length);
            for (int i = 0; i < row.Length; i += 4)
            {
                if (row[i] >= 248 && row[i + 1] >= 248 && row[i + 2] >= 248) continue;
                row[i] = map[row[i]];
                row[i + 1] = map[row[i + 1]];
                row[i + 2] = map[row[i + 2]];
            }
            Marshal.Copy(row, 0, start, row.Length);
        }
        picture.UnlockBits(data);
    }
}
'@

# Other processes read and write this log, and the tray may rename it at any time. Add-Content is not safe here: when
# two processes use it at the same moment, one of them keeps the file open until its next garbage collection, which an
# idle guard may not reach for days. A line that cannot be written is lost.
function Write-GuardLog {
    param([string]$Message)

    Add-StudioDisplayLogLine -Path $logPath -Line "$(Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff") HDR screenshot guard: $Message"
}

# The tray ends the guard by force, so each display's own level is also kept in a file until it is put back.
function Read-HeldSdrWhite {
    $held = @{}
    foreach ($line in @(Get-Content -LiteralPath $holdPath -ErrorAction SilentlyContinue)) {
        if ($line -match '^(\d{4}) (\d{4}) (.+)$') { $held[$Matches[3]] = @{ Own = [int]$Matches[1]; Lowered = [int]$Matches[2] } }
    }
    $held
}

function Save-HeldSdrWhite {
    if ($held.Count) {
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($holdPath)) | Out-Null
        [IO.File]::WriteAllLines($holdPath, [string[]]@(foreach ($path in $held.Keys) { "$($held[$path].Own) $($held[$path].Lowered) $path" }))
    }
    else { Remove-Item -LiteralPath $holdPath -Force -ErrorAction SilentlyContinue }
}

function Invoke-SdrWhiteChange {
    param([Parameter(Mandatory = $true)][scriptblock]$Change)

    $writeMutex = New-Object System.Threading.Mutex($false, $writeMutexName)
    $owned = $false
    try {
        try { $owned = $writeMutex.WaitOne(250) }
        catch [System.Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw "Another program is changing SDR white." }
        & $Change
    }
    finally {
        if ($owned) { $writeMutex.ReleaseMutex() }
        $writeMutex.Dispose()
    }
}

# Lowers SDR white to this level on every HDR display that is above it, or throws.
function Limit-SdrWhite {
    param([int]$Level)

    Invoke-SdrWhiteChange {
        $displays = @([StudioDisplaySdrWhite]::GetHdrDisplays() | Where-Object { $_.Level -gt $Level })
        foreach ($display in $displays) { $held[$display.DevicePath] = @{ Own = $display.Level; Lowered = $Level } }
        Save-HeldSdrWhite # Saved first, so that a forced end after the write cannot lose the level.
        foreach ($display in $displays) {
            [StudioDisplaySdrWhite]::SetLevel($display, $Level)
            $held[$display.DevicePath].Steps = $true # From now on, only a brightness key changes this level.
        }
    }
}

# Puts back each display's own level. A display that is gone, left HDR or refuses the level keeps its entry until later.
function Restore-SdrWhite {
    if (-not $held.Count) { return }
    Invoke-SdrWhiteChange {
        $failure = $null
        $saved = if ([IO.File]::Exists($holdPath)) { [IO.File]::ReadAllText($holdPath) }
        $displays = @([StudioDisplaySdrWhite]::GetHdrDisplays())
        foreach ($display in $displays) {
            $path = $display.DevicePath
            if (-not $held[$path]) {
                # Windows keeps the level per display. One that has moved to another port is therefore still lowered.
                $kind = ($path -split '#')[1]
                $path = $held.Keys | Where-Object { ($_ -split '#')[1] -eq $kind -and $_ -notin $displays.DevicePath -and $held[$_].Lowered -eq $display.Level } | Select-Object -First 1
                if (-not $path) { continue }
            }
            $hold = $held[$path]

            # The tray takes an entry out of the file when the user has chosen a level with its slider.
            $isChosen = $null -ne $saved -and $saved.IndexOf($path, [StringComparison]::OrdinalIgnoreCase) -lt 0
            $level = if ($isChosen) { $display.Level }
                elseif ($display.Level -eq $hold.Lowered) { $hold.Own }
                elseif ($hold.Steps) { [Math]::Min(6000, $hold.Own + $display.Level - $hold.Lowered) } # 480 nits at most
                else { $display.Level } # The lowering failed, or this level was chosen while no guard ran.
            if ($level -ne $display.Level) {
                try { [StudioDisplaySdrWhite]::SetLevel($display, $level) }
                catch {
                    $failure = $_
                    continue
                }
                Write-GuardLog "restored SDR white: $($level / 12.5) nits."
            }
            $held.Remove($path)
            Save-HeldSdrWhite
        }
        if ($failure) { throw $failure }
    }
}

# Windows 11 opens the snipping overlay for PrintScreen alone, unless the user turned that off.
function Test-OverlayKey {
    param([string]$Key)

    $Key -eq "Win+Shift+S" -or ($Key -eq "PrintScreen" -and
        [Microsoft.Win32.Registry]::GetValue("HKEY_CURRENT_USER\Control Panel\Keyboard", "PrintScreenKeyForSnippingEnabled", 1) -ne 0)
}

# Starts a capture, which stands for the one picture that a key press makes. Its level is the one that the picture was
# taken at when it needs a correction, otherwise 0.
function Start-Capture {
    param([string]$Key)

    # While Alt is down, Windows copies only the active window, so only the display of that window counts.
    $screen = if ($Key -match "Alt") { [System.Windows.Forms.Screen]::FromHandle([StudioDisplayScreenshotSignals]::ActiveWindow).DeviceName }
    $level = 0
    foreach ($display in [StudioDisplaySdrWhite]::GetHdrDisplays()) {
        if (-not $screen -or $display.Screen -eq $screen) { $level = [Math]::Max($level, $display.Level) }
    }
    if ($level -le $safeLevel) { $level = 0 }
    if (-not $level -and -not $captures.Count) { return }

    $overlay = Test-OverlayKey -Key $Key
    $now = $clock.ElapsedMilliseconds
    if ($overlay) {
        # The picture of an earlier press is on its way now, or its overlay was still open and makes only one picture.
        foreach ($earlier in $captures) { $earlier.Deadline = [Math]::Min($earlier.Deadline, $now + 1000) }
    }
    $capture = @{
        Key = $Key
        Overlay = $overlay
        Level = $level
        # Windows skips some repeats of a held key, so the picture of a repeat is not waited for long.
        Deadline = $now + $(if ($overlay) { 15000 } elseif ($Key -match "repeated") { 1000 } else { 5000 })
    }
    $script:captures += $capture
    if (-not $overlay -or -not $level) { return }
    try {
        Restore-SdrWhite # An earlier capture may still be under way.
        Limit-SdrWhite -Level $safeLevel
        $capture.Level = 0
        Write-GuardLog "lowered SDR white for ${Key}: $($level / 12.5) -> $($safeLevel / 12.5) nits."
    }
    catch {
        Write-GuardLog "could not lower SDR white for $Key and will correct its picture: $($_.Exception.Message)"
        Restore-SdrWhite
    }
}

# Every clipboard listener opens the clipboard at the same moment, so reading it can fail at first.
function Get-ClipboardPicture {
    $waited = [Diagnostics.Stopwatch]::StartNew()
    do {
        $picture = [System.Windows.Forms.Clipboard]::GetImage()
        if ($picture) { return $picture }
        Start-Sleep -Milliseconds 50
    } while ($waited.ElapsedMilliseconds -lt 2000)
    throw "The picture on the clipboard could not be read."
}

function Set-ClipboardPicture {
    param([Parameter(Mandatory = $true)][System.Drawing.Image]$Picture)

    # Without automatic conversion, .NET does not also put a slow PNG copy of the picture on the clipboard.
    $data = New-Object System.Windows.Forms.DataObject
    $data.SetData([System.Windows.Forms.DataFormats]::Bitmap, $false, $Picture)
    [System.Windows.Forms.Clipboard]::SetDataObject($data, $true)
}

# Corrects the picture on the clipboard, which was taken at this SDR white level.
function Repair-ClipboardPicture {
    param([string]$Key, [int]$Level)

    $picture = Get-ClipboardPicture
    try {
        $number = [StudioDisplayScreenshotSignals]::ClipboardNumber # Reading a picture can change it.
        $boost = [Math]::Max(1.10, [Math]::Min(2.20, $Level / $safeLevel))
        [StudioDisplayScreenshotToneMap]::Apply($picture, $boost)
        if ([StudioDisplayScreenshotSignals]::ClipboardNumber -ne $number) { return } # Something newer was copied.
        Set-ClipboardPicture -Picture $picture
        $script:ownPicture = [StudioDisplayScreenshotSignals]::ClipboardNumber
        Write-GuardLog ("corrected the picture of {0}: {1}x{2}, taken at {3} nits, boost {4:n2}." -f $Key, $picture.Width, $picture.Height, ($Level / 12.5), $boost)
    }
    finally { $picture.Dispose() }
}

# Handles one signal, or an empty one when the time is up.
function Invoke-GuardSignal {
    param([string]$Signal)

    try {
        switch ($Signal) {
            "" { $script:captures = @($captures | Where-Object { $_.Deadline -gt $clock.ElapsedMilliseconds }) }
            "Esc" { $script:captures = @($captures | Where-Object { -not $_.Overlay }) }
            "Clipboard" {
                if ($captures.Count -and [StudioDisplayScreenshotSignals]::ClipboardHasPicture -and
                    [StudioDisplayScreenshotSignals]::ClipboardNumber -ne $ownPicture) {
                    # The oldest press made this picture. When no press is left, a picture is the user's own.
                    $capture = $captures[0]
                    $script:captures = @($captures | Select-Object -Skip 1)
                    if ($capture.Level) { Repair-ClipboardPicture -Key $capture.Key -Level $capture.Level }
                }
            }
            default {
                Start-Capture -Key $Signal
                return
            }
        }
        if (-not $captures.Count) { Restore-SdrWhite }
        if (-not $held.Count) { $script:problem = "" }
    }
    catch {
        # A problem that repeats with every attempt is one log line.
        if ($_.Exception.Message -ne $problem) {
            $script:problem = $_.Exception.Message
            Write-GuardLog "failed: $problem"
        }
    }
}

# An idle guard only wakes up to look for the tray.
function Get-GuardWait {
    if ($captures.Count) { return [int][Math]::Max(0, ($captures.Deadline | Measure-Object -Minimum).Minimum - $clock.ElapsedMilliseconds) }
    if ($held.Count) { return 5000 } # Some level could not be put back yet.
    $traySeconds * 1000
}

function Restore-Tray {
    if ($clock.ElapsedMilliseconds -lt $nextTrayLook) { return }
    $script:nextTrayLook = $clock.ElapsedMilliseconds + $traySeconds * 1000
    try { if (Restore-StudioDisplayTray -Root $PSScriptRoot -Seen $traySeen) { Write-GuardLog "the tray was gone without having left. It is started again." } }
    catch { Write-GuardLog "the tray could not be started again: $($_.Exception.Message)" }
}

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

try {
    Set-Content -LiteralPath $pidPath -Value $PID -Encoding ascii
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $captures = @() # those whose picture is still to come, the oldest first
    $held = Read-HeldSdrWhite # monitor device path -> its own level and the lowered one
    $ownPicture = 0
    $problem = ""
    $signals = New-Object StudioDisplayScreenshotSignals
    # PowerShell runs code much slower the first time, but a key cannot wait. This run lowers nothing.
    try { Limit-SdrWhite -Level 6000 } catch { }
    Write-GuardLog "started with PID $PID."

    $signal = "" # The first pass puts back what a guard left behind that was ended during a capture.
    while ($true) {
        Invoke-GuardSignal -Signal $signal
        Restore-Tray
        $signal = $signals.Next((Get-GuardWait))
    }
}
catch {
    Write-GuardLog "stopped: $($_.Exception.Message)"
    exit 1
}
finally {
    Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
