[CmdletBinding()]
param([string]$SourceRoot)

# Checks the screenshot guard on a simulated PC. The code under test is the project's own, but each Windows function
# that the guard imports is a fake here, and so are the clipboard, the registry, the time and the names of its mutexes.
# Nothing on this PC is changed or watched.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
. (Join-Path $SourceRoot "StudioDisplayProcess.ps1")

# --- the simulated PC ---
# These bodies replace the imports inside the guard's own classes. They accept only what the real functions accept.
$fakes = [ordered]@{
    "RegisterRawInputDevices(" = "{ return SimulatedPc.Register(device) && count == 1 && size == 16; }"
    "AddClipboardFormatListener(" = "{ SimulatedPc.Announce(window); return window == SimulatedPc.Window; }"
    "GetRawInputData(" = "{ data = SimulatedPc.ReadKey<KeyboardInput>((int)input); return command == 0x10000003 && size >= 48 && headerSize == 24 ? 40 : uint.MaxValue; }"
    "GetAsyncKeyState(" = "{ return SimulatedPc.Down.Contains(key) ? short.MinValue : (short)0; }"
    "GetMessageTime(" = "{ return SimulatedPc.Time; }"
    "GetClipboardSequenceNumber(" = "{ return SimulatedPc.ReadClipboardNumber(); }"
    "IsClipboardFormatAvailable(" = "{ return format == 2 && SimulatedPc.Clipboard != null; }"
    "GetForegroundWindow(" = "{ return new IntPtr(SimulatedPc.ActiveDisplay); }"
    "GetDisplayConfigBufferSizes(" = "{ SimulatedPc.Queries++; pathCount = (uint)SimulatedPc.Displays.Count; modeCount = 2 * pathCount; return 0; }"
    "QueryDisplayConfig(" = "{ return SimulatedPc.ListDisplays(flags, paths, modes); }"
    "DisplayConfigGetDeviceInfo(ref SourceName" = "{ return SimulatedPc.Answer(ref packet, 1, 84, 20, d => SimulatedPc.Text(d.DeviceName)); }"
    "DisplayConfigGetDeviceInfo(ref TargetName" = "{ return SimulatedPc.Answer(ref packet, 2, 420, 164, d => SimulatedPc.Text(d.Path)); }"
    # Without HDR, the XDR reports mode 1, which is wide colour.
    "DisplayConfigGetDeviceInfo(ref AdvancedColorInfo" = "{ return SimulatedPc.Answer(ref packet, 15, 36, 32, d => BitConverter.GetBytes(d.Hdr ? 2 : 1)); }"
    "DisplayConfigGetDeviceInfo(ref SdrWhiteLevel" = "{ return SimulatedPc.Answer(ref packet, 11, 24, 20, d => BitConverter.GetBytes(d.Level)); }"
    "DisplayConfigSetDeviceInfo(" = "{ return SimulatedPc.SetLevel(packet); }"
}
$simulation = @'
public static class SimulatedPc
{
    public sealed class Display
    {
        public string Path, DeviceName;
        public uint Id, Level;
        public bool Hdr, IgnoresWrites;
        public int WriteError;
    }

    // Stands in for the guard's stopwatch.
    public sealed class Clock { public long ElapsedMilliseconds; }

    public static readonly Clock GuardClock = new Clock();
    public static readonly List<Display> Displays = new List<Display>();
    public static readonly List<int> Down = new List<int>(); // what GetAsyncKeyState reports
    public static readonly List<int> KeysDuringCorrection = new List<int>();
    public static readonly Stopwatch KeyClock = new Stopwatch();
    public static IntPtr Window;
    public static Bitmap Clipboard;
    public static object PrintScreenSetting;
    public static string HoldPath, Offered;
    public static uint ClipboardNumber;
    public static int Time, ActiveDisplay, Queries, ListChanges, Writes, UnsavedWrites, FailingReads, CopiedDuringCorrection;
    private const long Adapter = 0x700000005;
    private static bool copyPending;
    private static readonly List<System.Threading.Mutex> mutexes = new List<System.Threading.Mutex>();

    // The copy of the guard that runs as a process of its own has one display, whose level is a file.
    private static readonly string workerRoot = null;

