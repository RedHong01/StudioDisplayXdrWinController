# Where the interface meets Windows: the start of WPF, the tray icon, notices, the entries in the Start menu and in the menu of
# the desktop, a tray that is stuck, the request to open the panel, and what Windows says about colours, contrast, motion and
# the lid. Loading this file only defines functions. Needs StudioDisplayProcess.ps1 and StudioDisplayState.ps1.

# The name of this program for Windows. The shortcut in the Start menu carries it too, and that is where a notice and a
# window on the taskbar get their name and their icon from.
$studioDisplayAppId = "StudioDisplay.XdrWinController"

# --- the start

# One compilation for everything that the tray needs, because each one takes a noticeable part of its start.
function Initialize-StudioDisplayShellApi {
    if ("StudioDisplayShellApi" -as [type]) { return }

    Add-Type -AssemblyName System.Windows.Forms, System.Drawing, WindowsBase
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing, WindowsBase -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using System.Windows.Threading;
#pragma warning disable 0649 // Windows knows the fields that nothing here sets.

public static class StudioDisplayShellApi {
    [StructLayout(LayoutKind.Sequential)]
    struct Edges { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    struct IconName { public int Size; public IntPtr Window; public int Id; public Guid Item; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct IconData {
        public int Size; public IntPtr Window; public int Id, Flags, Message; public IntPtr Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public int State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public int Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public int InfoFlags; public Guid Item; public IntPtr InfoIcon;
    }

    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern IntPtr GetThreadDpiAwarenessContext();
    [DllImport("user32.dll")] static extern bool AreDpiAwarenessContextsEqual(IntPtr one, IntPtr other);
    [DllImport("user32.dll")] static extern bool ChangeWindowMessageFilter(int message, int action);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int RegisterWindowMessage(string name);
    [DllImport("user32.dll")] static extern int GetDpiForSystem();
    [DllImport("user32.dll")] static extern int GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] static extern int GetSystemMetricsForDpi(int index, int dpi);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string kind, string title);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int parameter, out int value, int change);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr window, int message, IntPtr first, IntPtr second, int flags, int milliseconds, out IntPtr result);
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref IconName icon, out Edges edges);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern bool Shell_NotifyIcon(int message, ref IconData data);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool GetUserPreferredUILanguages(int flags, out int count, [Out] char[] names, ref int length);
    [DllImport("powrprof.dll")] [return: MarshalAs(UnmanagedType.U1)] static extern bool GetPwrCapabilities(byte[] capabilities);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool SetProcessWorkingSetSize(IntPtr process, IntPtr least, IntPtr most);

    // Windows takes the pages that this process does not use, and brings each one back when it is needed.
    public static bool GiveMemoryBack() { return SetProcessWorkingSetSize(GetCurrentProcess(), new IntPtr(-1), new IntPtr(-1)); }

    // Windows leaves the scaling to this process from now on, on every display. It stretches the windows otherwise.
    public static bool ScaleForEachDisplay() {
        IntPtr each = new IntPtr(-4); // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
        return SetProcessDpiAwarenessContext(each) || AreDpiAwarenessContextsEqual(GetThreadDpiAwarenessContext(), each);
    }

    // Explorer announces a new taskbar with this message, and .NET then adds the icon again. A tray with administrator rights
    // would not get it, because Explorer has normal rights.
    public static void AllowTaskbarMessage() { ChangeWindowMessageFilter(RegisterWindowMessage("TaskbarCreated"), 1); }

    // The languages of Windows in the order that the user prefers, such as zh-CN and en-US.
    public static string[] GetLanguages() {
        const int byName = 8;
        int count, length = 0;
        if (!GetUserPreferredUILanguages(byName, out count, null, ref length) || length == 0) return new string[0];
        char[] names = new char[length];
        if (!GetUserPreferredUILanguages(byName, out count, names, ref length)) return new string[0];
        return new string(names).Split(new[] { '\0' }, StringSplitOptions.RemoveEmptyEntries);
    }

    public static int GetTrayIconSize() {
        IntPtr taskbar = FindWindow("Shell_TrayWnd", null);
        int dpi = taskbar == IntPtr.Zero ? 0 : GetDpiForWindow(taskbar);
        return GetSystemMetricsForDpi(49, dpi == 0 ? GetDpiForSystem() : dpi); // SM_CXSMICON
    }

    public static Rectangle GetTrayIconRect(IntPtr window, int id) {
        IconName icon = new IconName();
        icon.Size = Marshal.SizeOf(icon); icon.Window = window; icon.Id = id;
        Edges edges;
        if (Shell_NotifyIconGetRect(ref icon, out edges) != 0) return Rectangle.Empty;
        return Rectangle.FromLTRB(edges.Left, edges.Top, edges.Right, edges.Bottom);
    }

    public static bool FocusTrayIcon(IntPtr window, int id) {
        IconData icon = new IconData();
        icon.Size = Marshal.SizeOf(icon); icon.Window = window; icon.Id = id;
        return Shell_NotifyIcon(3, ref icon); // NIM_SETFOCUS
    }

    // A tray that is ended leaves its icon behind until the mouse moves over it.
    public static void RemoveTrayIcon(IntPtr window, int id) {
        IconData icon = new IconData();
        icon.Size = Marshal.SizeOf(icon); icon.Window = window; icon.Id = id;
        Shell_NotifyIcon(2, ref icon); // NIM_DELETE
    }

    // Whether there is a taskbar that answers and does not know this icon. Windows drops an icon that is added while the taskbar
    // is stuck, and .NET does not notice.
    public static bool IsTrayIconLost(IntPtr window, int id) {
        IntPtr taskbar = FindWindow("Shell_TrayWnd", null), result;
        const int abortIfHung = 2;
        if (taskbar == IntPtr.Zero || SendMessageTimeout(taskbar, 0, IntPtr.Zero, IntPtr.Zero, abortIfHung, 2000, out result) == IntPtr.Zero) return false;
        IconData icon = new IconData();
        icon.Size = Marshal.SizeOf(icon); icon.Window = window; icon.Id = id;
        return !Shell_NotifyIcon(1, ref icon); // NIM_MODIFY, without anything to change
    }

    // Returns the content of an icon file with these square pictures. An icon that comes from Bitmap.GetHicon has dark edges,
    // because its soft pixels are multiplied by their opacity twice.
    public static byte[] GetIconFile(params Bitmap[] pictures) {
        byte[][] contents = Array.ConvertAll<Bitmap, byte[]>(pictures, GetIconPicture);
        MemoryStream file = new MemoryStream();
        BinaryWriter to = new BinaryWriter(file);
        to.Write((short)0); to.Write((short)1); to.Write((short)pictures.Length);
        int start = 6 + 16 * pictures.Length;
        for (int i = 0; i < pictures.Length; i++) {
            byte size = (byte)pictures[i].Width; // 256 becomes 0, as it has to.
            to.Write(size); to.Write(size); to.Write((short)0); to.Write((short)1); to.Write((short)32);
            to.Write(contents[i].Length); to.Write(start);
            start += contents[i].Length;
        }
        foreach (byte[] content in contents) to.Write(content);
        return file.ToArray();
    }

    static byte[] GetIconPicture(Bitmap picture) {
        MemoryStream content = new MemoryStream();
        int size = picture.Width;
        if (size >= 256) { picture.Save(content, ImageFormat.Png); return content.ToArray(); }

        BinaryWriter to = new BinaryWriter(content);
        to.Write(40); to.Write(size); to.Write(2 * size); to.Write((short)1); to.Write((short)32); // BITMAPINFOHEADER
        for (int i = 0; i < 6; i++) to.Write(0);
        BitmapData pixels = picture.LockBits(new Rectangle(0, 0, size, size), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] row = new byte[4 * size];
        for (int y = size - 1; y >= 0; y--) {
            Marshal.Copy(new IntPtr(pixels.Scan0.ToInt64() + y * pixels.Stride), row, 0, row.Length);
            to.Write(row);
        }
        picture.UnlockBits(pixels);
        to.Write(new byte[(size + 31) / 32 * 4 * size]); // The mask is only for icons without opacity.
        return content.ToArray();
    }

    public static bool IsMotionWanted() {
        int wanted;
        return !SystemParametersInfo(0x1042, 0, out wanted, 0) || wanted != 0; // SPI_GETCLIENTAREAANIMATION
    }

    public static bool HasLid() {
        byte[] capabilities = new byte[256]; // SYSTEM_POWER_CAPABILITIES has 76
        return GetPwrCapabilities(capabilities) && capabilities[2] != 0;
    }
}