    static SimulatedPc()
    {
        if (workerRoot != null) AddDisplay(uint.Parse(System.IO.File.ReadAllText(workerRoot + @"\level.txt")));
    }

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr wide, IntPtr low);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr window, int message, IntPtr wide, IntPtr low);

    public static void Reset()
    {
        Displays.Clear(); Down.Clear(); KeysDuringCorrection.Clear();
        Clipboard = null; PrintScreenSetting = null; Offered = null; copyPending = false;
        ActiveDisplay = Queries = ListChanges = Writes = UnsavedWrites = FailingReads = CopiedDuringCorrection = 0;
        Wait(60000);
    }

    public static void Wait(int milliseconds)
    {
        Time += milliseconds;
        GuardClock.ElapsedMilliseconds += milliseconds;
    }

    public static void AddDisplay(uint level)
    {
        uint id = (uint)Displays.Count + 1;
        Displays.Add(new Display { Path = @"\\?\DISPLAY#TEST#" + id, DeviceName = @"\\.\DISPLAY" + id, Id = id, Level = level, Hdr = true });
    }

    // Windows sees a packet only as memory. The sizes and positions below are those of its headers for 64 bits.
    private static byte[] ToMemory<T>(T packet)
    {
        byte[] memory = new byte[Marshal.SizeOf(typeof(T))];
        GCHandle pin = GCHandle.Alloc(memory, GCHandleType.Pinned);
        Marshal.StructureToPtr(packet, pin.AddrOfPinnedObject(), false);
        pin.Free();
        return memory;
    }

    private static T FromMemory<T>(byte[] memory)
    {
        GCHandle pin = GCHandle.Alloc(memory, GCHandleType.Pinned);
        T packet = (T)Marshal.PtrToStructure(pin.AddrOfPinnedObject(), typeof(T));
        pin.Free();
        return packet;
    }

    public static byte[] Text(string text) { return System.Text.Encoding.Unicode.GetBytes(text); }

    // Accepts keyboards (page 1, usage 6) whose keys are reported while other windows are active (0x100).
    public static bool Register<T>(T device)
    {
        byte[] memory = ToMemory(device);
        Window = new IntPtr(BitConverter.ToInt64(memory, 8));
        return BitConverter.ToUInt16(memory, 0) == 1 && BitConverter.ToUInt16(memory, 2) == 6 && BitConverter.ToUInt32(memory, 4) == 0x100;
    }

    public static T ReadKey<T>(int input)
    {
        KeyClock.Restart();
        byte[] memory = new byte[Marshal.SizeOf(typeof(T))];
        memory[26] = (byte)(input >> 8);
        memory[30] = (byte)input;
        return FromMemory<T>(memory);
    }

    public static int ListDisplays<TPath, TMode>(uint flags, TPath[] paths, TMode[] modes)
    {
        if (flags != 2 || Marshal.SizeOf(typeof(TPath)) != 72 || Marshal.SizeOf(typeof(TMode)) != 64 || modes.Length != 2 * paths.Length) return 87;
        if (ListChanges-- > 0) return 122;
        for (int i = 0; i < paths.Length; i++)
        {
            byte[] memory = new byte[72];
            BitConverter.GetBytes(Adapter).CopyTo(memory, 0);
            BitConverter.GetBytes(Displays[i].Id + 100).CopyTo(memory, 8); // the desktop area that the display shows
            BitConverter.GetBytes(Adapter).CopyTo(memory, 20);
            BitConverter.GetBytes(Displays[i].Id).CopyTo(memory, 28);
            paths[i] = FromMemory<TPath>(memory);
        }
        return 0;
    }

    public static int Answer<T>(ref T packet, uint type, int size, int position, Func<Display, byte[]> answer)
    {
        byte[] memory = ToMemory(packet);
        Display display = FindDisplay(memory, type, size);
        if (display == null) return 87;
        answer(display).CopyTo(memory, position);
        packet = FromMemory<T>(memory);
        return 0;
    }

    public static int SetLevel<T>(T packet)
    {
        byte[] memory = ToMemory(packet);
        Display display = FindDisplay(memory, 0xFFFFFFEE, 28);
        if (display == null || memory[24] != 1) return 87;
        if (display.WriteError != 0) return display.WriteError;
        uint level = BitConverter.ToUInt32(memory, 20);
        Writes++;
        if (level < display.Level && HoldPath != null && !System.IO.File.Exists(HoldPath)) UnsavedWrites++;
        if (!display.IgnoresWrites) display.Level = level;
        if (workerRoot != null)
        {
            System.IO.File.WriteAllText(workerRoot + @"\level.txt", level.ToString());
            System.IO.File.WriteAllText(workerRoot + @"\latency.txt", KeyClock.ElapsedMilliseconds.ToString());
        }
        return 0;
    }

    private static Display FindDisplay(byte[] memory, uint type, int size)
    {
        if (memory.Length != size || BitConverter.ToUInt32(memory, 0) != type || BitConverter.ToInt32(memory, 4) != size) return null;
        uint id = BitConverter.ToUInt32(memory, 16) - (type == 1 ? 100u : 0);
        return BitConverter.ToInt64(memory, 8) == Adapter ? Displays.Find(d => d.Id == id) : null;
    }

    public static void Announce(IntPtr window)
    {
        if (workerRoot != null) System.IO.File.WriteAllText(workerRoot + @"\window.txt", window.ToString());
    }

    public static void Key(int key, bool up) { SendMessage(Window, 0x00FF, IntPtr.Zero, (IntPtr)(up ? key | 0x100 : key)); }

    // A program copies this picture, or something that is no picture.
    public static void Copy(Bitmap picture)
    {
        Clipboard = picture;
        ClipboardNumber++;
        SendMessage(Window, 0x031D, IntPtr.Zero, IntPtr.Zero);
    }

    public static Bitmap Gray(int value)
    {
        Bitmap picture = new Bitmap(40, 30, PixelFormat.Format32bppRgb);
        using (Graphics graphics = Graphics.FromImage(picture)) graphics.Clear(Color.FromArgb(value, value, value));
        return picture;
    }

    public static uint ReadClipboardNumber()
    {
        uint number = ClipboardNumber;
        if (copyPending)
        {
            Copy(Gray(CopiedDuringCorrection));
            CopiedDuringCorrection = 0;
        }
        copyPending = false;
        return number;
    }

    // Stands in for System.Windows.Forms.Clipboard.
    public static Image GetImage()
    {
        if (FailingReads-- > 0) return null;
        copyPending = CopiedDuringCorrection > 0;
        return new Bitmap(Clipboard);
    }

    public static void SetDataObject(object data, bool copy)
    {
        DataObject offered = (DataObject)data;
        Offered = string.Join(", ", offered.GetFormats()) + (copy ? "" : ", lost with the guard");
        foreach (int key in KeysDuringCorrection) Key(key, false);
        KeysDuringCorrection.Clear();
        Copy(new Bitmap((Image)offered.GetData("Bitmap", false)));
    }

    // Stands in for System.Windows.Forms.Screen.
    public static Display FromHandle(IntPtr window) { return Displays[(int)window]; }

    // Stands in for Microsoft.Win32.Registry.
    public static object GetValue(string key, string name, object missing)
    {
        if (key != @"HKEY_CURRENT_USER\Control Panel\Keyboard" || name != "PrintScreenKeyForSnippingEnabled") throw new ArgumentException(key + " " + name);
        return PrintScreenSetting ?? missing;
    }

    // Another program takes a mutex for this long. A crash leaves it abandoned.
    public static void TakeMutex(string name, int milliseconds, bool crash)
    {
        var taken = new System.Threading.ManualResetEvent(false);
        var thread = new System.Threading.Thread(() => {
            var mutex = new System.Threading.Mutex(false, name);
            mutexes.Add(mutex);
            mutex.WaitOne();
            taken.Set();
            System.Threading.Thread.Sleep(milliseconds);
            if (!crash) mutex.ReleaseMutex();
        });
        thread.Start();
        taken.WaitOne();
        if (crash) thread.Join();
    }

    // Counts the pixels that differ from the rule of the first guard, which worked pixel by pixel.
    public static int CountWrongPixels(double boost)
    {
        Rectangle all = new Rectangle(0, 0, 512, 512);
        int[] before = new int[512 * 512], after = new int[512 * 512];
        for (int i = 0; i < before.Length; i++)
        {
            // Every near-white colour, then a spread of all colours.
            before[i] = i < 1728 ? (244 + i / 144) << 16 | (244 + i / 12 % 12) << 8 | (244 + i % 12) : i * 48271 & 0xFFFFFF;
        }
        using (Bitmap picture = new Bitmap(512, 512, PixelFormat.Format32bppRgb))
        {
            BitmapData data = picture.LockBits(all, ImageLockMode.WriteOnly, PixelFormat.Format32bppRgb);
            Marshal.Copy(before, 0, data.Scan0, before.Length);
            picture.UnlockBits(data);
            StudioDisplayScreenshotToneMap.Apply(picture, boost);
            data = picture.LockBits(all, ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            Marshal.Copy(data.Scan0, after, 0, after.Length);
            picture.UnlockBits(data);
        }

        int wrong = 0;
        for (int i = 0; i < before.Length; i++)
        {
            int r = before[i] >> 16, g = before[i] >> 8 & 0xFF, b = before[i] & 0xFF;
            bool white = r >= 248 && g >= 248 && b >= 248;
            int expected = white ? before[i] : Darken(r, boost) << 16 | Darken(g, boost) << 8 | Darken(b, boost);
            if ((after[i] & 0xFFFFFF) != expected) wrong++;
        }
        return wrong;
    }

    private static int Darken(int value, double boost)
    {
        double mapped = 255.0 - (255.0 - value) * boost;
        return (byte)Math.Round(Math.Min(255.0, Math.Max(0.0, mapped)));
    }
}
'@