// Ends a tray that is stuck and starts it again. A program that is stuck can do nothing for itself, so this has threads of its
// own.
// - The tray says at least once a second that it is there. When that stays away for too long, the next tray is started and
//   this one ended. A taskbar that is stuck itself holds up whoever changes an icon for half a minute, so it takes longer.
// - WPF draws on a thread of its own as well. When that one ends with an error, for example because Windows' own drawing
//   (dwm.exe) has crashed, no window of this process ever changes again, and WPF only says so to whoever changes one. So it is
//   asked once a second. That takes a tenth of a millisecond, and if there is no answer, the tray does not wait for it.
public static class StudioDisplayWatch {
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process, int code);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);

    static readonly Stopwatch age = new Stopwatch();
    static readonly ManualResetEvent tidy = new ManualResetEvent(false), tidied = new ManualResetEvent(false);
    static string program, arguments, folder, log;
    static IntPtr window;
    static int icon, limit, times, beats, answers, missed, stuck, said, well;
    static long beatAt;
    static volatile bool shown, asking, leaving, ended, lost;
    static volatile string doing = "", broken = "";

    // The error that has ended the drawing, or "".
    public static string Broken { get { return broken; } }
    // What has stopped the tray can last. So the second start follows after 15 seconds at the earliest, the third after a minute,
    // and all others after ten minutes. There is none while Windows shuts down (SM_SHUTTINGDOWN).
    public static bool Ready { get { return age.Elapsed.TotalSeconds >= new int[] { 0, 15, 60, 600 }[Math.Min(times, 3)] && GetSystemMetrics(0x2000) == 0; } }

    // Times: how often in a row the tray has been started again before this one. This loads nothing of WPF and opens no window,
    // so it can run before Windows is told who scales the windows.
    public static void Begin(string program, string arguments, string folder, string log, int seconds, int times) {
        StudioDisplayWatch.program = program; StudioDisplayWatch.arguments = arguments; StudioDisplayWatch.folder = folder; StudioDisplayWatch.log = log;
        StudioDisplayWatch.times = times; limit = seconds; beatAt = DateTime.UtcNow.Ticks;
        age.Start();
        Start(Look, ApartmentState.MTA);
        Start(Tend, ApartmentState.MTA);
    }

    // The tray has its icon now, and WPF is there.
    public static void Go(IntPtr window, int icon) {
        StudioDisplayWatch.icon = icon; StudioDisplayWatch.window = window;
        Start(Ask, ApartmentState.STA);
    }

    static void Start(ThreadStart work, ApartmentState kind) {
        Thread thread = new Thread(work);
        thread.IsBackground = true;
        thread.SetApartmentState(kind);
        thread.Start();
    }

    // Doing: what the tray does next, for the log. Shown: whether the next tray would have to open the repair window.
    public static void Beat(string doing, bool shown) {
        int was = Interlocked.Exchange(ref missed, 0);
        if (was >= 5) { Interlocked.Add(ref stuck, was); Interlocked.Exchange(ref said, was); }
        StudioDisplayWatch.doing = doing; StudioDisplayWatch.shown = shown;
        Interlocked.Exchange(ref beatAt, DateTime.UtcNow.Ticks);
        Interlocked.Increment(ref beats);
    }

    // For how many seconds the tray was stuck since the last question. It was not asleep then.
    public static int TakeStuck() { return Interlocked.Exchange(ref stuck, 0); }

    // Whether the taskbar has lost the icon. It is asked again before this is true once more.
    public static bool TakeLost() { bool was = lost; lost = false; return was; }

    // The tray leaves. If it is still there after a minute, it is ended: nobody could start it again.
    public static void Leave() { leaving = true; }
    public static void End() { ended = true; }

    static void Look() {
        int beat = 0, answer = 0, silent = 0;
        string held = "";
        for (int left = 0; left < Math.Min(60, 3 * limit); ) {
            Thread.Sleep(1000); // Only what this thread has waited itself counts. A PC that slept is no tray that is stuck.
            if (ended) return;
            if (leaving) { left++; continue; }

            int now = Thread.VolatileRead(ref beats), gone = 0;
            if (now == beat) { gone = Interlocked.Increment(ref missed); held = doing; }
            else {
                Interlocked.Exchange(ref missed, 0);
                beat = now;
                int was = Interlocked.Exchange(ref said, 0);
                if (was > 0) Say("The tray did not answer for " + was + " s: " + held + ".");
            }
            int drawn = Thread.VolatileRead(ref answers);
            silent = asking && drawn == answer ? silent + 1 : 0;
            answer = drawn;
            if (gone == 0 && silent == 0 && broken == "") well++;

            int most = age.Elapsed.TotalSeconds < 60 ? 2 * limit : limit; // In the first minute Windows itself may still be starting.
            if ((gone < most && silent < most) || !Ready) continue;
            if (gone >= most) Again("hang", "The tray has not answered for " + gone + " s: " + held + ".");
            // The tray hears of this as of a drawing that has ended, and chooses the moment. If it does not, this comes round again.
            else if (broken == "") broken = "Windows has not drawn them for " + silent + " s.";
            else Again("drawing", "The windows of the tray have not been drawn for " + silent + " s.");
            silent = 0;
            Interlocked.Exchange(ref missed, 0);
        }
        Say("The tray has not ended by itself: " + doing + ".");
        // With this file, a service would take it for a tray that has to be started again.
        try { File.Delete(Path.Combine(folder, "StudioDisplayManager.pid")); } catch (Exception) { }
        TerminateProcess(GetCurrentProcess(), 0);
    }

    // Looks after the icon and takes it away at the end. When the taskbar is stuck, both can wait for half a minute, and nothing
    // else may wait with them.
    static void Tend() {
        while (!tidy.WaitOne(10000)) {
            if (window != IntPtr.Zero && !leaving && !ended && StudioDisplayShellApi.IsTrayIconLost(window, icon)) lost = true;
        }
        if (window != IntPtr.Zero) StudioDisplayShellApi.RemoveTrayIcon(window, icon);
        tidied.Set();
    }

    static void Ask() {
        // Whatever goes wrong here, only this question is missing then.
        try {
            const BindingFlags own = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static;
            Type media = Type.GetType("System.Windows.Media.MediaContext, PresentationCore, Version=4.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35");
            object context = media.GetMethod("From", own).Invoke(null, new object[] { Dispatcher.CurrentDispatcher });
            object channel = media.GetProperty("Channel", own).GetValue(context, null);
            MethodInfo flush = channel.GetType().GetMethod("SyncFlush", own);
            DispatcherTimer timer = new DispatcherTimer();
            timer.Interval = TimeSpan.FromSeconds(1);
            timer.Tick += delegate {
                asking = true;
                try { flush.Invoke(channel, null); }
                catch (TargetInvocationException e) { broken = e.InnerException.Message; timer.Stop(); }
                asking = false;
                Interlocked.Increment(ref answers);
            };
            timer.Start();
            Dispatcher.Run();
        }
        catch (Exception e) { Say("The drawing of the windows cannot be watched: " + e.Message); }
    }

    // Starts the next tray and ends this one at once. The usual goodbyes are left out, because they could hang as well. What the
    // tray has started goes on: the services, a repair. Returns only if Windows does not start the next one.
    public static void Again(string why, string reason) {
        int next = well >= 600 ? 1 : times + 1; // Only the time in which all was well counts, not that of waiting for this.
        // What has passed since the tray has answered, but was not waited here, the PC has slept.
        double slept = (DateTime.UtcNow.Ticks - Interlocked.Read(ref beatAt)) / (double)TimeSpan.TicksPerSecond - Thread.VolatileRead(ref missed);
        try {
            ProcessStartInfo start = new ProcessStartInfo(program, arguments + " -After " + why + " -Times " + next + (slept > 30 ? " -Slept" : "") + (shown ? " -ShowWindow" : ""));
            start.WorkingDirectory = folder;
            // Not through the shell of Windows: it would wait for a lock that a thread that is stuck can hold.
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            using (Process.Start(start)) { }
        }
        catch (Exception e) { Say(reason + " It cannot be started again: " + e.Message); return; }
        Say(reason + " It is ended and started again.");
        tidy.Set();
        tidied.WaitOne(1000);
        TerminateProcess(GetCurrentProcess(), 1);
    }

    static void Say(string text) {
        byte[] line = Encoding.UTF8.GetBytes(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff", CultureInfo.InvariantCulture) + " " + text + "\r\n");
        try {
            using (FileStream to = new FileStream(log, FileMode.Append, FileSystemRights.AppendData, FileShare.ReadWrite | FileShare.Delete, 4096, FileOptions.None)) to.Write(line, 0, line.Length);
        }
        catch (Exception) { }
    }
}

// An invisible window. The programs of the brightness keys tell it what they have done, and Windows tells it when colours,
// contrast, motion or scaling have changed.
public sealed class StudioDisplayKeyWindow : NativeWindow, IDisposable {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int RegisterWindowMessage(string name);
    [DllImport("user32.dll")] static extern bool ChangeWindowMessageFilterEx(IntPtr window, int message, int action, IntPtr result);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, int message, IntPtr first, IntPtr second);

    const int Later = 0x8000; // WM_APP
    readonly int notice;
    bool waiting;
    public event Action<int, int> Arrived;
    public event Action Changed;

    public StudioDisplayKeyWindow(string name) {
        notice = RegisterWindowMessage(name);
        CreateHandle(new CreateParams { Caption = name });
        // A tray with administrator rights gets these from programs with normal rights only if it says so.
        foreach (int message in new int[] { notice, 0x15, 0x1A, 0x31A }) ChangeWindowMessageFilterEx(Handle, message, 1, IntPtr.Zero);
    }

    public void Dispose() { DestroyHandle(); }

    protected override void WndProc(ref Message m) {
        if (m.Msg == notice) {
            int to = (int)m.WParam.ToInt64(), control = (int)m.LParam.ToInt64(); // Any program can send this.
            if (Arrived != null && to >= -1 && to <= 100 && (control == 1 || control == 2)) Arrived(to, control);
            return;
        }
        if (m.Msg == Later) {
            waiting = false;
            if (Changed != null) Changed();
            return;
        }
        base.WndProc(ref m);
        switch (m.Msg) {
            // WM_SYSCOLORCHANGE, WM_SETTINGCHANGE, WM_DISPLAYCHANGE, WM_DPICHANGED, WM_THEMECHANGED. One change brings several
            // of them, and Windows waits until each is handled.
            case 0x15: case 0x1A: case 0x7E: case 0x2E0: case 0x31A:
                if (!waiting) waiting = PostMessage(Handle, Later, IntPtr.Zero, IntPtr.Zero);
                break;
        }
    }

    // Without this an error in one of the script blocks would leave no trace.
    protected override void OnThreadException(Exception e) { Application.OnThreadException(e); }
}