$testId = [Guid]::NewGuid().ToString("N")
$guard = [IO.File]::ReadAllText((Join-Path $SourceRoot "HdrScreenshotGuard.ps1"))
$simulated = [regex]::Replace($guard, '\[DllImport\([^\]]*\)\]\s*private static extern (?<signature>[^;]+);', {
    param($import)
    $signature = $import.Groups["signature"].Value
    if ($signature.Contains(" MsgWaitForMultipleObjectsEx(")) { return $import.Value } # It only waits for messages to its own thread.
    $name = $fakes.Keys | Where-Object { $signature.Contains(" $_") }
    if (-not $name) { throw "The guard imports a Windows function that this test does not simulate: $signature" }
    "private static $signature $($fakes[$name])"
})
foreach ($type in "[System.Windows.Forms.Clipboard]", "[System.Windows.Forms.Screen]", "[Microsoft.Win32.Registry]") { $simulated = $simulated.Replace($type, "[SimulatedPc]") }
$simulated = $simulated.Replace('$env:LOCALAPPDATA', '$PSScriptRoot') -replace '(?m)^(\$(?:mutexName|writeMutexName) = ")', "`${1}Test$testId-"
if ($simulated -match 'Forms\.(Clipboard|Screen)|Win32\.Registry|HK(CU|LM):|\$env:' -or [regex]::Matches($simulated, "Test$testId-").Count -ne 2) {
    throw "The guard reaches the real PC in a way that this test does not simulate."
}
$simulated = $simulated.Replace("`n'@", "`n$simulation`n'@")

$fixture = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplayScreenshotGuardTest-$testId"
$workerRoot = Join-Path $fixture "worker"
$workerScript = Join-Path $workerRoot "HdrScreenshotGuard.ps1"
$workerLog = Join-Path $workerRoot "SystemBrightnessMirror.log"
$deafRoot = Join-Path $fixture "deaf"
$deafScript = Join-Path $deafRoot "HdrScreenshotGuard.ps1"
$StudioDisplayWorkers.HdrScreenshotGuard.Mutex = "Worker$testId-StudioDisplayHdrScreenshotGuard"