// Hears what becomes of a notice. Windows calls on a thread of its own, where no script can run, so the tray's goes on.
public sealed class StudioDisplayToastListener {
    readonly Dispatcher tray = Dispatcher.CurrentDispatcher;
    readonly Action<string, string> invoke;
    readonly string key;
    public volatile bool Quiet;

    public StudioDisplayToastListener(Action<string, string> invoke, string key) { this.invoke = invoke; this.key = key; }
    public void Activated(object toast, object arguments) { tray.BeginInvoke(invoke, "note:open", key); }
    public void Dismissed(object toast, object arguments) { if (!Quiet) tray.BeginInvoke(invoke, "note:close", key); }
}
"@
}

# Prepares this process for the panel. It has to run before the first window: Windows does not change the scaling of a
# process that has one. Returns whether Windows leaves the scaling to it.
function Initialize-StudioDisplayShell {
    Initialize-StudioDisplayShellApi
    [StudioDisplayShellApi]::AllowTaskbarMessage()
    # A PowerShell process gets the behaviour of .NET 4.0. A screen reader would hear nothing of a change, and a window
    # would keep its number of pixels on a display with another scaling.
    foreach ($version in "", ".2", ".3", ".4", ".5") { [AppContext]::SetSwitch("Switch.UseLegacyAccessibilityFeatures$version", $false) }
    [AppContext]::SetSwitch("Switch.System.Windows.DoNotScaleForDpiChanges", $false)
    $scales = [StudioDisplayShellApi]::ScaleForEachDisplay()

    # PresentationCore chooses one scaling for all displays as soon as it is loaded, unless the choice has been made.
    Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsFormsIntegration
    # Without the graphics driver, which a repair restarts, and with 130 MB less memory.
    [System.Windows.Media.RenderOptions]::ProcessRenderMode = "SoftwareOnly"
    if (-not [System.Windows.Application]::Current) {
        $application = New-Object System.Windows.Application
        $application.ShutdownMode = "OnExplicitShutdown" # Closing the last window would end WPF for this process.
        # An error in an event handler of a WPF window would end the tray. It goes where those of WinForms go.
        [System.Windows.Threading.Dispatcher]::CurrentDispatcher.add_UnhandledException({
            param($source, $eventArgs)
            $eventArgs.Handled = $true
            [System.Windows.Forms.Application]::OnThreadException($eventArgs.Exception)
        })
    }
    # The repair window then has its own place on the taskbar and is not one of PowerShell's. Windows looks for the
    # shortcut with this name.
    if ([IO.File]::Exists((Get-StudioDisplayShortcutPath))) { [void][StudioDisplayShellApi]::SetCurrentProcessExplicitAppUserModelID($studioDisplayAppId) }
    $scales
}

# --- the tray icon

# Returns how many pixels wide a tray icon is on the taskbar.
function Get-StudioDisplayTrayIconSize {
    Initialize-StudioDisplayShellApi
    [StudioDisplayShellApi]::GetTrayIconSize()
}

# Returns the rectangles of a tray icon in drawing order: colour, left, top, width and height. They are worked out anew for
# every size. An icon of 16 pixels that is enlarged to 24 would put its lines between the pixels.
function Get-StudioDisplayTrayIconShapes {
    param([Parameter(Mandatory = $true)][string]$Key, [Parameter(Mandatory = $true)][int]$Size, [int]$Percent = 0)

    $line = [Math]::Floor($Size / 8)
    $block = [Math]::Floor($Size * 3 / 8 + 0.5)
    if (($block - $line) % 2) { $block++ } # The line then meets the middle of the block.
    $edge = [Math]::Floor($Size / 16 + 0.5) # of a hollow block
    $space = [Math]::Floor($Size / 16)
    $x = $space + ($block - $line) / 2 # of the line that hangs down
    $right = $Size - $space - $block # the block at the end of the line
    $low = $Size - $block
    $turn = $low + ($block - $line) / 2 # where the line turns to the right
    $end = $turn + $line
    $length = $end - $space
    $gap = [Math]::Round(($space + $end - $block) / 2) # the block in the interrupted line
    $thin = [Math]::Max(1, [Math]::Floor($line / 2))

    $put = { param($color, $left, $top, $width, $height) , @($color, [int]$left, [int]$top, [int]$width, [int]$height) }
    $foot = { & $put ink $x $turn ($right - $x) $line; & $put ink $right $low $block $block }
    $hollow = {
        param($left, $top, $fill)
        & $put ink $left $top $block $block
        & $put $fill ($left + $edge) ($top + $edge) ($block - 2 * $edge) ($block - 2 * $edge)
    }
    $cut = {
        param($distance)
        & $put ink $x $space $line ($gap - $distance - $space)
        & $put ink $x ($gap + $block + $distance) $line ($end - $gap - $block - $distance)
    }
    switch ($Key) {
        "ok" { & $put ink $x $space $line $length; & $foot }
        "calm" { & $put ink $x $space $line $length; & $foot; & $hollow $right $low paper }
        "act" { & $cut $edge; & $foot; & $hollow $space $gap act }
        "fail" {
            $reach = [Math]::Min($edge, $space) # At 24, 28 and 40 pixels the edge is wider than the space, and the tips would be cut off.
            & $cut (2 * $edge)
            & $foot
            & $put cross ($space - $reach) ($gap - $reach) ($block + 2 * $reach) ($block + 2 * $reach)
        }
        "off" {
            & $put ink $x $space $line ($gap - $edge - $space)
            & $hollow $space $gap paper
            for ($dash = $x; $dash + $line -le $Size - $space; $dash += 2 * $line) { & $put ink $dash ($end - $thin) $line $thin }
        }
        "run" { # A thin line for the whole way, a thick one for what is done. It changes at 25, 50 and 75 %.
            $done = [Math]::Floor($Percent / 25)
            & $put ink $x $space $thin $length
            & $put ink $x ($end - $thin) ($Size - $space - $x) $thin
            & $put ink $x $space $line ([Math]::Round($length * [Math]::Min(1.0, ($done + 1) / 3)))
            if ($done -ge 3) { & $put ink $x $turn ([Math]::Round($Size * 7 / 16)) $line }
        }
    }
}

# The corners of the cross, left and top in turn, in a square of 8.
$studioDisplayIconCross = 0, 1.7, 1.7, 0, 4, 2.3, 6.3, 0, 8, 1.7, 5.7, 4, 8, 6.3, 6.3, 8, 4, 5.7, 1.7, 8, 0, 6.3, 2.3, 4

# Draws a tray icon. -Dark is for a dark taskbar. The caller disposes the icon, which also frees its handle.
function New-StudioDisplayTrayIcon {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("ok", "run", "act", "fail", "off", "calm")][string]$Key,
        [switch]$Dark,
        [int]$Size = (Get-StudioDisplayTrayIconSize),
        [int]$Percent = 0
    )

    Initialize-StudioDisplayShellApi
    $ink = if ($Dark) { "#F8F7F5" } else { "#001122" }
    $colors = @{ ink = $ink; act = "#F4A000"; cross = "#FF514D"; paper = "" } # An empty name is fully transparent.
    $bitmap = New-Object System.Drawing.Bitmap $Size, $Size
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CompositingMode = "SourceCopy" # Transparent paper then removes what lies under it.
        foreach ($shape in Get-StudioDisplayTrayIconShapes -Key $Key -Size $Size -Percent $Percent) {
            $color, $left, $top, $width, $height = $shape
            $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($colors[$color]))
            if ($color -eq "cross") {
                $corners = $studioDisplayIconCross
                $points = for ($i = 0; $i -lt $corners.Count; $i += 2) {
                    New-Object System.Drawing.PointF ($left + $corners[$i] * $width / 8), ($top + $corners[$i + 1] * $width / 8)
                }
                $graphics.SmoothingMode = "AntiAlias"
                $graphics.PixelOffsetMode = "Half" # The cross would lie half a pixel too far up and to the left.
                $graphics.FillPolygon($brush, [System.Drawing.PointF[]]$points)
            }
            else { $graphics.FillRectangle($brush, $left, $top, $width, $height) }
            $brush.Dispose()
        }
        $file = New-Object IO.MemoryStream (, [StudioDisplayShellApi]::GetIconFile($bitmap))
        New-Object System.Drawing.Icon $file
    }
    finally {
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}

# Returns the window and the number under which Windows knows a NotifyIcon. .NET keeps both to itself.
function Get-StudioDisplayTrayIconName {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon)

    $window, $id = foreach ($name in "window", "id") {
        [System.Windows.Forms.NotifyIcon].GetField($name, [Reflection.BindingFlags]"Instance, NonPublic").GetValue($NotifyIcon)
    }
    [pscustomobject]@{ Window = $window.Handle; Id = $id }
}

# Returns the place of the icon on the screen in pixels, or nothing if Windows does not tell.
function Get-StudioDisplayTrayIconRect {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon)

    Initialize-StudioDisplayShellApi
    $icon = Get-StudioDisplayTrayIconName -NotifyIcon $NotifyIcon
    $place = [StudioDisplayShellApi]::GetTrayIconRect($icon.Window, $icon.Id)
    if (-not $place.IsEmpty) { $place }
}

# Returns whether the icon stands on the taskbar, where the user has dragged it. Windows 11 puts every new one behind the ^, and
# then it gives the place of the ^ as that of the icon. It keeps this for each program and number; the program is PowerShell here.
function Test-StudioDisplayTrayIconOut {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon, [Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)

    $number = (Get-StudioDisplayTrayIconName -NotifyIcon $NotifyIcon).Id
    $all = $User.OpenSubKey("Control Panel\NotifyIconSettings")
    if (-not $all) { return $false }
    try {
        foreach ($name in $all.GetSubKeyNames()) {
            $one = $all.OpenSubKey($name)
            if (-not $one) { continue }
            try { if ("$($one.GetValue("ExecutablePath"))" -like "*\WindowsPowerShell\v1.0\powershell.exe" -and $one.GetValue("UID") -eq $number) { return $one.GetValue("IsPromoted") -eq 1 } }
            finally { $one.Dispose() }
        }
    }
    finally { $all.Dispose() }
    $false
}

# Puts the keyboard focus back on the icon after its panel or menu was closed, and returns whether that worked.
function Set-StudioDisplayTrayIconFocus {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon)

    Initialize-StudioDisplayShellApi
    $icon = Get-StudioDisplayTrayIconName -NotifyIcon $NotifyIcon
    [StudioDisplayShellApi]::FocusTrayIcon($icon.Window, $icon.Id)
}

# --- what Windows says

# Returns the names of Windows' languages, the preferred one first. Get-UICulture gives the language of the console, which
# can be English on a Chinese Windows.
function Get-StudioDisplayWindowsLanguage {
    Initialize-StudioDisplayShellApi
    $names = [StudioDisplayShellApi]::GetLanguages()
    if ($names) { $names } else { [Globalization.CultureInfo]::InstalledUICulture.Name }
}