# --- helpers ---
function New-Pc {
    # One HDR display for each of these SDR white levels in nits, and a guard that has just started.
    param([double[]]$Nits = 280)
    [SimulatedPc]::Reset()
    Remove-Item -LiteralPath $holdPath, $logPath -ErrorAction SilentlyContinue
    foreach ($level in $Nits) { [SimulatedPc]::AddDisplay($level * 12.5) }
    Start-Guard
}
function Start-Guard {
    # What the script does before it first waits. A guard that was ended by force leaves nothing but its file.
    $script:captures = @()
    $script:held = Read-HeldSdrWhite
    $script:ownPicture = 0
    $script:problem = ""
    Invoke-GuardSignal -Signal ""
}
function Invoke-Guard {
    # The loop of the script, up to its next wait.
    while ($signal = $signals.Next(0)) { Invoke-GuardSignal -Signal $signal }
}
function Skip-Time {
    # Lets the guard run for this long without a new signal. An empty one tells it that its wait is over.
    param([int]$Milliseconds)
    Invoke-Guard
    do {
        $wait = Get-GuardWait
        $isOver = $wait -ge 0 -and $wait -le $Milliseconds
        $step = if ($isOver) { [Math]::Max(1, $wait) } else { $Milliseconds }
        [SimulatedPc]::Wait($step)
        if ($isOver) { Invoke-GuardSignal -Signal "" }
        $Milliseconds -= $step
    } while ($Milliseconds -gt 0)
}
$keys = @{ Shift = 0x10; Ctrl = 0x11; Alt = 0x12; Esc = 0x1B; PrintScreen = 0x2C; L = 0x4C; S = 0x53; Win = 0x5B; RightWin = 0x5C; RightShift = 0xA1 }
function Push-Keys {
    # Presses these keys one after the other, then releases them.
    param([string[]]$Names)
    foreach ($name in $Names) { [SimulatedPc]::Key($keys[$name], $false); [SimulatedPc]::Wait(30) }
    foreach ($name in $Names) { [SimulatedPc]::Key($keys[$name], $true) }
    Invoke-Guard
}
function Copy-Gray {
    # A program copies a picture of this grey.
    param([int]$Value)
    Skip-Time 300
    [SimulatedPc]::Copy([SimulatedPc]::Gray($Value))
    Invoke-Guard
}
function Step-Brightness {
    # The brightness keys move SDR white by 20 nits, whatever it is at the moment.
    param([int]$Steps)
    [SimulatedPc]::Displays[0].Level += 250 * $Steps
}
function Set-StudioDisplayHdrSdrBrightness {
    param([int]$Percent)

    [SimulatedPc]::Displays[0].Level = 1000 + 50 * $Percent
    $other = [powershell]::Create().AddScript({
        param($name)
        $lock = New-Object System.Threading.Mutex($false, $name)
        if ($lock.WaitOne(0)) { $lock.ReleaseMutex(); $true } else { $false }
    }).AddArgument($writeMutexName)
    $script:sliderLockFree = $other.EndInvoke($other.BeginInvoke())[0]
    $other.Dispose()
}
$results = New-Object System.Collections.Generic.List[object]
function Assert-That {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $results.Add([pscustomobject]@{ Name = $Name; Passed = $Passed; Detail = $Detail })
}
function Assert-State {
    # Each argument is a property to compare, for example @{ Nits = 240; Gray = 200 }.
    param([string]$Name, [hashtable]$Expected)
    $wait = Get-GuardWait
    $picture = [SimulatedPc]::Clipboard
    $lines = @(Get-Content -LiteralPath $logPath -ErrorAction SilentlyContinue)
    $actual = @{
        Nits = @([SimulatedPc]::Displays | ForEach-Object { $_.Level / 12.5 }) -join "/"
        Writes = [SimulatedPc]::Writes
        Queries = [SimulatedPc]::Queries
        Gray = if ($picture) { $picture.GetPixel(20, 15).R } else { "none" }
        Saved = Test-Path -LiteralPath $holdPath
        Wait = if ($wait -eq 1000 * $traySeconds) { "forever" } else { $wait } # until the next look for the tray
        Lines = $lines.Count
        LastLine = "$($lines | Select-Object -Last 1)" -replace '^.+ guard: '
    }
    $wrong = @($Expected.Keys | Where-Object { [string]$actual[$_] -ne [string]$Expected[$_] } | Sort-Object |
        ForEach-Object { "$_ is $($actual[$_]), expected $($Expected[$_])" })
    Assert-That $Name ($wrong.Count -eq 0) ($wrong -join "; ")
}
function Push-WorkerKeys {
    param([string[]]$Names)
    $window = [IntPtr][long][IO.File]::ReadAllText("$workerRoot\window.txt")
    foreach ($up in 0, 0x100) {
        foreach ($name in $Names) { [SimulatedPc]::PostMessage($window, 0x00FF, [IntPtr]::Zero, [IntPtr]($keys[$name] -bor $up)) | Out-Null }
    }
}
function Assert-Worker {
    # Waits until the process has logged this line, then takes its log away, as the tray may do at any time.
    param([string]$Name, [string]$Line, [int]$Nits, [bool]$Saved)
    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
    do {
        Start-Sleep -Milliseconds 20
        $lines = @(Get-Content -LiteralPath $workerLog -ErrorAction SilentlyContinue)
        $isSaved = Test-Path -LiteralPath "$workerRoot\StudioDisplayTools\Shared\ScreenshotSdrWhite.txt"
        $isDone = $lines -match $Line -and $isSaved -eq $Saved
    } until ($isDone -or $stopwatch.ElapsedMilliseconds -gt 8000)
    Remove-Item -LiteralPath $workerLog -ErrorAction SilentlyContinue
    $level = [int][IO.File]::ReadAllText("$workerRoot\level.txt") / 12.5
    Assert-That $Name ($isDone -and $level -eq $Nits) "$level nits, saved: $isSaved, log: $($lines -join ' | ')"
}
function Assert-WorkerWaits {
    param([string]$Name)
    Start-Sleep -Milliseconds 300
    $busy = $worker.TotalProcessorTime
    Start-Sleep -Milliseconds 800
    $busy = ($worker.TotalProcessorTime - $busy).TotalMilliseconds
    Assert-That $Name ($busy -lt 50) "$busy ms in 0.8 s"
}

foreach ($folder in $fixture, $workerRoot, $deafRoot) {
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    foreach ($module in "StudioDisplayState.ps1", "StudioDisplayProcess.ps1") { Copy-Item -LiteralPath (Join-Path $SourceRoot $module) -Destination $folder }
}
try {
    # The whole script runs as a process of its own, started the way the tray does it. The checks of it come last.
    [IO.File]::WriteAllText("$workerRoot\level.txt", "3500")
    $workerText = $simulated.Replace("Test$testId-", "Worker$testId-").Replace("workerRoot = null", "workerRoot = @`"$workerRoot`"")
    # It looks after a tray of its own, which is gone without having left. Its mutex has another name than that of the real one.
    $look = "Restore-StudioDisplayTray -Root `$PSScriptRoot -Seen `$traySeen"
    if (-not $workerText.Contains($look) -or $workerText -notmatch '(?m)^\$traySeconds = \d+') { throw "The guard no longer looks after the tray." }
    $workerText = $workerText.Replace($look, "$look -MutexName Worker$testId-Tray") -replace '(?m)^\$traySeconds = \d+', '$traySeconds = 2'
    [IO.File]::WriteAllText("$workerRoot\StudioDisplayManager.pid", "999999")
    [IO.File]::WriteAllText("$workerRoot\StudioDisplayManager.ps1", '[IO.File]::AppendAllText("$PSScriptRoot\starts.txt", "$args|")')
    [IO.File]::WriteAllText($workerScript, $workerText, [Text.Encoding]::UTF8)
    Start-StudioDisplayWorker -Name HdrScreenshotGuard -Root $workerRoot -TimeoutMilliseconds 0 | Out-Null
    # In another process, Windows refuses to report the keys.
    [IO.File]::WriteAllText($deafScript, $simulated.Replace("return SimulatedPc.Register(", "return !SimulatedPc.Register("), [Text.Encoding]::UTF8)
    $deaf = Start-StudioDisplayScript -Path $deafScript -Sta
    $null = $deaf.Handle # Without it, Windows PowerShell does not learn the exit code.

    # Everything before its main part is loaded here as well.
    [IO.File]::WriteAllText("$fixture\guard.ps1", $simulated.Substring(0, $simulated.IndexOf('$createdNew = $false')), [Text.Encoding]::UTF8)
    . "$fixture\guard.ps1"
    [SimulatedPc]::HoldPath = $holdPath
    $clock = [SimulatedPc]::GuardClock
    $signals = New-Object StudioDisplayScreenshotSignals

    # --- keys that open the snipping overlay ---
    New-Pc
    Push-Keys Shift, L; Push-Keys Esc; Copy-Gray 200
    Assert-State "an idle guard does nothing and only waits" @{ Nits = 280; Queries = 0; Gray = 200; Saved = $false; Wait = "forever"; Lines = 0 }
    Push-Keys Win, Shift, S
    Assert-State "Win+Shift+S lowers SDR white at once" @{ Nits = 240; Writes = 1; Saved = $true; Wait = 15000 }
    Skip-Time 14000; Copy-Gray 200
    Assert-State "after a slow selection its picture is right, and SDR white returns" @{ Gray = 200; Nits = 280; Writes = 2; Saved = $false; Wait = "forever" }
    Copy-Gray 128
    Assert-State "a picture copied later stays as it is" @{ Gray = 128; Nits = 280; Writes = 2 }
    Push-Keys Win, Shift, S; Push-Keys Esc
    Assert-State "Esc brings SDR white back at once" @{ Nits = 280; Saved = $false; Wait = "forever" }
    Push-Keys Win, Shift, S; [SimulatedPc]::Copy($null); Skip-Time 14999
    Assert-State "copied text does not end the capture" @{ Nits = 240; Wait = 1 }
    Skip-Time 1
    Assert-State "without a picture, SDR white returns after 15 seconds" @{ Nits = 280; Saved = $false; Wait = "forever" }
    Copy-Gray 200
    Assert-State "a picture that comes even later is right as well" @{ Gray = 200; Nits = 280; Wait = "forever" }

    Push-Keys Win, Shift, S; Skip-Time 3000; Push-Keys Win, Shift, S; Skip-Time 3000
    Assert-State "a second press gives the overlay its full time again" @{ Nits = 240; Wait = 12000 }
    Copy-Gray 200
    Assert-State "and still makes only one picture" @{ Nits = 280; Wait = "forever" }
    Push-Keys Win, Shift, S; Skip-Time 2000; Push-Keys Win, Shift, S; Copy-Gray 200
    Assert-State "SDR white stays low for an overlay that opens before the picture of the first one arrives" @{ Nits = 240; Gray = 200 }
    Skip-Time 2000; Copy-Gray 200
    Assert-State "until the picture of the second one" @{ Nits = 280; Gray = 200; Wait = "forever" }

    New-Pc 240
    Push-Keys Win, Shift, S; Copy-Gray 200
    Assert-State "at the safe level there is nothing to do" @{ Nits = 240; Writes = 0; Gray = 200; Saved = $false; Wait = "forever"; Lines = 0 }
    New-Pc 280, 400, 200, 480
    [SimulatedPc]::Displays[3].Hdr = $false
    [SimulatedPc]::ListChanges = 2
    Push-Keys Win, Shift, S
    Assert-State "every HDR display above the safe level is lowered" @{ Nits = "240/240/200/480"; Writes = 2 }
    Push-Keys Esc
    Assert-State "and each one gets its own level back" @{ Nits = "280/400/200/480"; Writes = 4 }

    # --- brightness keys during a capture ---
    New-Pc 400
    Push-Keys Win, Shift, S; Step-Brightness 1; Copy-Gray 200
    Assert-State "a brighter step during a capture counts from the own level" @{ Nits = 420; Gray = 200; Saved = $false }
    Push-Keys Win, Shift, S; Step-Brightness -3; Push-Keys Esc
    Assert-State "and so do darker ones" @{ Nits = 360; Saved = $false }
    Push-Keys Win, Shift, S; Step-Brightness 2; Push-Keys Win, Shift, S
    Assert-State "the next capture is lowered again" @{ Nits = 240; Saved = $true }
    Push-Keys Esc
    Assert-State "and still knows the own level" @{ Nits = 400; Saved = $false }
    New-Pc 480
    Push-Keys Win, Shift, S; Step-Brightness 1; Copy-Gray 200
    Assert-State "480 nits is the limit" @{ Nits = 480; Saved = $false }

    # --- the tray's slider during a capture ---
    # What the slider calls is the project's own code. Only the file and the lock are those of the test.
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "StudioDisplayHid.ps1"), [ref]$null, [ref]$null)
    $slider = foreach ($name in "Invoke-StudioDisplaySdrWhiteOperation", "Set-StudioDisplayChosenBrightness") {
        $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true).Extent.Text
    }
    $slider = ($slider -join "`n").Replace('$env:LOCALAPPDATA', '$fixture').Replace('"StudioDisplayHdrSdrWhiteWrite"', '$writeMutexName')
    if ($slider -match '\$env:|New-Object System.Threading.Mutex\((?!\$false, \$writeMutexName\))') { throw "The slider reaches the real PC." }
    . ([scriptblock]::Create($slider))
    $xdr = '\\?\DISPLAY#APPAE3A#4&1a2b3c4d&0&UID69#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}'
    foreach ($end in @{ Name = "after Esc"; Do = { Push-Keys Esc } }, @{ Name = "after a picture"; Do = { Copy-Gray 200 } },
        @{ Name = "without a picture"; Do = { Skip-Time 16000 } }, @{ Name = "after a forced end"; Do = { Start-Guard } }) {
        New-Pc 400, 300
        [SimulatedPc]::Displays[0].Path = $xdr
        Push-Keys Win, Shift, S
        Set-StudioDisplayChosenBrightness -Percent 50
        Assert-State "the slider sets its level at once ($($end.Name))" @{ Nits = "280/240" }
        & $end.Do
        Assert-State "the chosen level stays $($end.Name), and the other display gets its own back" @{ Nits = "280/300"; Saved = $false; Wait = "forever" }
    }
    New-Pc 400
    [SimulatedPc]::Displays[0].Path = $xdr
    Push-Keys Win, Shift, S; Step-Brightness 1; Set-StudioDisplayChosenBrightness -Percent 40; Push-Keys Esc
    Assert-State "so does the level to which the capture had lowered it" @{ Nits = 240; Saved = $false }
    Push-Keys Win, Shift, S; Set-StudioDisplayChosenBrightness -Percent 80; Step-Brightness -1; Push-Keys Esc
    Assert-State "a brightness key after the slider counts from the chosen level" @{ Nits = 380; Saved = $false }

    Assert-That "the guard cannot put a level back while the slider sets its own" ($sliderLockFree -eq $false) "lock free: $sliderLockFree"

    # --- keys that copy the screen ---
    New-Pc 480
    Push-Keys Alt, PrintScreen
    Assert-State "Alt+PrintScreen leaves SDR white alone" @{ Nits = 480; Writes = 0; Saved = $false; Wait = 5000 }
    Push-Keys Esc; Copy-Gray 200
    Assert-State "its picture is corrected, even after Esc" @{ Gray = 145; Nits = 480; Writes = 0; Wait = "forever"; LastLine = "corrected the picture of Alt+PrintScreen: 40x30, taken at 480 nits, boost $("{0:n2}" -f 2)." }
    Assert-That "the corrected picture is a plain bitmap that outlives the guard" ([SimulatedPc]::Offered -eq "Bitmap") ([SimulatedPc]::Offered)
    Copy-Gray 200
    Assert-State "a picture copied after it stays as it is" @{ Gray = 200 }
    Push-Keys Alt, PrintScreen; Skip-Time 5000; Copy-Gray 200
    Assert-State "and so does one that comes after the time limit" @{ Gray = 200; Wait = "forever" }
    New-Pc 250
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "the smallest correction is 1.10" @{ Gray = 194 }
    New-Pc 480, 280
    [SimulatedPc]::ActiveDisplay = 1
    Push-Keys Ctrl, Alt, PrintScreen; Copy-Gray 200
    Assert-State "the correction depends on the display of the active window" @{ Gray = 191; Wait = "forever" }
    [SimulatedPc]::Displays[1].Hdr = $false
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "a window on a display without HDR needs none" @{ Gray = 200; Wait = "forever" }
    foreach ($setting in $null, 1, 0) {
        New-Pc 480
        [SimulatedPc]::PrintScreenSetting = $setting
        Push-Keys PrintScreen
        Copy-Gray 200
        $expected = if ($setting -eq 0) { @{ Nits = 480; Writes = 0; Gray = 145 } } else { @{ Nits = 480; Writes = 2; Gray = 200 } }
        Assert-State "PrintScreen with the snipping setting '$setting'" $expected
    }
    New-Pc 480
    Push-Keys Ctrl, PrintScreen; Copy-Gray 200
    Assert-State "with another key held, PrintScreen always copies" @{ Writes = 0; Gray = 145 }

    New-Pc 480
    foreach ($key in "Alt", "PrintScreen") { [SimulatedPc]::KeysDuringCorrection.Add($keys[$key]) }
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "the guard's own picture does not end a capture that began meanwhile" @{ Gray = 145; Wait = 5000 }
    Copy-Gray 200
    Assert-State "whose picture is corrected in turn" @{ Gray = 145; Wait = "forever" }
    New-Pc 480
    [SimulatedPc]::CopiedDuringCorrection = 99
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "a picture copied during the correction is not overwritten" @{ Gray = 99 }
    New-Pc 480
    [SimulatedPc]::FailingReads = 3
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "a clipboard that is busy at first is read again" @{ Gray = 145 }

    # --- keys that are held down ---
    New-Pc 480, 280
    [SimulatedPc]::ActiveDisplay = 1
    foreach ($key in "Alt", "PrintScreen") { [SimulatedPc]::Key($keys[$key], $false) }
    Copy-Gray 200
    for ($i = 1; $i -le 6; $i++) {
        [SimulatedPc]::Wait(33)
        [SimulatedPc]::Key($keys.PrintScreen, $false)
        if ($i % 3 -eq 0) { [SimulatedPc]::Copy([SimulatedPc]::Gray(200)) } # Windows skips some repeats.
        Invoke-Guard
    }
    foreach ($key in "Alt", "PrintScreen") { [SimulatedPc]::Key($keys[$key], $true) }
    Copy-Gray 200
    Assert-State "a held Alt+PrintScreen copies again and again, and even a picture after its release is corrected" @{ Gray = 191; Writes = 0 }
    Skip-Time 700; Copy-Gray 200
    Assert-State "but none that comes a second later" @{ Gray = 200; Wait = "forever" }
    New-Pc 480
    for ($i = 0; $i -lt 20; $i++) { [SimulatedPc]::Key($keys.PrintScreen, $false); [SimulatedPc]::Wait(33) }
    Skip-Time 1000; Copy-Gray 200
    Assert-State "a held PrintScreen opens the overlay once" @{ Nits = 480; Writes = 2; Gray = 200; Wait = "forever" }
    New-Pc
    foreach ($key in "Win", "Shift", "S") { [SimulatedPc]::Down.Add($keys[$key]); [SimulatedPc]::Key($keys[$key], $false) }
    [SimulatedPc]::Wait(1000) # the longest delay before a key repeats
    foreach ($part in 1, 2) {
        for ($i = 0; $i -lt 10; $i++) { [SimulatedPc]::Key($keys.S, $false); [SimulatedPc]::Wait(33) }
        Copy-Gray 200
    }
    Assert-State "and so does a held Win+Shift+S" @{ Nits = 280; Writes = 2; Wait = "forever" }

    # --- what counts as a key press ---
    New-Pc 480
    [SimulatedPc]::Time = [int]::MaxValue # The message clock turns negative after 24.9 days.
    [SimulatedPc]::Copy([SimulatedPc]::Gray(200))
    [SimulatedPc]::Key($keys.Alt, $false); [SimulatedPc]::Key($keys.PrintScreen, $false)
    Invoke-Guard
    Assert-State "a picture belongs to its key even if Windows reports the picture first" @{ Gray = 145; Wait = "forever" }
    New-Pc
    Push-Keys Win, S; Push-Keys Shift, S; Push-Keys Ctrl, Win, Shift, S
    Assert-State "other combinations with S mean nothing" @{ Writes = 0; Wait = "forever" }
    Push-Keys RightWin, RightShift, S
    Assert-State "the right-hand keys count as well" @{ Nits = 240 }
    New-Pc
    foreach ($key in "Win", "L") { [SimulatedPc]::Key($keys[$key], $false) }
    [SimulatedPc]::Wait(5000)
    Push-Keys Shift, S
    Assert-State "a Win key that was released on the lock screen is not held" @{ Writes = 0; Wait = "forever" }
    [SimulatedPc]::Key($keys.Win, $false)
    [SimulatedPc]::Down.Add($keys.Win)
    [SimulatedPc]::Wait(5000)
    Push-Keys Shift, S
    Assert-State "one that has been down for long is" @{ Nits = 240 }

    # --- failures ---
    New-Pc 480, 280
    [SimulatedPc]::Displays[1].WriteError = 5
    Push-Keys Win, Shift, S
    Assert-State "if one display cannot be lowered, all keep their own level" @{ Nits = "480/280"; Saved = $false; Wait = 15000 }
    Copy-Gray 200
    Assert-State "and the picture is corrected instead" @{ Gray = 145; Wait = "forever" }
    Push-Keys Win, Shift, S; Skip-Time 2000; Push-Keys Win, Shift, S; Copy-Gray 200; Skip-Time 2000; Copy-Gray 200
    Assert-State "so is the picture of a second overlay" @{ Gray = 145; Wait = "forever" }
    Copy-Gray 200
    Assert-State "but none after it" @{ Gray = 200 }
    New-Pc 480
    [SimulatedPc]::Displays[0].IgnoresWrites = $true
    Push-Keys Win, Shift, S; Copy-Gray 200
    Assert-State "a display that ignores the new level counts as a failure" @{ Nits = 480; Gray = 145; Saved = $false }
    Push-Keys Win, Shift, S; Push-Keys Esc; Copy-Gray 200
    Assert-State "after Esc there is no picture to correct" @{ Gray = 200; Wait = "forever" }
    New-Pc 480
    [SimulatedPc]::TakeMutex($writeMutexName, 700, $false)
    Push-Keys Win, Shift, S; Copy-Gray 200
    Assert-State "SDR white stays alone while a brightness key changes it" @{ Writes = 0; Gray = 145 }
    [SimulatedPc]::TakeMutex($writeMutexName, 0, $true)
    Push-Keys Win, Shift, S
    Assert-State "a program that crashed while changing it does not matter" @{ Nits = 240 }
    [SimulatedPc]::Displays[0].WriteError = 5
    Remove-Item -LiteralPath $logPath
    Push-Keys Esc; Skip-Time 10000
    Assert-State "a level that cannot be put back is tried again, with one log line" @{ Nits = 240; Saved = $true; Wait = 5000; Lines = 1 }
    [SimulatedPc]::Displays[0].WriteError = 0
    Push-Keys Win, Shift, S
    Assert-State "but not while the overlay opens again" @{ Nits = 240; Saved = $true; Wait = 5000 }
    Skip-Time 5000
    Assert-State "until it is back" @{ Nits = 480; Saved = $false; Wait = "forever" }
    foreach ($index in 0, 1) {
        New-Pc 480, 400
        Push-Keys Win, Shift, S
        [SimulatedPc]::Displays[$index].WriteError = 5
        Push-Keys Esc
        Assert-State "display $index refuses its own level, but the other one gets it" @{ Nits = ("240/400", "480/240")[$index]; Saved = $true; Wait = 5000 }
        [SimulatedPc]::Displays[$index].WriteError = 0
        Skip-Time 5000
        Assert-State "display $index gets it later" @{ Nits = "480/400"; Saved = $false; Wait = "forever" }
    }

    # --- a guard that is ended by force ---
    New-Pc 480
    Push-Keys Win, Shift, S
    Assert-That "the own level is saved before SDR white is lowered" ([SimulatedPc]::UnsavedWrites -eq 0 -and [SimulatedPc]::Writes -eq 1) "$([SimulatedPc]::UnsavedWrites) of $([SimulatedPc]::Writes) writes came before the file"
    Start-Guard
    Assert-State "the next guard puts back what a capture left behind" @{ Nits = 480; Saved = $false; Wait = "forever" }
    Push-Keys Win, Shift, S; Step-Brightness 1; Start-Guard
    Assert-State "but not over a level that was chosen meanwhile" @{ Nits = 260; Saved = $false; Wait = "forever" }
    New-Pc 480
    Push-Keys Win, Shift, S
    $display = [SimulatedPc]::Displays[0]
    [SimulatedPc]::Displays.Clear()
    Start-Guard
    Assert-State "the level of a display that is gone is kept" @{ Saved = $true; Wait = 5000 }
    [SimulatedPc]::Displays.Add($display); Skip-Time 5000
    Assert-State "until the display returns" @{ Nits = 480; Saved = $false; Wait = "forever" }
    foreach ($ended in $true, $false) {
        New-Pc 260
        [SimulatedPc]::Displays[0].Path = $xdr
        Push-Keys Win, Shift, S
        [SimulatedPc]::Displays[0].Path = $xdr.Replace("UID69", "UID70")
        if ($ended) { Start-Guard } else { Push-Keys Esc }
        Assert-State "a display that has moved to another port gets its own level, too (guard ended: $ended)" @{ Nits = 260; Saved = $false; Wait = "forever" }
    }
    New-Pc 400, 240
    [SimulatedPc]::Displays[0].Path = $xdr
    [SimulatedPc]::Displays[1].Path = $xdr.Replace("APPAE3A", "LAP0001")
    Push-Keys Win, Shift, S
    $gone = [SimulatedPc]::Displays[0]
    [SimulatedPc]::Displays.RemoveAt(0)
    Push-Keys Esc
    Assert-State "another model does not get the level of a display that is gone" @{ Nits = 240; Saved = $true }
    [SimulatedPc]::Displays.Insert(0, $gone)
    Skip-Time 6000
    Assert-State "that display gets it when it is back" @{ Nits = "400/240"; Saved = $false }
    foreach ($own in 240, 200) {
        New-Pc $own, 480
        foreach ($index in 0, 1) { [SimulatedPc]::Displays[$index].Path = $xdr.Replace("UID69", "UID$index") }
        Push-Keys Win, Shift, S; Push-Keys Esc
        Assert-State "of two equal displays, each keeps its own level ($own nits)" @{ Nits = "$own/480"; Saved = $false }
    }
    Push-Keys Win, Shift, S
    [SimulatedPc]::Displays.RemoveAt(1)
    Push-Keys Esc
    Assert-State "also when the other one is gone" @{ Nits = 200; Saved = $true }
    New-Pc 480
    [IO.File]::WriteAllText($holdPath, "{ damaged")
    Start-Guard
    Assert-State "a damaged file does not matter" @{ Nits = 480; Wait = "forever" }

    # --- another safe level ---
    . "$fixture\guard.ps1" -SafeSdrWhiteNits 200
    New-Pc 400
    Push-Keys Win, Shift, S; Step-Brightness 1
    Assert-State "SDR white is lowered to the chosen safe level" @{ Nits = 220 }
    Copy-Gray 200
    Assert-State "from which a brightness step counts" @{ Nits = 420 }
    New-Pc 480
    Push-Keys Alt, PrintScreen; Copy-Gray 200
    Assert-State "the largest correction is 2.20" @{ Gray = 134 }
    . "$fixture\guard.ps1"

    # --- the correction ---
    $wrong = @(foreach ($boost in 1.1, (280 / 240), (400 / 240), 2, 2.2) { [SimulatedPc]::CountWrongPixels($boost) })
    Assert-That "the correction gives the same colours as the first guard" ("$wrong" -eq "0 0 0 0 0") "wrong pixels for each boost: $wrong"
    $picture = New-Object System.Drawing.Bitmap 5120, 2880, Format32bppRgb
    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
    [StudioDisplayScreenshotToneMap]::Apply($picture, 2)
    Assert-That "a picture of the whole XDR takes less than 200 ms" ($stopwatch.ElapsedMilliseconds -lt 200) "$($stopwatch.ElapsedMilliseconds) ms"
    $picture.Dispose()

    # --- what it shares with other programs ---
    $brightnessKeys = [IO.File]::ReadAllText((Join-Path $SourceRoot "StudioDisplayHid.ps1"))
    $lockName = $writeMutexName.Replace("Test$testId-", "")
    Assert-That "brightness keys take the same lock" ($brightnessKeys -match "WriteMutexName = `"$lockName`";") $lockName
    New-Pc
    $other = New-Object IO.FileStream $logPath, OpenOrCreate, ([Security.AccessControl.FileSystemRights]"Read, Write, Delete"), "ReadWrite, Delete", 4096, None
    try {
        Write-GuardLog "one"
        Rename-Item -LiteralPath $logPath -NewName "old.log"
        Write-GuardLog "two"
    }
    finally { $other.Dispose() }
    $lines = @(Get-Content -LiteralPath "$fixture\old.log", $logPath)
    $format = '^\d{4}(-\d\d){2} \d\d(:\d\d){2}\.\d{3} HDR screenshot guard: '
    Assert-That "another program may write or rename the log at the same time" ($lines.Count -eq 2 -and $lines[0] -match "${format}one$" -and $lines[1] -match "${format}two$") ($lines -join " | ")
    $locked = $null
    for ($try = 1; -not $locked; $try++) {
        # A virus scanner may still read the new file.
        try { $locked = [IO.File]::Open($logPath, "Open", "Read", "None") } catch { if ($try -ge 50) { throw }; Start-Sleep -Milliseconds 100 }
    }
    try { Write-GuardLog "three" } finally { $locked.Dispose() }
    Assert-State "a line that cannot be written is lost without an error" @{ Lines = 1 }

    # --- the whole script ---
    $StudioDisplayWorkers.HdrScreenshotGuard.Mutex = "Worker$testId-StudioDisplayHdrScreenshotGuard" # The guard above has loaded the real names.
    for ($try = 0; $try -lt 150 -and -not (Test-Path -LiteralPath "$workerRoot\starts.txt"); $try++) { Start-Sleep -Milliseconds 100 }
    $started = [string](Get-Content -LiteralPath "$workerRoot\starts.txt" -ErrorAction SilentlyContinue)
    Assert-That "the guard starts a tray that is gone without having left, and has it go on" ($started -eq "-After end -Times 1|") $started
    Remove-Item -LiteralPath "$workerRoot\StudioDisplayManager.pid"
    Assert-Worker "the script starts and leaves SDR white alone" 'started with PID \d+\.' 280 $false
    $worker = Get-StudioDisplayPidFileProcess -Path "$workerRoot\HdrScreenshotGuard.pid"
    Assert-That "it holds its mutex and is named by its pid file" ($worker -and (Test-StudioDisplayWorker -Name HdrScreenshotGuard)) "process: $($worker.Id)"
    $second = Start-StudioDisplayScript -Path $workerScript -Sta
    $null = $second.Handle
    Assert-WorkerWaits "an idle guard uses no processor time"
    $second.WaitForExit(8000) | Out-Null
    Assert-That "a second guard leaves at once" ($second.ExitCode -eq 0 -and (Get-Content -LiteralPath "$workerRoot\HdrScreenshotGuard.pid") -eq $worker.Id) "exit code $($second.ExitCode)"
    $deaf.WaitForExit(8000) | Out-Null
    $line = Get-Content -LiteralPath "$deafRoot\SystemBrightnessMirror.log" -ErrorAction SilentlyContinue | Select-Object -Last 1
    Assert-That "a guard that cannot hear the keys logs the reason and leaves" ($deaf.ExitCode -eq 1 -and $line -match ' guard: stopped: .' -and -not (Test-Path -LiteralPath "$deafRoot\HdrScreenshotGuard.pid")) "exit code $($deaf.ExitCode), log: $line"

    Push-WorkerKeys Win, Shift, S
    Assert-Worker "the keys reach it" 'lowered SDR white for Win\+Shift\+S: 280 -> 240 nits\.' 240 $true
    $latency = [IO.File]::ReadAllText("$workerRoot\latency.txt")
    Assert-That "the first press after a start takes less than 150 ms" ([int]$latency -lt 150) "$latency ms"
    Push-WorkerKeys Esc
    Assert-Worker "and Esc" 'restored SDR white: 280 nits\.' 280 $false
    Push-WorkerKeys Win, Shift, S
    Assert-Worker "a second capture starts" 'lowered SDR white' 240 $true
    Assert-WorkerWaits "nor does one that waits for a picture"

    $stopped = Stop-StudioDisplayWorker -Name HdrScreenshotGuard -Root $workerRoot
    [IO.File]::WriteAllText($workerScript, $workerText.Replace("15000", "300"), [Text.Encoding]::UTF8) # ms to wait for a picture
    Start-StudioDisplayWorker -Name HdrScreenshotGuard -Root $workerRoot | Out-Null
    Assert-Worker "after a forced end during a capture, the next start puts SDR white back" 'restored SDR white: 280 nits\.' 280 $false
    Assert-That "the forced end had worked" $stopped
    Push-WorkerKeys Win, Shift, S
    Assert-Worker "without a picture, it wakes up by itself and does the same" 'restored SDR white: 280 nits\.' 280 $false
}
catch { Assert-That "the test runs to its end" $false "$_ $($_.InvocationInfo.PositionMessage)" }
finally {
    Get-StudioDisplayScriptProcess -Path $workerScript, $deafScript | ForEach-Object { Stop-StudioDisplayProcess -Process $_ | Out-Null }
    Remove-Item -LiteralPath $fixture -Recurse -Force
}

foreach ($result in $results) {
    if ($result.Passed) { Write-Host "[PASS] $($result.Name)" }
    else { Write-Host "[FAIL] $($result.Name) - $($result.Detail)" }
}
$failed = @($results | Where-Object { -not $_.Passed }).Count
Write-Host "$($results.Count - $failed) passed, $failed failed."
if ($failed -gt 0) { exit 1 }
exit 0