function Get-StudioDisplayPersonalization {
    param([Parameter(Mandatory = $true)][string]$Name)

    [Microsoft.Win32.Registry]::GetValue("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", $Name, 1)
}

function Test-StudioDisplayHighContrast {
    Initialize-StudioDisplayShellApi
    [System.Windows.Forms.SystemInformation]::HighContrast
}

# The taskbar has a colour setting of its own. A contrast theme has its own colours and does not look at that setting.
function Test-StudioDisplayDarkTaskbar {
    if (Test-StudioDisplayHighContrast) { return [System.Drawing.SystemColors]::Window.GetBrightness() -lt 0.5 }
    0 -eq (Get-StudioDisplayPersonalization -Name "SystemUsesLightTheme")
}

function Test-StudioDisplayDarkApps {
    0 -eq (Get-StudioDisplayPersonalization -Name "AppsUseLightTheme")
}

# Returns whether the user has switched the animations of Windows off.
function Test-StudioDisplayReducedMotion {
    Initialize-StudioDisplayShellApi
    -not [StudioDisplayShellApi]::IsMotionWanted()
}

# Returns whether this PC has a lid. A desktop PC must not be told to open one.
function Test-StudioDisplayLidPresent {
    Initialize-StudioDisplayShellApi
    [StudioDisplayShellApi]::HasLid()
}

# Throws away what nobody needs any more and gives Windows the memory back. It waits for nothing, because the tray's own
# thread calls it.
function Clear-StudioDisplayMemory {
    Initialize-StudioDisplayShellApi
    [GC]::Collect()
    [void][StudioDisplayShellApi]::GiveMemoryBack()
}

# --- a tray that is stuck

# From now on the tray is started again when it does not answer for so many seconds. Path is its script. Times: how often in a
# row that has happened already.
function Start-StudioDisplayWatch {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [int]$Times,
        [int]$Seconds = 45
    )

    Initialize-StudioDisplayShellApi
    $arguments = "-Sta -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Path`""
    [StudioDisplayWatch]::Begin((Resolve-StudioDisplayPowerShellExe), $arguments, (Split-Path -Parent $Path), $LogPath, $Seconds, $Times)
}

# The tray has its icon and its windows. From now on it is also watched whether these are drawn and the taskbar knows that one.
function Set-StudioDisplayWatchIcon {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon)

    $icon = Get-StudioDisplayTrayIconName -NotifyIcon $NotifyIcon
    [StudioDisplayWatch]::Go($icon.Window, $icon.Id)
}

# The tray says that it is there, and what it does next. ShowWindow: whether the next tray has to open the repair window.
function Step-StudioDisplayWatch {
    param([string]$Doing, [bool]$ShowWindow)
    [StudioDisplayWatch]::Beat($Doing, $ShowWindow)
}

# Returns for how many seconds the tray was stuck since the last question, from five seconds on. The PC has not slept then.
function Receive-StudioDisplayStuckTime { [StudioDisplayWatch]::TakeStuck() }

# Shows the icon again if the taskbar has lost it, and returns whether that was so.
function Restore-StudioDisplayTrayIcon {
    param([Parameter(Mandatory = $true)][System.Windows.Forms.NotifyIcon]$NotifyIcon)

    if (-not [StudioDisplayWatch]::TakeLost() -or -not $NotifyIcon.Visible) { return $false }
    $NotifyIcon.Visible = $false
    $NotifyIcon.Visible = $true
    $true
}

# The tray leaves, and from now on it is only looked after that it really ends. With -Now not even that, for a message that
# waits for the user.
function Stop-StudioDisplayWatch {
    param([switch]$Now)
    if (-not ("StudioDisplayWatch" -as [type])) { return }
    if ($Now) { [StudioDisplayWatch]::End() } else { [StudioDisplayWatch]::Leave() }
}

# Returns the error that has ended the drawing of all windows, or nothing. They stay as they are until this process ends.
function Get-StudioDisplayDrawingError { [StudioDisplayWatch]::Broken }

# Starts the next tray and ends this one, because its windows are no longer drawn. Returns if it is too early for that, or
# if Windows does not do it.
function Restart-StudioDisplayTray {
    param([Parameter(Mandatory = $true)][string]$Reason)
    if ([StudioDisplayWatch]::Ready) { [StudioDisplayWatch]::Again("drawing", $Reason) }
}

# Restarts Windows and returns the process that asks for it. Its exit code is 0 once Windows has agreed. A program with
# unsaved work can still hold the restart up, because it is not forced.
function Restart-StudioDisplayWindows {
    Start-Process -FilePath (Join-Path $env:SystemRoot "System32\shutdown.exe") -ArgumentList "/r", "/t", "0" -WindowStyle Hidden -PassThru
}

# --- messages from the brightness keys and from Windows

# Creates the invisible window that hears of every step the brightness keys make on the XDR. $Arrived gets the new level
# in percent, or -1 if the step failed, and the control: 1 is the SDR content brightness, 2 the backlight. $Changed runs
# after Windows has changed colours, contrast, motion, scaling or displays. Both run on the thread that calls this. The
# caller disposes the window.
function New-StudioDisplayKeyWindow {
    param([Parameter(Mandatory = $true)][scriptblock]$Arrived, [scriptblock]$Changed)

    Initialize-StudioDisplayShellApi
    $window = New-Object StudioDisplayKeyWindow "StudioDisplayKeyNotice"
    $window.add_Arrived($Arrived)
    if ($Changed) { $window.add_Changed($Changed) }
    $window
}

# --- notices

$script:studioDisplayToast = $null # The notice that is shown now. Windows calls nobody back once these objects are gone.

function New-StudioDisplayToastNotifier {
    # Their full names load these types from the Windows Runtime. After that PowerShell knows the short ones.
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($studioDisplayAppId)
}

# Shows a notice and returns whether it can be clicked. A click calls $Invoke with "note:open" and $Key; when the notice
# goes away by itself or the user closes it, that is "note:close". Windows knows this program only by the shortcut in the
# Start menu. Until that is there, the tray icon says $PlainText in a balloon, which cannot be clicked. If the user has
# switched the notices of this program off, nothing appears.
function Show-StudioDisplayToast {
    param(
        [Parameter(Mandatory = $true)][object]$NotifyIcon,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$PlainText = $Text,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][scriptblock]$Invoke
    )

    Hide-StudioDisplayToast
    try {
        Initialize-StudioDisplayShellApi
        $notifier = New-StudioDisplayToastNotifier
        $setting = [string]$notifier.Setting # empty if Windows does not know the name
        if ($setting -and $setting -ne "Enabled") { return $false }
        if ($setting) {
            $lines = foreach ($line in $Title, $Text) { "<text>$([Security.SecurityElement]::Escape($line))</text>" }
            $content = New-Object Windows.Data.Xml.Dom.XmlDocument
            $content.LoadXml("<toast><visual><binding template=`"ToastGeneric`">$(-join $lines)</binding></visual></toast>")
            $toast = New-Object Windows.UI.Notifications.ToastNotification $content
            $toast.Tag = $toast.Group = "StudioDisplay" # by which Hide-StudioDisplayToast finds it in the notification center
            $toast.ExpiresOnReboot = $true

            # Register-ObjectEvent cannot subscribe to an event of the Windows Runtime.
            $listener = New-Object StudioDisplayToastListener $Invoke, $Key
            foreach ($name in "Activated", "Dismissed") {
                $signal = [Windows.UI.Notifications.ToastNotification].GetEvent($name)
                $handler = [Delegate]::CreateDelegate($signal.EventHandlerType, $listener, [StudioDisplayToastListener].GetMethod($name))
                [void]$signal.GetAddMethod().Invoke($toast, @($handler))
            }
            $notifier.Show($toast)
            $script:studioDisplayToast = @{ Notifier = $notifier; Toast = $toast; Listener = $listener }
            return $true
        }
    }
    catch { Write-Verbose "Windows did not take the notice: $($_.Exception.Message)" }
    $NotifyIcon.ShowBalloonTip(5000, $Title, $PlainText, [System.Windows.Forms.ToolTipIcon]::None)
    $false
}

# Takes the last notice away, also from the notification center: the panel shows the same now, or it is no longer true.
function Hide-StudioDisplayToast {
    $last = $script:studioDisplayToast
    if (-not $last) { return }

    $script:studioDisplayToast = $null
    $last.Listener.Quiet = $true
    try { $last.Notifier.Hide($last.Toast) }
    catch { Write-Verbose "The notice was not on the screen any more: $($_.Exception.Message)" }
    try { Remove-StudioDisplayToastHistory -Toast $last.Toast }
    catch { Write-Verbose "The notice was not in the notification center any more: $($_.Exception.Message)" }
}

function Remove-StudioDisplayToastHistory {
    param([Parameter(Mandatory = $true)][object]$Toast)

    [Windows.UI.Notifications.ToastNotificationManager]::History.Remove($Toast.Tag, $Toast.Group, $studioDisplayAppId)
}

# --- the Start menu

function Get-StudioDisplayShortcutPath {
    Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Studio Display.lnk"
}

# Puts "Studio Display" into the Start menu. It starts the tray if necessary and opens the panel. WScript.Shell could
# write everything but the name for Windows.
function Set-StudioDisplayStartMenuShortcut {
    param([Parameter(Mandatory = $true)][string]$Root)

    if (-not ("StudioDisplayShortcut" -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class StudioDisplayShortcut {
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")]
    class ShellLink { }

    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellLink { // The order matters. What is not used here has no parameters.
        void GetPath(); void GetIDList(); void SetIDList(); void GetDescription(); void SetDescription(); void GetWorkingDirectory();
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string folder);
        void GetArguments();
        void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string arguments);
        void GetHotkey(); void SetHotkey(); void GetShowCmd();
        void SetShowCmd(int command);
        void GetIconLocation();
        void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string file, int index);
        void SetRelativePath(); void Resolve();
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string file);
    }

    [StructLayout(LayoutKind.Sequential)]
    struct PropertyKey { public Guid Format; public int Id; }

    [StructLayout(LayoutKind.Sequential)]
    struct PropertyValue { public short Type, Unused1, Unused2, Unused3; public IntPtr Text, Unused4; }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore { void GetCount(); void GetAt(); void GetValue(); void SetValue(ref PropertyKey key, ref PropertyValue value); void Commit(); }

    public static void Write(string path, string program, string arguments, string folder, string icon, string id) {
        object link = new ShellLink();
        IShellLink shortcut = (IShellLink)link;
        shortcut.SetPath(program);
        shortcut.SetArguments(arguments);
        shortcut.SetWorkingDirectory(folder);
        shortcut.SetIconLocation(icon, 0);
        shortcut.SetShowCmd(7); // Minimized, so that no black window flashes up before PowerShell hides it.

        PropertyKey key = new PropertyKey();
        key.Format = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); key.Id = 5; // System.AppUserModel.ID
        PropertyValue value = new PropertyValue();
        value.Type = 31; value.Text = Marshal.StringToCoTaskMemUni(id); // VT_LPWSTR
        try {
            ((IPropertyStore)link).SetValue(ref key, ref value);
            ((IPropertyStore)link).Commit();
            ((IPersistFile)link).Save(path, true);
        }
        finally { Marshal.FreeCoTaskMem(value.Text); Marshal.FinalReleaseComObject(link); }
    }
}
"@
    }
    $path = Get-StudioDisplayShortcutPath
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    $arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $Root 'Start-StudioDisplayManager.ps1')`" -OpenPanel"
    [StudioDisplayShortcut]::Write($path, (Resolve-StudioDisplayPowerShellExe), $arguments, $Root, (Join-Path $Root "StudioDisplay.ico"), $studioDisplayAppId)
}

function Remove-StudioDisplayStartMenuShortcut {
    [IO.File]::Delete((Get-StudioDisplayShortcutPath))
}

# --- the menu of the desktop

# Puts "Studio Display" into the menu that a right click on the desktop opens. It does what the entry in the Start menu does,
# and it starts that one, because a command of its own would show the window of a console for a moment. Windows 11 shows it
# after "Show more options", or at once with Shift: the first page is only open to programs that come as a package.
$studioDisplayDesktopKey = "Software\Classes\DesktopBackground\Shell\StudioDisplay"
function Set-StudioDisplayDesktopEntry {
    param([Parameter(Mandatory = $true)][string]$Root, [Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)

    $entry = $User.CreateSubKey($studioDisplayDesktopKey)
    try {
        $entry.SetValue("MUIVerb", "Studio Display")
        $entry.SetValue("Icon", (Join-Path $Root "StudioDisplay.ico"))
        $entry.SetValue("Position", "Bottom") # beside "Display settings"
        $command = $entry.CreateSubKey("command")
        try { $command.SetValue("", "`"$(Join-Path $env:SystemRoot 'explorer.exe')`" `"$(Get-StudioDisplayShortcutPath)`"") }
        finally { $command.Dispose() }
    }
    finally { $entry.Dispose() }
}

function Remove-StudioDisplayDesktopEntry {
    param([Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)
    $User.DeleteSubKeyTree($studioDisplayDesktopKey, $false)
}

# --- the list of installed programs

$studioDisplayUninstallKey = "Software\Microsoft\Windows\CurrentVersion\Uninstall\StudioDisplayXdrWinController"

# Puts the program into "Installed apps" of Windows, with the way to remove it.
function Set-StudioDisplayUninstallEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Version,
        [Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser
    )

    $size = (Get-ChildItem -LiteralPath $Root -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -notlike "*\reports*" } | Measure-Object -Property Length -Sum).Sum
    $program = Join-Path $Root "Uninstall.exe"
    $entry = $User.CreateSubKey($studioDisplayUninstallKey)
    try {
        $entry.SetValue("DisplayName", $Name)
        $entry.SetValue("DisplayVersion", $Version)
        $entry.SetValue("Publisher", "RedHong01")
        $entry.SetValue("DisplayIcon", (Join-Path $Root "StudioDisplay.ico"))
        $entry.SetValue("InstallLocation", $Root)
        $entry.SetValue("URLInfoAbout", "https://github.com/RedHong01/StudioDisplayXdrWinController")
        $entry.SetValue("UninstallString", "`"$program`"")
        $entry.SetValue("EstimatedSize", [int]($size / 1KB), "DWord")
        $entry.SetValue("NoModify", 1, "DWord")
        $entry.SetValue("NoRepair", 1, "DWord")
    }
    finally { $entry.Dispose() }
}


function Remove-StudioDisplayUninstallEntry {
    param([Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)
    $User.DeleteSubKeyTree($studioDisplayUninstallKey, $false)
}

# --- the request to open the panel

# Lets another process bring its window to the front. Windows allows that only to the program that the user has just
# started, and it may pass it on. -1 is any process.
function Grant-StudioDisplayForeground {
    param([Parameter(Mandatory = $true)][int]$ProcessId)

    if (-not ("StudioDisplay.Foreground" -as [type])) { Add-Type -Namespace StudioDisplay -Name Foreground -MemberDefinition '[DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int process);' }
    [void][StudioDisplay.Foreground]::AllowSetForegroundWindow($ProcessId)
}

# Asks the running tray for its panel, or for the guide that shows where its icon is; it looks for this file once a second. It is
# a file and not an event, because a program with normal rights cannot set an event of a tray with administrator rights.
# Beside is a window that the guide must not cover: its left, top, right and lower edge in pixels.
function Write-StudioDisplayPanelRequest {
    param([Parameter(Mandatory = $true)][string]$Root, [ValidateSet("panel", "guide")][string]$Show = "panel", [int[]]$Beside)

    # This comes before the file. The panel would open without the keyboard focus otherwise, and a click beside it would not
    # close it. A tray that has just started may not have written its pid file yet.
    if ($Show -eq "panel") {
        $tray = Get-StudioDisplayPidFileProcess -Path (Join-Path $Root "StudioDisplayManager.pid")
        Grant-StudioDisplayForeground -ProcessId $(if ($tray) { $tray.Id } else { -1 })
    }
    Write-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayPanelRequest.json") -State ([ordered]@{
        Version = 1; UpdatedAt = (Get-Date).ToString("o"); Show = $Show; Beside = @($Beside)
    })
}

# Returns whether the tray has not taken the last request yet. It takes none before its windows are built, some seconds after its
# start, so a request that is gone also says that the tray is ready.
function Test-StudioDisplayPanelRequest {
    param([Parameter(Mandatory = $true)][string]$Root)

    [IO.File]::Exists((Join-Path $Root "StudioDisplayPanelRequest.json"))
}

# Returns once for every request what it asks for: panel, or guide and after it left, top, right and lower edge of the window beside it.
# After 30 seconds nobody waits for the panel any more. The guide is still welcome after two minutes, which a tray can need for its
# first start on a slow PC.
function Read-StudioDisplayPanelRequest {
    param([Parameter(Mandatory = $true)][string]$Root)

    if (-not (Test-StudioDisplayPanelRequest -Root $Root)) { return "" }
    $path = Join-Path $Root "StudioDisplayPanelRequest.json"
    $request = Read-StudioDisplayStateFile -Path $path
    $time = Get-StudioDisplayStateTime -State $request
    try { [IO.File]::Delete($path) }
    catch { return "" } # Another program holds it for a moment. It counts when it can be deleted, so that it counts once.
    $show = if ($request.Show -eq "guide") { "guide" } else { "panel" }
    if ([Math]::Abs(((Get-Date) - $time).TotalSeconds) -gt $(if ($show -eq "guide") { 120 } else { 30 })) { return "" } # The clock can have been set back.
    if ($show -eq "guide" -and @($request.Beside).Count -eq 4) { "guide $($request.Beside)" } else { $show }
}

# Returns whether the window of the setup program is there.
function Test-StudioDisplaySetupOpen {
    param([string]$Name = "StudioDisplaySetupWindow")

    $mutex = $null
    if (-not [Threading.Mutex]::TryOpenExisting($Name, [ref]$mutex)) { return $false }
    $mutex.Dispose()
    $true
}
