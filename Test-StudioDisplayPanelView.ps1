[CmdletBinding()]
param([string]$SourceRoot, [ValidateSet("", "PanelDrawn", "PanelUsed", "PanelSpoken", "WindowDrawn", "WindowUsed", "WindowSpoken")][string]$Part = "", [string]$Languages, [string]$Report)

# Checks the panel, the menu, the brightness hint and the repair window as they are on the screen: that nothing is cut
# off in any situation, in every language and at every scale, that every button reports what the model says, and that
# the keyboard, the mouse and screen readers find what they need. The windows open on desktops of their own that nobody
# sees, and get their keys the way Windows sends them. The parts run at the same time, each in a process of its own: two
# that look at Chinese and English (Drawn), two for the keyboard, the mouse and all the rest (Used), and two for every
# three other languages that there are words for (Spoken).

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

# --- the parts are started, each on its own invisible desktop

if (-not $Part) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class HiddenDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup { public int Size; public string A, Desktop, Title; public int X, Y, W, H, CX, CY, Fill, Flags; public short Show, B; public IntPtr C, In, Out, Err; }
    [StructLayout(LayoutKind.Sequential)] struct Started { public IntPtr Process, Thread; public int ProcessId, ThreadId; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktop(string name, IntPtr a, IntPtr b, int flags, uint access, IntPtr c);
    [DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcess(string program, StringBuilder command, IntPtr a, IntPtr b, bool inherit, int flags, IntPtr environment, string folder, ref Startup startup, out Started started);
    [DllImport("kernel32.dll")] static extern int WaitForSingleObject(IntPtr handle, int milliseconds);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process, int code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    public static IntPtr Create(string name) { return CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero); }
    public static IntPtr Start(string desktop, string command) {
        Startup startup = new Startup(); startup.Size = Marshal.SizeOf(startup); startup.Desktop = "winsta0\\" + desktop; Started started;
        if (!CreateProcess(null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, null, ref startup, out started)) return IntPtr.Zero;
        CloseHandle(started.Thread); return started.Process;
    }
    public static int Finish(IntPtr process, int milliseconds) { bool ended = WaitForSingleObject(process, milliseconds) == 0; if (!ended) TerminateProcess(process, 1); CloseHandle(process); return ended ? 1 : 0; }
}
'@
    $folder = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayViewTest-" + [Guid]::NewGuid().ToString("N"))
    [void][IO.Directory]::CreateDirectory($folder)
    $powershellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $results = @()
    try {
        $parts = @("PanelDrawn", "PanelUsed", "WindowDrawn", "WindowUsed" | ForEach-Object { , @($_, "") })
        $tags = @(Get-ChildItem -LiteralPath $SourceRoot -Filter "StudioDisplayPanel.strings.*.json" -File | ForEach-Object { $_.Name.Split(".")[2] })
        for ($at = 0; $at -lt $tags.Count; $at += 3) { foreach ($name in "PanelSpoken", "WindowSpoken") { $parts += , @($name, (@($tags | Select-Object -Skip $at -First 3) -join ",")) } }
        $runs = foreach ($each in $parts) {
            $name = "$($each[0]) $($each[1])".Trim()
            $desktopName = "StudioDisplayViewTest$($each[0])$($each[1] -replace '\W')$PID"
            $desktop = [HiddenDesktop]::Create($desktopName)
            if ($desktop -eq [IntPtr]::Zero) { throw "There is no invisible desktop." }
            $file = "$folder\$desktopName.json"
            $process = [HiddenDesktop]::Start($desktopName, "`"$powershellExe`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`" -SourceRoot `"$SourceRoot`" -Part $($each[0]) -Languages `"$($each[1])`" -Report `"$file`"")
            @{ Name = $name; Desktop = $desktop; Process = $process; File = $file }
        }
        foreach ($run in $runs) {
            $left = [int][Math]::Max(1000, 100000 - $watch.ElapsedMilliseconds)
            $ended = $false
            if ($run.Process -ne [IntPtr]::Zero) { $ended = [HiddenDesktop]::Finish($run.Process, $left) -eq 1 }
            [void][HiddenDesktop]::CloseDesktop($run.Desktop)
            $file = $run.File
            if ([IO.File]::Exists($file)) { $results += @(([IO.File]::ReadAllText($file) | ConvertFrom-Json).Results) }
            if (-not $ended -or -not [IO.File]::Exists($file)) { $results += [pscustomobject]@{ Name = "The part $($run.Name) comes to its end"; Ok = $false; Detail = "$([int]($watch.ElapsedMilliseconds / 1000)) seconds" } }
        }
    }
    finally { foreach ($try in 1..20) { try { [IO.Directory]::Delete($folder, $true); break } catch { [Threading.Thread]::Sleep(250) } } } # A virus scanner, or a program that has just ended, can hold a file for a moment.

    $results | Format-Table -Property Name, Ok, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Output
    $failed = @($results | Where-Object { -not $_.Ok }).Count
    "$($results.Count - $failed) of $($results.Count) checks passed."
    if ($failed) { exit 1 }
    return
}

# --- one part, on its desktop

$clock = [Diagnostics.Stopwatch]::StartNew()
$results = New-Object Collections.Generic.List[object]
function Assert-That {
    param([string]$Name, [bool]$Ok, [string]$Detail)
    $results.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
}
function Assert-Same {
    param([string]$Name, $Expected, $Actual)
    $ok = [string]::Equals("$Actual", "$Expected") # -ceq does not see the characters without a width
    Assert-That $Name $ok $(if ($ok) { "" } else { "'$Actual', expected '$Expected'" })
}
# What depends on a pause is tried up to three times, because on a busy computer a pause can be longer than it should be.
function Assert-Timed {
    param([string]$Name, [string]$Wanted, [scriptblock]$Try)

    foreach ($attempt in 1..3) {
        $is = "$(& $Try)"
        if ($is -ceq $Wanted) { break }
    }
    Assert-Same $Name $Wanted $is
}
# Counts what goes wrong in many situations and names the first ones.
function Assert-None {
    param([string]$Name, [int]$Of, $Wrong)
    $wrong = @($Wrong | Where-Object { $_ })
    Assert-That $Name (-not $wrong) $(if ($wrong) { "$($wrong.Count): $(($wrong | Select-Object -First 4) -join ' / ')" } else { "$Of" })
}

# The program starts like this (Initialize-StudioDisplayShell).
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class TestWindows {
    [StructLayout(LayoutKind.Sequential)] public struct Edges { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, int message, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr window, int message, IntPtr w, ref Edges l);
    [DllImport("user32.dll", EntryPoint = "SendMessageW")] static extern IntPtr Ask(IntPtr window, int message, IntPtr w, IntPtr l);
    public static int Clicked(IntPtr window) { return Ask(window, 0x21, window, new IntPtr((0x201 << 16) | 1)).ToInt32(); } // what Windows asks before a click brings a window to the front
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Edges edges);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetLong(IntPtr window, int index);
    public static void Key(IntPtr window, int key, bool down, bool again) { PostMessage(window, down ? 0x100 : 0x101, new IntPtr(key), new IntPtr(down ? (again ? 0x40000001 : 1) : unchecked((int)0xC0000001))); }
    public static void Screens(IntPtr window) { PostMessage(window, 0x7E, new IntPtr(32), IntPtr.Zero); } // Windows tells that they have changed
    public static void Minimise(IntPtr window) { PostMessage(window, 0x112, new IntPtr(0xF020), IntPtr.Zero); } // as the taskbar and the keyboard do
    [DllImport("user32.dll")] static extern bool SetKeyboardState(byte[] keys);
    // Only for the thread of this test. It begins with the keys that somebody holds on the real keyboard at that moment.
    public static void Shift(bool down) { byte[] keys = new byte[256]; keys[0x10] = keys[0xA0] = (byte)(down ? 0x80 : 0); SetKeyboardState(keys); }
    public static void Scale(IntPtr window, int dpi, int width, int height) {
        Edges edges; GetWindowRect(window, out edges); edges.Right = edges.Left + width; edges.Bottom = edges.Top + height;
        SendMessage(window, 0x2E0, new IntPtr((dpi << 16) | dpi), ref edges);
    }
}
'@
foreach ($version in "", ".2", ".3", ".4", ".5") { [AppContext]::SetSwitch("Switch.UseLegacyAccessibilityFeatures$version", $false) }
[AppContext]::SetSwitch("Switch.System.Windows.DoNotScaleForDpiChanges", $false)
[void][TestWindows]::SetProcessDpiAwarenessContext([IntPtr]-4)
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase, WindowsFormsIntegration, UIAutomationProvider, UIAutomationTypes
[Windows.Media.RenderOptions]::ProcessRenderMode = "SoftwareOnly"

Add-Type -ReferencedAssemblies PresentationCore, PresentationFramework, WindowsBase, System.Xaml -TypeDefinition @'
using System; using System.Collections.Generic; using System.Windows; using System.Windows.Automation; using System.Windows.Controls; using System.Windows.Controls.Primitives; using System.Windows.Documents; using System.Windows.Media; using System.Windows.Media.Imaging;
public static class TestLook {
    static void Walk(DependencyObject at, List<TextBlock> list) {
        for (int i = 0, n = VisualTreeHelper.GetChildrenCount(at); i < n; i++) {
            UIElement child = VisualTreeHelper.GetChild(at, i) as UIElement; if (child == null || !child.IsVisible || child.Opacity == 0) continue;
            TextBlock text = child as TextBlock; if (text != null) { if (text.ActualWidth > 0) list.Add(text); if (VisualTreeHelper.GetChildrenCount(text) == 0) continue; }
            Walk(child, list);
        }
    }
    static string Words(TextBlock t) { string s = new TextRange(t.ContentStart, t.ContentEnd).Text; return s.Length > 24 ? s.Substring(0, 24) + "..." : s; }
    static bool Marked(string s) { return s.IndexOf('\u2060') >= 0 || s.IndexOf('\u200B') >= 0; }
    const string Closing = "\u3002\uFF0C\u3001\uFF1B\uFF1A\uFF1F\uFF01\u201D\uFF09\u300D\uFF63";
    static bool Hangul(char c) { return c >= '\uAC00' && c <= '\uD7A3'; }
    // The character on one side of a place, over the ends of the parts of a text; seen: the next one that can be seen
    static char Beside(ref TextPointer at, LogicalDirection way, bool seen) {
        bool ahead = way == LogicalDirection.Forward;
        for (; at != null; at = at.GetNextContextPosition(way)) {
            string run = at.GetTextInRun(way);
            for (int i = 0; i < run.Length; i++) {
                char c = run[ahead ? i : run.Length - 1 - i]; if (seen && (c == '\u2060' || c == '\u200B' || char.IsWhiteSpace(c))) continue;
                at = at.GetPositionAtOffset(ahead ? i : -i); return c;
            }
        }
        return '\0';
    }
    // What is wrong where a line ends. WPF lets a full stop hang over the end, where nobody sees it, or puts it at the
    // beginning of the next line, and it ends a line in the middle of a Korean word.
    static string Broken(TextBlock text) {
        for (TextPointer line = text.ContentStart, next; line != null; line = next) {
            int moved; next = line.GetLineStartPosition(1, out moved); if (moved == 0) next = null;
            TextPointer end = next ?? text.ContentEnd; char last = Beside(ref end, LogicalDirection.Backward, true);
            if (Closing.IndexOf(last) >= 0) {
                double left = end.GetPositionAtOffset(-1).GetCharacterRect(LogicalDirection.Forward).Left, right = end.GetCharacterRect(LogicalDirection.Backward).Right;
                if (right > text.ActualWidth + 1.01 || right - left < .5) return "no place for " + (int)last;
            }
            if (next == null) break;
            TextPointer one = next, two = next; char before = Beside(ref one, LogicalDirection.Backward, false), first = Beside(ref two, LogicalDirection.Forward, true);
            if (Closing.IndexOf(first) >= 0) return "a line begins with " + (int)first;
            if (!char.IsWhiteSpace(before) && (Hangul(before) || Hangul(first))) return "a word is torn apart at " + before + "|" + first;
        }
        return null;
    }
    static bool Inside(Rect outer, Rect inner) { return inner.Left >= outer.Left - 1.01 && inner.Top >= outer.Top - 1.01 && inner.Right <= outer.Right + 1.01 && inner.Bottom <= outer.Bottom + 1.01; }
    // Texts that are not all there or that lie on each other
    public static List<string> Cut(FrameworkElement sheet) {
        List<TextBlock> texts = new List<TextBlock>(); Walk(sheet, texts); List<string> wrong = new List<string>(); List<Rect> places = new List<Rect>(); Rect all = new Rect(sheet.RenderSize);
        foreach (TextBlock text in texts) {
            Rect place = text.TransformToAncestor(sheet).TransformBounds(new Rect(text.RenderSize)); places.Add(place);
            if (!Inside(all, place)) wrong.Add("beyond the sheet: " + Words(text));
            string broken = text.TextWrapping == TextWrapping.NoWrap ? null : Broken(text); if (broken != null) wrong.Add(broken + ": " + Words(text));
            if (Marked(text.Text) && (Marked(AutomationProperties.GetName(text)) || AutomationProperties.GetName(text) == "")) wrong.Add("the marks for the lines are read out: " + Words(text));
            for (DependencyObject up = text; up != null && up != sheet; up = VisualTreeHelper.GetParent(up)) {
                // What layout cuts off, because there was less space than needed, or because the element cuts at its edges
                FrameworkElement box = up as FrameworkElement; Geometry clip = box == null ? null : LayoutInformation.GetLayoutClip(box); if (clip == null) continue;
                if (!Inside(clip.Bounds, box == text ? new Rect(text.RenderSize) : text.TransformToAncestor(box).TransformBounds(new Rect(text.RenderSize)))) { wrong.Add("cut by " + (box == text ? "its place" : box.Name) + ": " + Words(text)); break; }
            }
        }
        for (int i = 0; i < places.Count; i++) for (int j = i + 1; j < places.Count; j++) {
            if (texts[i].IsAncestorOf(texts[j])) continue;
            Rect both = Rect.Intersect(places[i], places[j]); if (!both.IsEmpty && both.Width > 2 && both.Height > 2) wrong.Add("on each other: " + Words(texts[i]) + " + " + Words(texts[j]));
        }
        return wrong;
    }
    // Two things to click beside each other that are so close that they look like one
    public static List<string> Close(FrameworkElement sheet, List<FrameworkElement> stops, double least) {
        List<string> wrong = new List<string>(); List<Rect> places = new List<Rect>(); foreach (FrameworkElement stop in stops) places.Add(stop.TransformToAncestor(sheet).TransformBounds(new Rect(stop.RenderSize)));
        for (int i = 0; i < places.Count; i++) for (int j = i + 1; j < places.Count; j++) {
            double both = Math.Min(places[i].Bottom, places[j].Bottom) - Math.Max(places[i].Top, places[j].Top), gap = Math.Max(places[i].Left, places[j].Left) - Math.Min(places[i].Right, places[j].Right);
            if (both > 10 && gap < least) wrong.Add(string.Format("{0} and {1} are {2:0.#} apart", stops[i].Uid, stops[j].Uid, gap));
        }
        return wrong;
    }
    // Whether the mouse finds an element everywhere on it, or what is in its way
    public static string Covered(Window window, FrameworkElement element) {
        foreach (double x in new double[] { 1, element.ActualWidth / 2, element.ActualWidth - 1 }) foreach (double y in new double[] { 1, element.ActualHeight / 2, element.ActualHeight - 1 }) {
            DependencyObject hit = window.InputHitTest(element.TranslatePoint(new Point(x, y), window)) as DependencyObject, up = hit;
            while (up != null && up != element) up = up is Visual ? VisualTreeHelper.GetParent(up) : LogicalTreeHelper.GetParent(up);
            if (up == null) return string.Format("{0:0},{1:0} is {2} {3}", x, y, hit == null ? "nothing" : hit.GetType().Name, hit is FrameworkElement ? ((FrameworkElement)hit).Name : "");
        }
        return null;
    }
    // The font files that draw the Korean letters
    public static SortedSet<string> Korean(Visual at, SortedSet<string> files) {
        UIElement element = at as UIElement; if (element != null && (!element.IsVisible || element.Opacity == 0)) return files;
        Runs(VisualTreeHelper.GetDrawing(at), files);
        for (int i = 0, n = VisualTreeHelper.GetChildrenCount(at); i < n; i++) { Visual child = VisualTreeHelper.GetChild(at, i) as Visual; if (child != null) Korean(child, files); }
        return files;
    }
    static void Runs(DrawingGroup group, SortedSet<string> files) {
        if (group == null) return;
        foreach (Drawing part in group.Children) {
            Runs(part as DrawingGroup, files); GlyphRunDrawing run = part as GlyphRunDrawing; if (run == null || run.GlyphRun.Characters == null) continue;
            foreach (char c in run.GlyphRun.Characters) if (Hangul(c)) { files.Add(System.IO.Path.GetFileName(run.GlyphRun.GlyphTypeface.FontUri.LocalPath).ToLowerInvariant()); break; }
        }
    }
    public static byte[] Picture(FrameworkElement element) {
        RenderTargetBitmap map = new RenderTargetBitmap((int)Math.Ceiling(element.ActualWidth), (int)Math.Ceiling(element.ActualHeight), 96, 96, PixelFormats.Pbgra32); map.Render(element);
        byte[] bytes = new byte[map.PixelWidth * map.PixelHeight * 4]; map.CopyPixels(bytes, map.PixelWidth * 4, 0); return bytes;
    }
    public static int Differ(byte[] a, byte[] b) { if (a.Length != b.Length) return int.MaxValue; int n = 0; for (int i = 0; i < a.Length; i++) if (Math.Abs(a[i] - b[i]) > 8) n++; return n; }
}
'@

foreach ($file in "StudioDisplayPanelState.ps1", "StudioDisplayTheme.ps1", "StudioDisplayPanel.ps1", "StudioDisplayRepairWindow.ps1") { . (Join-Path $SourceRoot $file) }

# --- what is drawn

# A situation is written as its differences from the usual one.
function New-State {
    param([string]$Changes, [string]$Language = "zh-CN")

    $state = @{
        app = "on"; cable = "in"; gone = $false; fresh = $false; both = $false; pair = $false; only = ""; pic = "ok"; hdr = "on"
        noHdr = $false; keys = "on"; lum = $true; guard = $true; auto = $true; perm = $true; blind = $false; run = ""; other = $false
        stuck = $false; step = 1; was = "lost"; ending = ""; res = ""; last = ""; tried = @(); calm = $false; busy = ""; miss = ""
        leave = $false; panel = $true; row = ""; ask = ""; at = "panel"; why = $false; menu = 0; win = $false; uac = ""; note = ""
        ext = ""; start = $false; unlisted = $false; lid = $false; keyStep = 5; lang = $Language
    }
    foreach ($change in $Changes.Split([char[]]" ", [StringSplitOptions]::RemoveEmptyEntries)) {
        $key, $value = $change.Split([char[]]"=", 2)
        if (-not $state.ContainsKey($key)) { throw "There is no $key in a state." }
        $state[$key] = if ($key -eq "tried") { @($value.Split(",")) } elseif ($state[$key] -is [bool]) { $value -eq "yes" } elseif ($state[$key] -is [int]) { [int]$value } else { $value }
    }
    $state
}

$situations = @(@"

row=pc
row=cable
row=pic
row=hdr
row=keys
hdr=lost
hdr=lost pic=low
hdr=lost last=one res=replug
hdr=lost last=one res=replug why=yes
cable=out hdr=lost last=one res=replug
cable=out gone=yes hdr=lost last=one res=replug
hdr=lost last=one miss=quick res=replug
hdr=lost last=one lum=no res=replug
hdr=lost last=one lum=no res=reboot tried=replug
hdr=lost last=one res=reboot tried=replug
hdr=lost last=one res=replug tried=repair
hdr=lost last=one res=failed tried=repair
hdr=lost last=one res=failed tried=reboot,replug
hdr=lost last=one pic=low res=failed tried=reboot,replug
hdr=off last=one lum=no noHdr=yes res=failed tried=reboot,replug
hdr=lost last=one pic=low res=no5k tried=repair
hdr=lost pic=low unlisted=yes
hdr=lost last=one pic=low res=no5k tried=repair unlisted=yes
hdr=lost last=one pic=low res=failed tried=reboot,replug unlisted=yes
hdr=lost last=one res=turnon tried=repair
hdr=lost last=one res=limit tried=repair
hdr=lost last=one res=broken tried=repair
auto=no hdr=lost last=one miss=boot res=broken
cable=half hdr=lost last=one miss=nopic tried=repair
hdr=lost last=one res=failed lid=yes
hdr=lost last=one res=multi
hdr=lost run=one
hdr=lost pic=low run=one was=low
hdr=lost run=one leave=yes
hdr=lost run=one stuck=yes
ending=stop hdr=lost run=one
ending=soft hdr=lost pic=low run=one was=low
other=yes run=one
calm=yes hdr=lost pic=soft
cable=half calm=yes hdr=lost miss=soft pic=soft
calm=yes hdr=lost last=one res=replug
calm=yes hdr=lost pic=low
calm=yes hdr=off last=one lum=no noHdr=yes res=failed row=keys tried=reboot,replug
pic=mode
keys=dead
busy=keys keys=dead
keys=dead miss=keys
keys=off row=keys
both=yes
both=yes only=both row=keys
both=yes only=one row=keys
both=yes busy=only only=one
both=yes miss=only only=one
cable=dark
busy=only cable=dark only=one
cable=dark miss=only only=one
hdr=off noHdr=yes row=hdr
busy=hdr row=hdr
hdr=off miss=hdr noHdr=yes row=hdr
hdr=off lum=no noHdr=yes
hdr=off lum=no noHdr=yes busy=lum
hdr=off lum=no noHdr=yes miss=lum
perm=no row=pc
blind=yes
busy=check fresh=yes
busy=boot
cable=out
cable=out last=one
busy=find cable=out
cable=out miss=find
cable=half
cable=out hdr=lost last=one res=cut
cable=out hdr=lost last=one perm=no res=cut
ask=repair hdr=lost
ask=repair hdr=lost both=yes
ask=repair hdr=lost miss=uac
ask=repair hdr=lost miss=gone
ask=reboot hdr=lost last=one res=reboot tried=replug
ask=quit
ask=quit hdr=lost run=one
ask=quit hdr=lost run=one stuck=yes
ask=repair at=win hdr=lost last=one res=failed tried=repair
ask=reboot at=win hdr=lost last=one res=reboot tried=replug
ask=stop at=win hdr=lost run=one stuck=yes
ask=soft at=win hdr=lost pic=low run=one was=low
last=one
last=one lum=no
hdr=off last=one noHdr=yes
hdr=off last=dim lum=no noHdr=yes
hdr=lost last=halt
"@ -split "`r?`n")

$noon = [DateTime]"2026-12-30T12:00:00"
function New-Live {
    # A repair at a second of its course
    param([hashtable]$State, [double]$Second = 52)

    $stages = @(0, "check", 0), @(5, "target", 0), @(8, "backup", 0), @(29, "link", 1), @(76, "wait", 1), @(90, "apply", 1), @(102, "verify", 1)
    $history = foreach ($stage in $stages) { if ($stage[0] -le $Second) { [pscustomobject]@{ UpdatedAt = $noon.AddSeconds($stage[0]).ToString("o"); StageId = $stage[1]; Round = $stage[2] } } }
    Get-StudioDisplayRepairLive -State $State -Progress ([pscustomobject]@{ StartedAt = $noon.ToString("o"); LimitSeconds = 30; History = @($history) }) -Now $noon.AddSeconds($Second) -Run @{ BackupWritten = $true }
}
$levels = @{ External = @{ Percent = 62; Source = "sdr"; Failed = $false }; Internal = @{ Percent = 70; Failed = $false } }
function New-PanelModel {
    param([string]$Changes = "", [string]$Language = "zh-CN", [double]$Second = 52)

    $state = New-State $Changes $Language
    $levels.External.Source = if ($state.hdr -eq "on") { "sdr" } else { "back" }
    Get-StudioDisplayPanelModel -State $state -Live $(if ($state.run -and -not $state.other) { New-Live $state $Second }) -Levels $levels
}
function New-WindowModel {
    param([string]$Changes = "", [string]$Language = "zh-CN", [double]$Second = 52)

    $state = New-State $Changes $Language
    $words = Get-PanelWords $state
    $last = @{ times = @("14:02", "14:02", "14:03", "14:07", "14:07"); used = ($words.span.minSec -f 5, 47); rounds = 2; ticks = @("14:06", "14:06"); step = 2
        sums = @($words.sum.backup, ($words.sum.took -f 1, ($words.span.sec -f 51)), $words.sum.found[0], $words.sum.hdr, $words.sum.all) }
    Get-StudioDisplayRepairWindowModel -State $state -Live $(if ($state.run) { New-Live $state $Second }) -Last $last
}

# --- the windows and what they are told

$did = New-Object Collections.Generic.List[string]
$invoke = { param($Do, $Value) $did.Add("$Do$(if ($null -ne $Value) { "=$Value" })") }
function Get-Did { $all = $did -join " "; $did.Clear(); $all }

# Lets the windows work for a while.
function Wait-Look {
    param([int]$Milliseconds)

    $frame = New-Object Windows.Threading.DispatcherFrame
    $timer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
    $timer.Interval = [TimeSpan]::FromMilliseconds($Milliseconds)
    $timer.Tag = $frame
    $timer.add_Tick({ $this.Stop(); $this.Tag.Continue = $false })
    $timer.Start()
    [Windows.Threading.Dispatcher]::PushFrame($frame)
}
function Get-Handle { param([hashtable]$Layer) (New-Object Windows.Interop.WindowInteropHelper $Layer.Window).Handle }
$keys = @{ Tab = 9; Enter = 13; Esc = 27; Space = 32; PageUp = 33; PageDown = 34; End = 35; Home = 36; Left = 37; Up = 38; Right = 39; Down = 40 }
function Send-Key {
    param([hashtable]$Layer, [string[]]$Name)
    foreach ($one in $Name) {
        [TestWindows]::Key((Get-Handle $Layer), $keys[$one], $true, $false)
        [TestWindows]::Key((Get-Handle $Layer), $keys[$one], $false, $false)
        Wait-Look 25
    }
}
# Clicks a place of a window: whatever is on top there gets it. The desktop of the test has no mouse, so the events are
# raised by hand, and all of them are at the same spot. After: how many milliseconds after the click before.
$clickedAt = 0
function Send-Click {
    param([hashtable]$Layer, $Element, [double]$AtX = 0.5, [double]$AtY = 0.5, [int]$After = 5000)

    $script:clickedAt += $After
    $spot = $Element.TranslatePoint([Windows.Point]::new($Element.ActualWidth * $AtX, $Element.ActualHeight * $AtY), $Layer.Window)
    $hit = $Layer.Window.InputHitTest($spot)
    if (-not $hit) { return }
    foreach ($kind in [Windows.Input.Mouse]::PreviewMouseDownEvent, [Windows.Input.Mouse]::MouseDownEvent) {
        $press = [Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice, $script:clickedAt, [Windows.Input.MouseButton]::Left)
        $press.RoutedEvent = $kind
        $hit.RaiseEvent($press)
        if ($press.Handled -and $kind.Name -like "Preview*") { return }
    }
    for ($at = $hit; $at; $at = if ($at -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($at) } else { [Windows.LogicalTreeHelper]::GetParent($at) }) {
        if ($at -is [Windows.Controls.RadioButton]) { $at.IsChecked = $true; return }
        if ($at -is [Windows.Controls.Primitives.ToggleButton]) { $at.IsChecked = -not $at.IsChecked; return }
        if ($at -is [Windows.Controls.Primitives.ButtonBase]) { $at.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent, $at)); return }
    }
}
# A window that somebody writes in
function New-TestBox {
    $box = New-Object Windows.Window
    $box.Width = 300; $box.Height = 200; $box.Left = 40; $box.Top = 40; $box.ShowInTaskbar = $false
    $box.Content = New-Object Windows.Controls.TextBox
    $box.Show()
    [void]$box.Activate()
    [void]$box.Content.Focus()
    $box
}
function Get-Peer { param($Element) [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($Element) }
function Find-Control { param([hashtable]$Layer, [string]$Do) [StudioDisplayLook.Tree]::Find($Layer.Parts.Sheet, $Do) }
function Set-Still { param([bool]$Still) [StudioDisplayLook.Motion]::Still = $Still }

# Goes through every situation in a language: draws it, looks for texts that are cut off, and clicks everything. Scale: as
# on a screen with that scale; 0: on the real one.
function Test-Situations {
    param([hashtable]$Layer, [scriptblock]$Make, [scriptblock]$Draw, [scriptblock]$Expected, [string]$Language, [bool]$Click, [double]$Scale)

    $found = @{ Cut = @(); Close = @(); Order = @(); Small = @(); Covered = @(); Said = @(); Primary = @(); Count = 0; Error = @() }
    foreach ($situation in $situations) {
        $found.Count++
        try {
            $model = & $Make $situation $Language
            & $Draw $model
            # When the window takes another size, it asks for the scale of the real screen again.
            foreach ($time in 1, 2) { if ($Scale -and $Layer.Scale -ne $Scale) { Set-TestScale $Layer $Scale } }
            $Layer.Window.UpdateLayout()
            foreach ($cut in [TestLook]::Cut($Layer.Parts.Sheet)) { $found.Cut += "[$situation] $cut" }
            $stops = [StudioDisplayLook.Tree]::Stops($Layer.Parts.Sheet)
            # The two buttons in the corner of a window touch each other, as everywhere in Windows.
            $apart = [Collections.Generic.List[Windows.FrameworkElement]]@($stops | Where-Object { $_.Uid -ne "win:aside" })
            foreach ($close in [TestLook]::Close($Layer.Parts.Sheet, $apart, $(if ($Layer.Name -eq "Panel") { 12 } else { 18 }))) { $found.Close += "[$situation] $close" }
            foreach ($stop in $stops) {
                if ($stop.ActualWidth -lt 24 -or $stop.ActualHeight -lt 24) { $found.Small += "[$situation] $($stop.Uid) $([int]$stop.ActualWidth) x $([int]$stop.ActualHeight)" }
                $away = [TestLook]::Covered($Layer.Window, $stop)
                if ($away) { $found.Covered += "[$situation] $($stop.Uid): $away" }
            }
            if (-not $Click) { continue }
            $wanted = @(& $Expected $model) -join " "
            $order = @($stops | ForEach-Object { $_.Uid }) -join " "
            if ($order -cne $wanted) { $found.Order += "[$situation] $order, expected $wanted" }
            if (@($stops | Where-Object { $_ -is [Windows.Controls.Button] -and [object]::ReferenceEquals($_.Style, $Layer.Window.FindResource("Primary")) }).Count -gt 1) { $found.Primary += "[$situation]" }
            foreach ($stop in $stops) {
                if ($stop -is [Windows.Controls.Slider] -or $stop.Uid -eq "win:aside") { continue }
                $did.Clear()
                if ($stop -is [Windows.Controls.RadioButton]) {
                    $chosen = $stop.IsChecked
                    ([Windows.Automation.Provider.ISelectionItemProvider](Get-Peer $stop).GetPattern("SelectionItem")).Select()
                    $said = Get-Did
                    if ($said -cne $(if ($chosen) { "" } else { $stop.Uid })) { $found.Said += "[$situation] $($stop.Uid) said '$said'" }
                    continue
                }
                (Get-Peer $stop).GetPattern($(if ($stop -is [Windows.Controls.Primitives.ToggleButton]) { "Toggle" } else { "Invoke" })) | ForEach-Object { if ($_ -is [Windows.Automation.Provider.IToggleProvider]) { $_.Toggle() } else { $stop.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent, $stop)) } }
                $said = Get-Did
                if ($said -cne $(if ($null -eq $stop.Tag) { "" } else { $stop.Uid })) { $found.Said += "[$situation] $($stop.Uid) said '$said'" }
            }
        }
        catch { $found.Error += "[$situation] $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber))" }
    }
    $found
}

function Assert-Situations {
    param([string]$What, [hashtable]$Found, [bool]$Click)

    Assert-None "$What is drawn in every situation" $Found.Count $Found.Error
    Assert-None "$What shows every text whole" $Found.Count $Found.Cut
    Assert-None "$What keeps what can be clicked apart" $Found.Count $Found.Close
    Assert-None "$What has nothing to click that is smaller than 24" $Found.Count $Found.Small
    Assert-None "$What takes a click on every control, near its edges, too" $Found.Count $Found.Covered
    if (-not $Click) { return }
    Assert-None "$What has what the model says, in the order of the Tab key" $Found.Count $Found.Order
    Assert-None "$What reports what is pressed, and nothing while it waits" $Found.Count $Found.Said
    Assert-None "$What has one main button at the most" $Found.Count $Found.Primary
}

# Windows tells a window that its screen has another scale.
function Set-TestScale {
    param([hashtable]$Layer, [double]$Scale)

    $high = $Layer.Tall + $(if ($Layer.Name -eq "Panel") { 72 } else { 120 })
    [TestWindows]::Scale((Get-Handle $Layer), [int](96 * $Scale), [int]($Layer.Parts.Reveal.Width * $Scale), [int]($high * $Scale))
    # WPF only tells of a change. When the window has been placed again, it has the scale of the real screen, and WPF still this one.
    if ($Layer.Scale -ne $Scale) { Set-LookScale $Layer (96 * $Scale) }
    $Layer.Window.UpdateLayout()
}
# The font of the characters that are not Latin letters, in one of the texts of a window. One that the program brings along
# is named by its file.
function Get-LetterFont {
    param([hashtable]$Layer, [string]$Text, $Family = $Layer.Window.FindResource("Family.$Text"))
    (($Family.FamilyMaps | Select-Object -Last 1).Target -split ",")[0] -replace "^file:.*#"
}
$drawPanel = { param($Model) Update-StudioDisplayPanel -Model $Model }
$drawWindow = { param($Model) Update-StudioDisplayRepairWindow -Model $Model }

# The controls that belong to a model of the panel, from top to bottom.
$panelStops = {
    param($Model)

    foreach ($row in $Model.rows) {
        if ($row.can) { "row:$($row.id)" }
        foreach ($part in $row.parts) { if ($part.kind -eq "switch") { $part.do } elseif ($part.kind -eq "pick") { $part.picks.do } elseif ($part.kind -eq "acts") { foreach ($item in $part.items) { $item.do } } }
    }
    if ($Model.bright.on -and $null -ne $Model.bright.percent) { "bright:external" }
    if ($Model.bright.act) { $Model.bright.act.do }
    if ($Model.inner.on -and $null -ne $Model.inner.percent) { "bright:internal" }
    if ($Model.ask) { $Model.ask.yes.do; $Model.ask.no.do } else { foreach ($link in $Model.links) { $link.do } }
}
$windowStops = {
    param($Model)

    "win:aside"
    "win:close"
    foreach ($link in $Model.links) { $link.do }
    foreach ($act in $(if ($Model.asking) { $Model.primary, $Model.second } else { $Model.second, $Model.primary })) { if ($act) { $act.do } }
}

# --- the panel

function Test-PanelDrawn {
    Initialize-StudioDisplayPanel -Invoke $invoke
    $layer = $studioDisplayPanelView
    $parts = $layer.Parts
    # Its first opening is done beforehand, and nobody must notice it.
    $box = New-TestBox
    $seen = New-Object Collections.Generic.List[string]
    $layer.Window.add_IsVisibleChanged({ $seen.Add("$($this.IsVisible) $($this.DataContext.Stage.Opacity)") })
    $layer.Window.add_Activated({ $seen.Add("active") })
    foreach ($time in 1, 2) {
        Update-StudioDisplayPanel -Model (New-PanelModel)
        Wait-Look 60
        $seen.Add("$($layer.Window.IsVisible) $(Test-StudioDisplayPanelShown) $($layer.Stage.Opacity) $($box.Content.IsKeyboardFocused)")
    }
    Assert-Same "The panel is opened once beforehand, clear as glass and without the focus" "True 0, False 0, False False 1 True, False False 1 True" ($seen -join ", ")
    $box.Close()
    $seen.Clear()
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Wait-Look 700
    Assert-Same "Then it opens as usual, and nothing of it is there before it moves" "True 0, active 1 True" "$($seen -join ', ') $($layer.Stage.Opacity) $($null -eq $parts.Reveal.Clip)"
    Set-Still $true

    # Where it is
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $scale = [StudioDisplayLook.Native]::ScaleAt($work.Left + 5, $work.Top + 5)
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    $corner = $parts.Sheet.PointToScreen([Windows.Point]::new($parts.Sheet.ActualWidth, $parts.Sheet.ActualHeight))
    Assert-That "Without an icon the panel stands 12 from the corner of the screen" ([Math]::Abs($work.Right - $corner.X - 12 * $scale) -le 1 -and [Math]::Abs($work.Bottom - $corner.Y - 12 * $scale) -le 1) "$($corner.X), $($corner.Y) in $work at $scale"
    Assert-That "Its window ends where the taskbar begins" ($edges.Bottom -eq $work.Bottom) "$($edges.Bottom), $($work.Bottom)"
    Hide-StudioDisplayPanel
    $icon = New-Object Drawing.Rectangle ([int]($work.Left + $work.Width / 2)), ($work.Bottom + 4), 48, 48
    if (-not [Windows.Forms.Screen]::PrimaryScreen.Bounds.IntersectsWith($icon)) { $icon.Y = $work.Bottom - 48 }
    Show-StudioDisplayPanel -Model (New-PanelModel) -Near $icon
    $middle = $parts.Sheet.PointToScreen([Windows.Point]::new($parts.Sheet.ActualWidth / 2, 0)).X
    Assert-That "Near an icon the panel stands in the middle above it" ([Math]::Abs($middle - $icon.Left - 24) -le 1) "$middle, $($icon.Left + 24)"

    # Every situation
    foreach ($language in "zh-CN", "en") {
        Assert-Situations "The panel ($language)" (Test-Situations $layer ${function:New-PanelModel} $drawPanel $panelStops $language $true) $true
    }
    foreach ($size in 1.0, 1.25, 1.5) {
        foreach ($language in $(if ($size -eq 1.0) { "en", "zh-CN" } else { "en" })) { Assert-Situations "At $($size * 100) %, the panel ($language)" (Test-Situations $layer ${function:New-PanelModel} $drawPanel $panelStops $language $false $size) $false }
        if ($size -eq 1.0) { Assert-Same "At 100 %, small Chinese characters have even strokes" "Microsoft YaHei UI, Noto Serif SC" "$(Get-LetterFont $layer 'Body'), $(Get-LetterFont $layer 'Row')" }
    }
    Hide-StudioDisplayPanel
}

# The other languages: the texts have other lengths and other fonts, and in some of them the panel is wider. What is
# reported is the same everywhere.
function Test-PanelSpoken {
    Initialize-StudioDisplayPanel -Invoke $invoke
    $layer = $studioDisplayPanelView
    $parts = $layer.Parts
    $sheet = $parts.Sheet
    $external = $layer.External.Slider
    $internal = $layer.Internal.Slider
    Set-Still $true
    $question = "ask=repair hdr=lost miss=uac"
    Show-StudioDisplayPanel -Model (New-PanelModel $question)
    Wait-Look 100
    $layer.Window.UpdateLayout()
    $fresh = [TestLook]::Picture($sheet)
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $change = { param([string]$Changes) $model = New-PanelModel $Changes $language; Update-StudioDisplayPanel -Model $model; $layer.Window.UpdateLayout(); $model }
    $end = { param($Slider) $sheet.ActualWidth - $Slider.TranslatePoint([Windows.Point]::new($Slider.ActualWidth, 0), $sheet).X }

    # The language changes while the panel is open.
    $sizes = @()
    $names = @()
    foreach ($language in $others) {
        $words = Get-PanelWords @{ lang = $language }
        $wide = if ($words.wide) { 396 } else { 372 }
        $null = & $change "hdr=lost run=one"
        $units = $parts.PercentUnit.Text
        $model = & $change "both=yes only=both"
        $edge = [Math]::Round(($work.Right - $sheet.PointToScreen([Windows.Point]::new($sheet.ActualWidth, 0)).X) / $layer.Scale)
        $is = "$($sheet.ActualWidth), $(& $end $external), $(& $end $internal), $edge, $units$($parts.ExternalUnit.Text)$($parts.InternalUnit.Text)"
        $wanted = "$wide, 23, 23, 12, $($words.unit * 3)"
        if ($is -cne $wanted) { $sizes += "$language has $is, expected $wanted" }
        if (-not $words.cjk -and $parts.Word.ActualHeight -ne 256) { $sizes += "$language has $($parts.Word.ActualHeight) for the word on the band" }

        # What a screen reader finds, and what it sets
        $peer = Get-Peer $external
        $is = @("$($peer.GetName()) $($peer.Text)")
        $wanted = @("$($model.bright.name)$($words.comma)$($model.bright.say) 62$($words.unit)")
        ([Windows.Automation.Provider.IValueProvider]$peer).SetValue("30$($words.unit)")
        $is += "$($external.Value)"
        $wanted += "30"
        $model = & $change "row=hdr"
        $is += (Get-Peer $parts.InternalName).GetName()
        $wanted += @($model.inner.name, $model.inner.label, "70$($words.unit)", $model.inner.note) -join $words.comma
        $is += (Get-Peer (Find-Control $layer "guard")).GetName()
        $wanted += @($model.rows[3].parts | Where-Object { $_.do -eq "guard" })[0].label
        $model = & $change "ask=quit"
        $is += (Get-Peer (Find-Control $layer "ask:no")).GetHelpText()
        $wanted += $model.ask.title + $words.join + $model.ask.text
        $null = & $change $question
        for ($at = 0; $at -lt $is.Count; $at++) { if (-not [string]::Equals($is[$at], $wanted[$at])) { $names += "$language says '$($is[$at])', expected '$($wanted[$at])'" } }
    }
    Assert-None "Every language has its width and its percent sign" $others.Count $sizes
    Assert-None "In every language a screen reader finds the right names" $others.Count $names
    Update-StudioDisplayPanel -Model (New-PanelModel $question)
    $layer.Window.UpdateLayout()
    Assert-Same "Back in Chinese, nothing of another language is left" 0 ([TestLook]::Differ($fresh, [TestLook]::Picture($sheet)))

    $letters = @{ ja = "Noto Serif JP", "Yu Gothic UI"; ko = "Noto Serif KR", "Malgun Gothic"; "zh-Hant" = "Noto Serif TC", "Microsoft JhengHei UI" }
    $fonts = @()
    foreach ($size in 0, 1.0) {
        # Letters take whole pixels up to 125 %. At 100 % these are the largest, so their widths differ most there.
        foreach ($language in $others) {
            Assert-Situations "$(if ($size) { 'At 100 %, the' } else { 'The' }) panel ($language)" (Test-Situations $layer ${function:New-PanelModel} $drawPanel $panelStops $language $false $size) $false
            $serif, $plain = if ($letters[$language]) { $letters[$language] } else { "Noto Serif SC", "Noto Serif SC" }
            $is = "$(Get-LetterFont $layer 'Row'), $(Get-LetterFont $layer 'Body')"
            $wanted = "$serif, $(if ($layer.Scale -lt 1.25) { $plain } else { $serif })"
            if ($is -cne $wanted) { $fonts += "$language at $($layer.Scale) has $is, expected $wanted" }
        }
    }
    Assert-None "Every language has its own characters, and small ones have even strokes at 100 %" (2 * $others.Count) $fonts
    Hide-StudioDisplayPanel

    # The Korean font of the program only has the letters and marks that its words need.
    $own = $studioDisplayTheme.Faces.Own.ko
    if ("ko" -notin $others -or -not $own) { return }
    $words = ConvertTo-Json $studioDisplayPanelWords["ko"] -Depth 20
    $letters = @([regex]::Matches($words, "[^\u0000-\u00FF\u0152\u0153\u2013]") | ForEach-Object { $_.Value } | Sort-Object -Unique)
    $lack = foreach ($font in $own) {
        $face = New-Object Windows.Media.GlyphTypeface ([Uri]($font -replace "#.*"))
        foreach ($letter in $letters) { if (-not $face.CharacterToGlyphMap.ContainsKey([int][char]$letter)) { "$letter in $(@($face.FamilyNames.Values)[0])" } }
    }
    Assert-None "The Korean font of the program has every letter of the words" $letters.Count $lack
    $files = New-Object Collections.Generic.SortedSet[string]
    $large = New-Object Collections.Generic.SortedSet[string]
    foreach ($size in 2.0, 1.0) {
        foreach ($case in "", "row=hdr", "ask=quit", "hdr=lost last=one res=replug") {
            Show-StudioDisplayPanel -Model (New-PanelModel $case "ko")
            foreach ($time in 1, 2) { if ($layer.Scale -ne $size) { Set-TestScale $layer $size } }
            $layer.Window.UpdateLayout()
            if ($size -eq 2) { [void][TestLook]::Korean($layer.Stage, $files) } else { [void][TestLook]::Korean($parts.Word, $large) }
            Hide-StudioDisplayPanel
        }
    }
    Assert-Same "Korean is written with the font of the program, its large letters at 100 %, too" "notoserifkr-regular.ttf notoserifkr-semibold.ttf, notoserifkr-semibold.ttf" "$($files -join ' '), $($large -join ' ')"
}

function Test-PanelUsed {
    Initialize-StudioDisplayPanel -Invoke $invoke -Near { $script:askedNear++; $script:icon }
    $layer = $studioDisplayPanelView
    $parts = $layer.Parts
    Set-Still $true
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Wait-Look 100

    # The language changes while it is open.
    Update-StudioDisplayPanel -Model (New-PanelModel "row=hdr")
    [void](Find-Control $layer "guard").Focus()
    $switch = Find-Control $layer "guard"
    $model = New-PanelModel "row=hdr" "en"
    Update-StudioDisplayPanel -Model $model
    $layer.Window.UpdateLayout()
    Assert-Same "Another language is there at once, and the focus stays" "$($model.word) $($model.rows[3].label) $($model.rows[3].v) guard True" "$($parts.Word.Children[0].Children[0].Tag.Text) $($layer.Rows[3].Parts.Label.Text) $($layer.Rows[3].Parts.Value.Tag.Text) $(Get-LookFocus $layer) $([object]::ReferenceEquals($switch, (Find-Control $layer 'guard')))"

    # The icon goes to another screen, so the panel follows it. Windows tells of such a change in many messages.
    $script:askedNear = 0
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $script:icon = New-Object Drawing.Rectangle ([int]($work.Left + $work.Width / 3)), ($work.Bottom + 4), 48, 48
    if (-not [Windows.Forms.Screen]::PrimaryScreen.Bounds.IntersectsWith($script:icon)) { $script:icon.Y = $work.Bottom - 48 }
    foreach ($time in 1..3) { [TestWindows]::Screens((Get-Handle $layer)); Wait-Look 200 }
    $early = $script:askedNear
    Wait-Look 700
    $middle = $parts.Sheet.PointToScreen([Windows.Point]::new($parts.Sheet.ActualWidth / 2, 0)).X
    Assert-Same "When the screens have changed, the panel follows the icon once, after things have settled" "0 1 True" "$early $script:askedNear $([Math]::Abs($middle - $script:icon.Left - 24) -le 1)"
    Hide-StudioDisplayPanel
    Show-StudioDisplayPanel -Model (New-PanelModel "row=hdr" "en")

    Test-PanelReader $layer
    Test-PanelKeys $layer
    Test-PanelMouse $layer
    Test-PanelMotion $layer
    Test-PanelLook $layer
    Hide-StudioDisplayPanel
}

# Section 11: what a screen reader finds
function Test-PanelReader {
    param([hashtable]$Layer)

    $parts = $Layer.Parts
    $en = Get-PanelWords @{ lang = "en" }
    $model = New-PanelModel "both=yes only=both row=hdr" "en"
    Update-StudioDisplayPanel -Model $model
    $Layer.Window.UpdateLayout()
    $head = Get-Peer $Layer.Rows[3].Parts.Head
    $other = Get-Peer $Layer.Rows[0].Parts.Head
    Assert-Same "A row says its name, its value and whether it is open" "HDR: $($model.rows[3].v), $($en.a11y.open); $($model.rows[0].label): $($model.rows[0].v), $($en.a11y.shut)" "$($head.GetName()), $($head.GetHelpText()); $($other.GetName()), $($other.GetHelpText())"
    $external = Get-Peer $Layer.External.Slider
    $internal = Get-Peer $Layer.Internal.Slider
    Assert-Same "Each slider says which display it is and how bright" "$($model.bright.name), $($model.bright.say) 62% Slider; $($model.inner.name), $($model.inner.label), $($model.inner.note) 70% Slider" "$($external.GetName()) $($external.Text) $($external.GetAutomationControlType()); $($internal.GetName()) $($internal.Text) $($internal.GetAutomationControlType())"
    $model = New-PanelModel "hdr=off noHdr=yes" "en"
    Update-StudioDisplayPanel -Model $model
    $Layer.Window.UpdateLayout()
    Assert-Same "While the built-in panel is dark, its slider is gone and a text tells its level" "Collapsed $($model.bright.name), $($model.bright.say); $($model.inner.name), $($model.inner.label), 70%, $($model.inner.note)" "$($Layer.Internal.Slider.Visibility) $((Get-Peer $Layer.External.Slider).GetName()); $((Get-Peer $parts.InternalName).GetName())"

    $model = New-PanelModel "hdr=lost last=one res=reboot tried=replug" "en"
    Update-StudioDisplayPanel -Model $model
    Assert-Same "What is open is read out once" "$($model.say) Polite 0 Visible" "$($parts.Say.Text) $([Windows.Automation.AutomationProperties]::GetLiveSetting($parts.Say)) $($parts.Say.Opacity) $($parts.Say.Visibility)"
    $model = New-PanelModel "ask=quit" "en"
    Update-StudioDisplayPanel -Model $model
    $Layer.Window.UpdateLayout()
    Assert-Same "Both answers tell the question" "$($model.ask.title) $($model.ask.text)" ((@("quit:go", "ask:no") | ForEach-Object { (Get-Peer (Find-Control $Layer $_)).GetHelpText() }) | Select-Object -Unique)
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost run=one" "en")
    $Layer.Window.UpdateLayout()
    $bar = Get-Peer $parts.Progress
    $percent = ([Windows.Automation.Provider.IRangeValueProvider]$bar.GetPattern("RangeValue")).Value
    Assert-That "The percentage can be read, but is not read out" ($bar.GetName() -eq $en.btn.repair -and $percent -gt 26 -and $percent -lt 60 -and $parts.Say.Text -notmatch '%') "$($bar.GetName()) $percent"
}

# Section 10: the keyboard
function Test-PanelKeys {
    param([hashtable]$Layer)

    # Where the focus is when it opens
    $starts = foreach ($case in "", "hdr=lost", "ask=quit", "cable=out", "busy=boot", "hdr=lost last=one res=replug", "both=yes only=both busy=keys keys=dead") {
        Hide-StudioDisplayPanel
        Show-StudioDisplayPanel -Model (New-PanelModel $case)
        Get-LookFocus $Layer
    }
    Assert-Same "The panel opens on the main button, else on the external slider, else on the first link" "bright:external ask:repair ask:no find settings bright:external bright:external" ($starts -join " ")

    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=keys")
    [void]$Layer.Rows[0].Parts.Head.Focus()
    $wanted = @(& $panelStops (New-PanelModel "both=yes only=both row=keys"))
    $order = foreach ($step in 1..$wanted.Count) { Send-Key $Layer Tab; Get-LookFocus $Layer }
    Assert-Same "Tab goes through everything and comes back to the beginning" ((@($wanted | Select-Object -Skip 1) + $wanted[0]) -join " ") ($order -join " ")
    Update-StudioDisplayPanel -Model (New-PanelModel)
    [void]$Layer.Rows[0].Parts.Head.Focus()
    $order = foreach ($key in "Up", "Down", "Down", "Down", "Down", "Down", "Up") { Send-Key $Layer $key; Get-LookFocus $Layer }
    Assert-Same "The arrows go from row to row and stop at the ends" "row:pc row:cable row:pic row:hdr row:keys row:keys row:hdr" ($order -join " ")
    Update-StudioDisplayPanel -Model (New-PanelModel "row=hdr")
    $fold = @([StudioDisplayLook.Tree]::Stops($Layer.Rows[3].Parts.Body) | Where-Object { $_.Uid -eq "row:hdr" })[0]
    [void]$fold.Focus()
    Send-Key $Layer Down, Up
    Assert-That "From a link they go nowhere" ([object]::ReferenceEquals([Windows.Input.FocusManager]::GetFocusedElement($Layer.Window), $fold))
    Update-StudioDisplayPanel -Model (New-PanelModel)
    [void]$Layer.Rows[3].Parts.Head.Focus()
    [void](Get-Did)
    Send-Key $Layer Enter, Space, Esc
    Assert-Same "Enter and Space press a row, Esc goes one step back" "row:hdr row:hdr esc" (Get-Did)

    # The sliders
    [void]$Layer.External.Slider.Focus()
    $said = foreach ($key in "Right", "Left", "Up", "Down", "PageUp", "PageDown", "Home", "End") { Send-Key $Layer $key; Get-Did }
    Assert-Same "The keys of a slider: 5 %, 10 % and the ends" "bright:external=67 62 67 62 72 62 0 100" (($said -replace " bright:external:end", "" -replace "(?<=.)bright:external=", "" -join " ") -replace " bright:external=", " ")
    Update-StudioDisplayPanel -Model (New-PanelModel)
    [TestWindows]::Shift($true)
    Send-Key $Layer Right
    [TestWindows]::Shift($false)
    Assert-Same "With Shift it is 1 %" "bright:external=63 bright:external:end" (Get-Did)
    $model = New-PanelModel "both=yes only=both"
    $model.inner.levels = 0, 40, 70, 100
    Update-StudioDisplayPanel -Model $model
    [void]$Layer.Internal.Slider.Focus()
    $said = foreach ($key in "Right", "Left", "Left", "Left") { Send-Key $Layer $key; Get-Did }
    Assert-Same "A panel with few levels goes to the next one, down to 0, and the other slider stays" "100 70 40 0 62" "$($said -replace 'bright:internal=(\d+) bright:internal:end', '$1') $($Layer.External.Slider.Value)"

    # The frame around what has the focus
    $frame = { $stop = Find-Control $Layer "settings"; [void]$stop.Focus(); [Windows.Media.VisualTreeHelper]::GetChild([Windows.Media.VisualTreeHelper]::GetChild($stop, 0), 0).Visibility }
    $Layer.Window.Tag = ""
    $mouse = & $frame
    Send-Key $Layer Tab
    Assert-Same "The focus has a frame after a key, not after a click" "Hidden Visible" "$mouse $(& $frame)"

    # The focus when the content changes
    $moves = foreach ($case in @("hdr=lost", "ask:repair", "ask=repair hdr=lost"), @("ask=repair hdr=lost", "ask:no", "hdr=lost"), @("row=pic", "row:pic", ""), @("row=pic", "settings", "row=cable"),
        @("keys=dead", "keys:start", "busy=keys keys=dead"), @("busy=keys keys=dead", "keys:start", ""), @("cable=out", "find", "busy=find cable=out"), @("hdr=lost", "accept", "cable=out"), @("both=yes", "only:both", "both=yes only=both row=keys"),
        @("hdr=off lum=no noHdr=yes", "lum:again", "hdr=off lum=no noHdr=yes busy=lum"), @("hdr=off lum=no noHdr=yes", "lum:again", "hdr=off noHdr=yes")) {
        Update-StudioDisplayPanel -Model (New-PanelModel $case[0])
        Wait-Look 20
        [void](Find-Control $Layer $case[1]).Focus()
        Update-StudioDisplayPanel -Model (New-PanelModel $case[2])
        Wait-Look 20
        "$($case[1])>$(Get-LookFocus $Layer)"
    }
    Assert-Same "The focus stays on the same action, or goes back to where it came from, and never gets lost" "ask:repair>ask:no ask:no>ask:repair row:pic>row:pic settings>settings keys:start>keys:start keys:start>row:keys find>find accept>sheet only:both>only lum:again>lum:again lum:again>sheet" ($moves -join " ")

    # A question
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost")
    Update-StudioDisplayPanel -Model (New-PanelModel "ask=repair hdr=lost")
    $Layer.Window.UpdateLayout()
    [void](Get-Did)
    $yes = Find-Control $Layer "repair:go"
    Send-Click $Layer $yes
    $early = Get-Did
    Wait-Look 750
    Send-Click $Layer $yes
    Assert-Same "The button that does it takes no click in the first 700 ms" " repair:go" "$early $(Get-Did)"
    $said = foreach ($wait in $true, $false) {
        $model = New-PanelModel "ask=repair hdr=lost"
        $model.ask.yes.wait = $wait
        Update-StudioDisplayPanel -Model $model
        Send-Click $Layer $yes
        "$(Get-Did)$($yes.Opacity)"
    }
    Assert-Same "While Windows asks for the permission it waits, and stays the same button" "0.45 repair:go1 True" "$said $([object]::ReferenceEquals($yes, (Find-Control $Layer 'repair:go')))"

    # Space held down
    $script:held = foreach ($case in @("hdr=lost run=one", $true), @("hdr=lost run=one", $false), @("other=yes run=one", $true)) {
        Update-StudioDisplayPanel -Model (New-PanelModel $case[0])
        [void](Find-Control $Layer "more").Focus()
        [void](Get-Did)
        $handle = Get-Handle $Layer
        [TestWindows]::Key($handle, 32, $true, $false)
        for ($time = 0; $time -lt $(if ($case[1]) { 2100 } else { 300 }); $time += 100) { Wait-Look 100; [TestWindows]::Key($handle, 32, $true, $true) }
        [TestWindows]::Key($handle, 32, $false, $false)
        Wait-Look 60
        "$(Get-Did)@$(Get-LookFocus $Layer)"
    }
    Assert-Same "Space held for 2 s ends a repair once; a short press, or a repair that is not ours, presses the button" "hold@sheet more@more more@more" ($held -join " ")

    # The key was already down when the panel opened, or the panel has lost the focus while it was held. The question whether the
    # repair should end is no reason to wait either.
    $holds = foreach ($case in @($false, $false, "hdr=lost run=one"), @($true, $true, "hdr=lost run=one"), @($true, $false, "hdr=lost run=one ask=stop")) {
        Update-StudioDisplayPanel -Model (New-PanelModel $case[2])
        [void]$Layer.Parts.Sheet.Focus()
        [void](Get-Did)
        $began = [Diagnostics.Stopwatch]::StartNew()
        $told = 0
        [TestWindows]::Key($handle, 32, $true, -not $case[0])
        for ($time = 0; $time -lt 3600 -and -not $told; $time += 100) {
            Wait-Look 100
            if ($case[1] -and $time -eq 1000) { $box = New-TestBox; Wait-Look 60; $box.Close(); [void]$Layer.Window.Activate(); Wait-Look 60; [void](Get-Did); $began.Restart() }
            [TestWindows]::Key($handle, 32, $true, $true)
            if (Get-Did) { $told = $began.ElapsedMilliseconds }
            if (-not $case[0] -and $time -gt 2400) { break }
        }
        [TestWindows]::Key($handle, 32, $false, $false)
        Wait-Look 40
        if ($told) { $told -ge 1900 } else { "never" }
    }
    Assert-Same "Only a press that began in the panel counts, its time begins again with the focus, and it works during the question, too" "never True True" ($holds -join " ")

    # Enter held down answers nothing.
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost")
    [void](Find-Control $Layer "ask:repair").Focus()
    [void](Get-Did)
    [TestWindows]::Key($handle, 13, $true, $false)
    foreach ($time in 1..3) { Wait-Look 25; [TestWindows]::Key($handle, 13, $true, $true) }
    [TestWindows]::Key($handle, 13, $false, $false)
    Wait-Look 40
    Assert-Same "Enter held down presses once" "ask:repair" (Get-Did)
}

# The mouse
function Test-PanelMouse {
    param([hashtable]$Layer)

    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr")
    $Layer.Window.UpdateLayout()
    [void](Get-Did)
    $said = foreach ($do in "row:cable", "guard", "row:hdr", "settings", "more") { Send-Click $Layer (Find-Control $Layer $do); Get-Did; Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr") }
    Assert-Same "A click on a row, a switch and a link" "row:cable guard row:hdr settings more" ($said -join " ")
    $said = foreach ($place in @(-0.05, 0.5), @(0.5, -0.02), @(0.3, 0.02)) { Send-Click $Layer $Layer.Parts.Sheet $place[0] $place[1]; "$(Get-Did)." }
    Assert-Same "A click beside the panel, where only its shadow is, closes it; one on the panel does not" "away. away. ." ($said -join " ")
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost last=one res=reboot tried=replug")
    $Layer.Window.UpdateLayout()
    foreach ($item in $Layer.Rows[3].Items) { if ($item.Kind -in "text", "go") { Send-Click $Layer $item.Element 0.1 0.2 } }
    Assert-Same "Nor does a click on its texts" "" (Get-Did)
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr")

    # By how much a brightness key changes the external display
    Update-StudioDisplayPanel -Model (New-PanelModel "row=keys")
    $Layer.Window.UpdateLayout()
    $steps = 1, 2, 5, 10 | ForEach-Object { Find-Control $Layer "step:$_" }
    $marks = { @($steps | ForEach-Object { if ($_.IsChecked) { "[$($_.Content)]" } else { $_.Content } }) -join " " }
    $first = & $marks
    $said = foreach ($at in 2, 3) { Send-Click $Layer $steps[$at]; "$(Get-Did)." }
    Update-StudioDisplayPanel -Model (New-PanelModel "row=keys keyStep=10")
    $edge = $steps[3].TranslatePoint([Windows.Point]::new($steps[3].ActualWidth, 0), $Layer.Rows[4].Parts.Body).X
    $right = (Find-Control $Layer "keys").TranslatePoint([Windows.Point]::new((Find-Control $Layer "keys").ActualWidth, 0), $Layer.Rows[4].Parts.Body).X
    Assert-Same "A click chooses how much a brightness key does, once, and the sentence above says it" "1% 2% [5%] 10% | . step:10. | 1% 2% 5% [10%] | True True | True" `
        "$first | $said | $(& $marks) | $([object]::ReferenceEquals($steps[0], (Find-Control $Layer 'step:1'))) $([Math]::Abs($edge - $right) -lt 0.6) | $((New-PanelModel 'row=keys keyStep=10').rows[4].parts[0].text.Contains('10%'))"
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr")

    # The second half of a double click finds another button where the first one was.
    Send-Click $Layer (Find-Control $Layer "settings")
    $said = foreach ($click in @("guard", 200), @("settings", 200), @("guard", 900)) { Send-Click $Layer (Find-Control $Layer $click[0]) -After $click[1]; "$(Get-Did)," }
    Send-Click $Layer $Layer.Parts.Sheet 0.3 0.02
    Send-Click $Layer (Find-Control $Layer "guard") -After 200
    Assert-Same "A second click right after the first only counts on the same button, or if the first one met none" "settings, settings, guard, guard" "$($said -join ' ') $(Get-Did)"

    # The handle does not jump when it is taken, the rail brings it to the mouse, and Esc takes it back.
    $external = $Layer.External
    $at = { param($Percent) 8 + $Percent / 100 * 220 }
    Start-LookLevelDrag $external (& $at 63)
    $taken = Get-Did
    Set-LookLevelByUser $external ((Get-LookLevelAt $external (& $at 83)) + $external.Offset)
    $moved = Get-Did
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr") # the level that was read last does not disturb the drag
    $kept = $external.Percent
    Stop-LookLevelDrag $external "end"
    Assert-Same "The external slider is dragged" "|bright:external=82|82|bright:external:end" "$taken|$moved|$kept|$(Get-Did)"
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr")
    Start-LookLevelDrag $external (& $at 20)
    Send-Key $Layer Esc
    Assert-Same "A click on the rail brings it there, and Esc takes a drag back" "bright:external=20 bright:external:cancel=62 62" "$(Get-Did) $($external.Percent)"
    Start-LookLevelDrag $external (& $at 40)
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr hdr=off noHdr=yes")
    Assert-Same "A drag is over when the slider becomes that of the other kind of brightness" "bright:external=40 bright:external:cancel False" "$(Get-Did) $($external.Drag)"
    Start-LookLevelDrag $external (& $at 30)
    Hide-StudioDisplayPanel
    Assert-Same "A drag is over when the panel closes" "bright:external=30 bright:external:end" (Get-Did)
    Show-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both row=hdr")
    Start-LookLevelDrag $Layer.Internal 20
    Stop-LookLevelDrag $Layer.Internal "end"
    Assert-Same "The slider of the built-in panel only moves that one" "bright:internal=7 bright:internal:end 62" "$(Get-Did) $($external.Percent)"

    $turnWheel = {
        param([hashtable]$Level, [int]$Delta, [int]$At)
        $wheel = [Windows.Input.MouseWheelEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice, $At, $Delta)
        $wheel.RoutedEvent = [Windows.Input.Mouse]::PreviewMouseWheelEvent
        $Level.Slider.RaiseEvent($wheel)
    }
    # Each turn: how many events, how much in each of them, and how long after the one before
    $time = 100000
    $said = foreach ($turns in "12x10", "11x10 1x10", "1x120 1x-120", "1x240", "1x100 1x40 1x100", "1x110 1x-110 1x-10", "1x110 1x10@1500", "3x30@300 1x30@300") {
        Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both")
        $time += 10000
        $steps = foreach ($turn in $turns.Split(" ")) {
            $times, $delta, $pause = $turn -split "[x@]"
            foreach ($one in 1..$times) {
                $time += if ($pause) { [int]$pause } else { 10 }
                & $turnWheel $external $delta $time
            }
            "$($external.Percent)"
        }
        $steps -join ">"
    }
    Assert-Same "Small movements of a touchpad add up to the notch of a wheel, which is 5 %" "67 62>67 67>62 72 62>67>72 62>62>57 62>62 62>67" ($said -join " ")
    Update-StudioDisplayPanel -Model (New-PanelModel "both=yes only=both")
    [void](Get-Did)
    foreach ($level in $external, $Layer.Internal) { & $turnWheel $level 60 300000 }
    Assert-Same "Each slider adds up its own" " 62 70" "$(Get-Did) $($external.Percent) $($Layer.Internal.Percent)"
    Update-StudioDisplayPanel -Model (New-PanelModel)
    & $turnWheel $Layer.Internal 240 400000
    ([Windows.Automation.Provider.IValueProvider](Get-Peer $Layer.Internal.Slider)).SetValue("40")
    Assert-Same "The slider of a panel that is dark stays away" " Collapsed 70" "$(Get-Did) $($Layer.Internal.Slider.Visibility) $($Layer.Internal.Percent)"
}

# Movements end where a panel without them stands from the beginning.
function Test-PanelMotion {
    param([hashtable]$Layer)

    $wrong = @()
    foreach ($case in @("", "hdr=lost last=one res=replug"), @("hdr=lost last=one res=replug", "hdr=lost run=one"), @("hdr=lost run=one", ""), @("row=hdr", "ask=quit"), @("ask=quit", "cable=out"), @("cable=out", "row=keys")) {
        Set-Still $true
        Update-StudioDisplayPanel -Model (New-PanelModel $case[0])
        Set-Still $false
        Update-StudioDisplayPanel -Model (New-PanelModel $case[1])
        $running = [Windows.Media.VisualTreeHelper]::GetChildrenCount($Layer.Parts.Rows)
        Wait-Look 1000
        $Layer.Window.UpdateLayout()
        $moved = [TestLook]::Picture($Layer.Parts.Sheet)
        Set-Still $true
        Update-StudioDisplayPanel -Model (New-PanelModel "blind=yes")
        Update-StudioDisplayPanel -Model (New-PanelModel $case[1])
        $Layer.Window.UpdateLayout()
        $differ = [TestLook]::Differ($moved, [TestLook]::Picture($Layer.Parts.Sheet))
        if ($differ) { $wrong += "[$($case[0])] to [$($case[1])]: $differ" }
    }
    Assert-None "Every movement ends in the same picture as without it" 6 $wrong
    Test-Rest $Layer $drawPanel ${function:New-PanelModel} "the panel"

    Hide-StudioDisplayPanel
    Set-Still $false
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Hide-StudioDisplayPanel
    [void](Get-Did)
    Send-Key $Layer Enter, Esc
    $quiet = Get-Did
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Wait-Look 400
    Assert-Same "A panel on its way out takes no keys, and one that is called back stays" " True True 1" "$quiet $(Test-StudioDisplayPanelShown) $($Layer.Window.IsVisible) $($Layer.Stage.Opacity)"
    Hide-StudioDisplayPanel
    Wait-Look 500
    Assert-That "After closing, its window is gone" (-not $Layer.Window.IsVisible)
    Test-Passing $Layer { Show-StudioDisplayPanel -Model (New-PanelModel) } { Hide-StudioDisplayPanel } "The panel"
    $curves = foreach ($curve in [StudioDisplayLook.Motion]::Open, [StudioDisplayLook.Motion]::Leave) { [int](100 * $curve.GetSplineProgress(0.1)); [int](100 * $curve.GetSplineProgress(0.5)) }
    Assert-That "No window is half there or half gone after a tenth of its time" ($curves[0] -lt 20 -and $curves[1] -gt 50 -and $curves[2] -lt 10 -and $curves[3] -in 35..65) "$curves %"
    Set-Still $true
    Show-StudioDisplayPanel -Model (New-PanelModel)
}

# Colours, and what a computer without a built-in panel shows
function Test-PanelLook {
    param([hashtable]$Layer)

    $parts = $Layer.Parts
    $color = { param($Brush) "$($Brush.Color)" }
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost")
    $light = "$(& $color $parts.Sheet.Background) $(& $color $parts.Band.Background)"
    Set-StudioDisplayTheme -Dark $true
    $dark = "$(& $color $parts.Sheet.Background) $(& $color $parts.Band.Background)"
    Update-StudioDisplayPanel -Model (New-PanelModel)
    $dark += " $(& $color $parts.Band.Background)"
    Set-StudioDisplayTheme -HighContrast $true
    $contrast = (& $color $parts.Sheet.Background) -eq "$([Windows.SystemColors]::WindowColor)" -and $parts.Shadow.Children.Count -eq 0
    Set-StudioDisplayTheme
    Assert-Same "Light, dark and high contrast change an open panel" "#FFF8F7F5 #FFF4A000, #FF001122 #FFF4A000 #FF000000, True" "$light, $dark, $contrast"
    Set-Still $false
    Update-StudioDisplayPanel -Model (New-PanelModel "hdr=lost pic=low")
    Wait-Look 60
    Update-StudioDisplayPanel -Model (New-PanelModel "pic=mode")
    $first = $parts.Word.Children[0].Children[0].Tag.Block
    Assert-Same "The same word in another tone gets the colour of that tone" "#FF001122 $($Layer.Window.FindResource('Band.calm.Text').Color)" "$(& $color $first.Foreground) $(& $color $parts.Band.GetValue([Windows.Documents.TextElement]::ForegroundProperty))"
    Set-Still $true
    Update-StudioDisplayPanel -Model (New-PanelModel)
    $Layer.Window.UpdateLayout()
    $model = New-PanelModel
    $model.inner.exists = $false
    $before = $parts.Sheet.ActualHeight
    Update-StudioDisplayPanel -Model $model
    $Layer.Window.UpdateLayout()
    Assert-Same "Without a built-in panel its part is not there" "62" ($before - $parts.Sheet.ActualHeight)
    Wait-Look 700 # what was still leaving is gone
    $all = @("zh-CN", "en") + $others
    $wrong = foreach ($language in $all) {
        foreach ($changes in "", "calm=yes hdr=lost pic=low", "hdr=off lum=no noHdr=yes", "hdr=off lum=no noHdr=yes busy=lum") {
            $model = New-PanelModel $changes $language
            $model.inner.exists = $false
            Update-StudioDisplayPanel -Model $model
            $Layer.Window.UpdateLayout()
            foreach ($cut in [TestLook]::Cut($parts.Sheet)) { "[$changes $language] $cut" }
        }
    }
    Assert-None "It is lower then, but the word on its band keeps clear of the name below" ($all.Count * 4) $wrong
    $model = New-PanelModel "both=yes only=both"
    $model.bright.bad = $model.inner.bad = $true
    Update-StudioDisplayPanel -Model $model
    $words = Get-PanelWords @{ lang = "zh-CN" }
    Assert-Same "A level that could not be set is said next to its slider" "$($words.hud.bad) $($words.hud.bad)" "$($parts.Note.Inlines.FirstInline.Text -replace "[\u200B\u2060]") $($parts.InternalNote.Text)"

    $lines = foreach ($case in "A few short words.", "It ends with a characteristic.", "One.", "\u518D\u201C\u4FEE\u201D\u70B9\u201C\u4FEE\u590D\u201D\u3002", "HDR\uC740 \uB2E4\uC2DC \uBCF5\uAD6C.") {
        (Get-LookProse ([regex]::Unescape($case))) -replace "\u00A0", "_" -replace "\u2060", "+" -replace "\u200B", "/" -replace "[^\x00-\x7F]", "x"
    }
    Assert-Same "The last words of a text stay together, Chinese can break before a quotation mark, and Korean words stay whole" "A few short_words.|It ends with a characteristic.|One.|x/xxx/x/xx+xxx|HDR+x x+x_x+x+." ($lines -join "|")
    Assert-Same "In the long lines of the repair window a longer word is not left alone either" "It ends with a_characteristic." ((Get-LookProse "It ends with a characteristic." -Large) -replace "\u00A0", "_")

    # Windows' text size makes all of it larger, but never higher than the screen.
    Hide-StudioDisplayPanel
    $wrong = @()
    foreach ($size in 1.25, 2.25) {
        $studioDisplayTheme.TextScale = $size
        Show-StudioDisplayPanel -Model (New-PanelModel "hdr=lost last=one res=replug" "en")
        $Layer.Window.UpdateLayout()
        $edges = [StudioDisplayLook.Native]::Where($Layer.Window)
        $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $most = [Math]::Min($size, ($work.Height / $Layer.Scale - 24) / (Get-PanelHighest $Layer))
        if ([Math]::Abs($Layer.Zoom - $most) -gt 0.001 -or $edges.Bottom -ne $work.Bottom -or $edges.Bottom - $edges.Top -gt $work.Height + 60 * $most * $Layer.Scale) { $wrong += "$size gives $($Layer.Zoom), $($edges.Top) to $($edges.Bottom)" }
        foreach ($cut in [TestLook]::Cut($parts.Sheet)) { $wrong += "[$size] $cut" }
        Hide-StudioDisplayPanel
    }
    $studioDisplayTheme.TextScale = 0
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Assert-None "A larger text size makes the panel larger, as far as the screen allows" 2 $wrong

    # A laptop's own panel is often as small as 1280 x 800 units, of which the taskbar takes 48.
    $screens = ${function:Get-LookScreen}
    $low = { $screen = & $screens; $screen.Work = New-Object Drawing.Rectangle $screen.Work.Left, $screen.Work.Top, ([int](1280 * $screen.Scale)), ([int](752 * $screen.Scale)); $screen }
    Set-Item "function:script:Get-LookScreen" $low
    $zooms = foreach ($language in $others + @("en", "zh-CN")) {
        foreach ($case in "", "hdr=lost last=one lum=no res=reboot tried=replug", "hdr=lost last=one lum=no res=replug") {
            Hide-StudioDisplayPanel
            Show-StudioDisplayPanel -Model (New-PanelModel $case $language)
            $Layer.Window.UpdateLayout()
            $top = ($parts.Sheet.PointToScreen([Windows.Point]::new(0, 0)).Y - $work.Top) / $Layer.Scale
            if (($language -eq "zh-CN" -and $Layer.Zoom -ne 1) -or $Layer.Zoom -lt 0.95 -or $top -lt 11) { "[$case $language] $($Layer.Zoom), $top from the top" }
        }
    }
    Set-Item "function:script:Get-LookScreen" $screens
    Hide-StudioDisplayPanel
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Assert-None "On the panel of a small laptop, too, all of it is there, and in Chinese in its full size" (3 * (2 + $others.Count)) $zooms
    Hide-StudioDisplayPanel
    Assert-That "A closed panel leaves no timer behind" (-not $Layer.Hold.IsEnabled)
    Show-StudioDisplayPanel -Model (New-PanelModel)

    $faces = Get-LookFaces -Folder "$env:TEMP\no such folder"
    Assert-Same "Without its own fonts it takes those of Windows" "Sitka Text Courier New 0" "$($faces.Text[0]) $($faces.Mono[0]) $($faces.Own.Count)"
    $folder = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplay, Fonts " + [Guid]::NewGuid().ToString("N"))
    [void][IO.Directory]::CreateDirectory($folder)
    try {
        foreach ($name in "EBGaramond-Regular", "EBGaramond-SemiBold", "CourierPrime-Regular", "NotoSerifKR-Regular", "NotoSerifKR-SemiBold") { [IO.File]::WriteAllText("$folder\$name.ttf", "") }
        $faces = Get-LookFaces -Folder $folder
        $wanted = "EBGaramond-Regular.ttf#EB Garamond EBGaramond-SemiBold.ttf#EB Garamond SemiBold CourierPrime-Regular.ttf#Courier Prime NotoSerifKR-Regular.ttf#Noto Serif KR NotoSerifKR-SemiBold.ttf#Noto Serif KR SemiBold"
        $is = @($faces.Text[0], $faces.Word[0], $faces.Mono[0]) + $faces.Own.ko
        Assert-Same "As soon as its fonts are there, it takes them by file" "5 $wanted" "$(@($is -like 'file:///*%2C%20*').Count) $($is -replace '^file:.*/')"
        [IO.File]::Delete("$folder\NotoSerifKR-SemiBold.ttf")
        Assert-Same "One weight of the Korean font alone is not used" 0 (Get-LookFaces -Folder $folder).Own.Count
    }
    finally { foreach ($try in 1..20) { try { [IO.Directory]::Delete($folder, $true); break } catch { [Threading.Thread]::Sleep(250) } } } # A virus scanner, or a program that has just ended, can hold a file for a moment.
}

# --- the menu

function Test-Menu {
    Initialize-StudioDisplayMenu -Invoke $invoke
    $layer = $studioDisplayMenuView
    $pages = { param([string]$Changes, [string]$Language = "zh-CN") Get-StudioDisplayPanelMenuModel -State (New-State $Changes $Language) }
    $wrong = @()
    $all = @("zh-CN", "en") + $others
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    foreach ($language in $all) {
        $words = Get-PanelWords @{ lang = $language }
        $wide = if ($words.wide) { "264 200" } else { "236 176" }
        foreach ($changes in "menu=1", "menu=2", "menu=1 perm=no", "menu=1 hdr=lost run=one leave=yes", "menu=1 cable=out", "menu=2 hdr=lost last=one res=replug") {
            if (Test-StudioDisplayMenuShown) { Update-StudioDisplayMenu -Model (& $pages $changes $language) -Language $language } else { Show-StudioDisplayMenu -Model (& $pages $changes $language) -Language $language }
            $layer.Window.UpdateLayout()
            foreach ($page in "First", "Second") { if ($layer.Parts[$page].IsVisible) { foreach ($cut in [TestLook]::Cut($layer.Parts["${page}Page"].Parent)) { $wrong += "[$changes $language] $cut" } } }
        }
        # Both pages, beside each other and with all of their shadow, are in the window.
        $first, $second = $layer.Pages[0].Panel.Parent, $layer.Pages[1].Panel.Parent
        $corner = $second.TranslatePoint([Windows.Point]::new(0, 0), $layer.Window)
        $gap = $first.TranslatePoint([Windows.Point]::new(0, 0), $second).X - $second.ActualWidth
        $edge = [Math]::Round(($work.Right - $first.PointToScreen([Windows.Point]::new($first.ActualWidth, 0)).X) / $layer.Scale)
        if ("$($first.ActualWidth) $($second.ActualWidth)" -ne $wide -or $corner.X -ne 60 -or $corner.Y -lt 60 -or $gap -ne -1 -or $edge -ne 12) { $wrong += "[$language] $($first.ActualWidth) and $($second.ActualWidth) wide, at $corner, $gap between them, $edge from the edge" }
    }
    Assert-None "The menu shows every text whole" ($all.Count * 6) $wrong
    $letters = @{ ja = "Noto Serif JP"; ko = "Noto Serif KR"; "zh-CN" = "Noto Serif SC"; "zh-Hant" = "Noto Serif TC" }
    $wrong = foreach ($entry in $layer.Pages[1].Entries) {
        if ($entry.Uid -notmatch "^lang:(.+)$") { continue }
        $tag = $Matches[1]
        $is = Get-LetterFont $layer -Family $entry.Template.FindName("Label", $entry).FontFamily
        if (($letters[$tag] -and $is -ne $letters[$tag]) -or $entry.Language.IetfLanguageTag -ne $tag) { "$tag has $is and is read as $($entry.Language.IetfLanguageTag)" }
    }
    Assert-None "The name of each language is written in its own letters, and read out in it" $all.Count $wrong
    Hide-StudioDisplayMenu
    Wait-Look 50
    Show-StudioDisplayMenu -Model (& $pages "menu=1 cable=out") -Language "zh-CN"
    Wait-Look 60
    [void](Get-Did)
    $order = @(Get-LookFocus $layer) + @(foreach ($key in "Down", "Down", "Up", "Up", "Up", "Home", "End") { Send-Key $layer $key; Get-LookFocus $layer })
    Assert-Same "The arrows pass over what cannot be used and go round" "panel:open auto keys auto panel:open ask:quit panel:open ask:quit" ($order -join " ")
    Send-Key $layer Up, Right, Left, Enter, Esc
    Assert-Same "Right opens the second page, Enter presses, Esc closes" "menu:more menu:more esc" (Get-Did)
    Update-StudioDisplayMenu -Model (& $pages "menu=2") -Language "zh-CN"
    $first = Get-LookFocus $layer
    Send-Key $layer Down, Left
    $said = Get-Did
    Update-StudioDisplayMenu -Model (& $pages "menu=1") -Language "zh-CN"
    Assert-Same "The second page takes the focus, Left goes back to where it was opened" "log menu:back menu:more" "$first $said $(Get-LookFocus $layer)"

    $auto = @($layer.Pages[0].Entries | Where-Object { $_.Uid -eq "auto" })[0]
    [void]$auto.Focus()
    Send-Click $layer $auto
    $said = Get-Did
    $peer = Get-Peer $auto
    $on = "$($auto.Mark)$(([Windows.Automation.Provider.IToggleProvider]$peer.GetPattern('Toggle')).ToggleState)"
    Update-StudioDisplayMenu -Model (& $pages "menu=1 auto=no") -Language "zh-CN"
    Assert-Same "A check mark changes in its place" "auto $([char]0x2713)On Off auto MenuItem" "$said $on $($auto.Mark)$(([Windows.Automation.Provider.IToggleProvider]$peer.GetPattern('Toggle')).ToggleState) $(Get-LookFocus $layer) $($peer.GetAutomationControlType())"
    Update-StudioDisplayMenu -Model (& $pages "menu=1 busy=boot") -Language "zh-CN"
    $repair = @($layer.Pages[0].Entries | Where-Object { $_.Uid -eq "ask:repair" })[0]
    Send-Click $layer $repair
    $back = $repair.Template.FindName("Back", $repair)
    [void]$auto.Focus()
    $clear = "$($back.Background)"
    [void]$repair.Focus()
    Assert-Same "What cannot be used now reports nothing and says so, and shows when the focus is on it" " False #00FFFFFF $($layer.Window.FindResource('Soft').Color)" "$(Get-Did) $((Get-Peer $repair).IsEnabled()) $clear $($back.Background)"
    Update-StudioDisplayMenu -Model (& $pages "menu=2") -Language "zh-CN"
    [void]@($layer.Pages[1].Entries | Where-Object { $_.Uid -eq "lang:en" })[0].Focus()
    Update-StudioDisplayMenu -Model (& $pages "menu=2" "en") -Language "en"
    $layer.Window.UpdateLayout()
    Assert-Same "Another language keeps the menu open and the focus where it was" "lang:en $((Get-PanelWords @{ lang = 'en' }).menu.open)" "$(Get-LookFocus $layer) $($layer.Pages[0].Entries[0].Content)"
    Send-Click $layer $layer.Pages[0].Panel 0.5 -0.06
    $away = Get-Did

    # The panel opens in place of the menu: that is not a click outside.
    Show-StudioDisplayPanel -Model (New-PanelModel)
    Hide-StudioDisplayMenu
    Wait-Look 80
    Assert-Same "A click outside closes the menu; the panel that takes its place does not count" "away " "$away $(Get-Did)"

    # A double click on "Repair" in the menu: the second half meets the panel.
    Show-StudioDisplayMenu -Model (& $pages "menu=1") -Language "zh-CN"
    $layer.Window.UpdateLayout()
    Send-Click $layer @($layer.Pages[0].Entries | Where-Object { $_.Uid -eq "ask:repair" })[0]
    $said = Get-Did
    Hide-StudioDisplayMenu
    Update-StudioDisplayPanel -Model (New-PanelModel "ask=repair")
    $studioDisplayPanelView.Window.UpdateLayout()
    Send-Click $studioDisplayPanelView (Find-Control $studioDisplayPanelView "bright:external") -After 300
    Assert-Same "The second half of a double click in the menu does nothing in the panel" "ask:repair  62" "$said $(Get-Did) $($studioDisplayPanelView.External.Percent)"
    Hide-StudioDisplayPanel

    Test-Passing $layer { Show-StudioDisplayMenu -Model (& $pages "menu=1") -Language "zh-CN" } { Hide-StudioDisplayMenu } "The menu"
    Assert-Timed "The second page also closes in steps, and can be opened again meanwhile" "Visible Visible Visible Collapsed" {
        Show-StudioDisplayMenu -Model (& $pages "menu=2") -Language "zh-CN"
        Set-Still $false
        foreach ($changes in "menu=1", "menu=2", "menu=1") {
            # The second time, it is opened again while it still closes.
            Update-StudioDisplayMenu -Model (& $pages $changes) -Language "zh-CN"
            Wait-Look 50
            $layer.Parts.Second.Visibility
        }
        Wait-Look 400
        $layer.Parts.Second.Visibility
        Set-Still $true
    }
    Hide-StudioDisplayMenu
}

# --- the hint for a brightness key

function Test-Hint {
    $box = New-TestBox
    $words = Get-PanelWords @{ lang = "zh-CN" }
    $hint = { param([int]$To, [string]$Language = "zh-CN") $model = Get-StudioDisplayPanelHintModel -State (New-State "" $Language) -To $To; if ($To -ge 0) { $model.label = (Get-PanelWords @{ lang = $Language }).bright.sdr }; $model }
    Show-StudioDisplayHint -Model (& $hint 65)
    $layer = $studioDisplayHintView
    Wait-Look 60
    $style = [TestWindows]::GetLong((Get-Handle $layer), -20).ToInt64()
    Assert-Same "The hint takes no focus, clicks pass through it, and it is on top" "True False True True" "$($box.Content.IsKeyboardFocused) $($layer.Window.IsActive) $(($style -band 0x080000A0) -eq 0x080000A0) $($layer.Window.Topmost)"
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $scale = [StudioDisplayLook.Native]::ScaleAt($work.Left + 5, $work.Top + 5)
    $spot = $layer.Parts.Sheet.PointToScreen([Windows.Point]::new($layer.Parts.Sheet.ActualWidth / 2, $layer.Parts.Sheet.ActualHeight))
    Assert-That "It stands in the middle, 74 above the lower edge" ([Math]::Abs($spot.X - $work.Left - $work.Width / 2) -le 1 -and [Math]::Abs($work.Bottom - $spot.Y - 74 * $scale) -le 1) "$spot"
    $wrong = @()
    $all = $others + @("en", "zh-CN")
    foreach ($language in $all) { foreach ($to in 0, 65, 100, -1) { Show-StudioDisplayHint -Model (& $hint $to $language); $layer.Window.UpdateLayout(); foreach ($cut in [TestLook]::Cut($layer.Parts.Sheet)) { $wrong += "[$to $language] $cut" } } }
    Assert-None "It shows every text whole" ($all.Count * 4) $wrong
    Assert-Same "A level that was not set is a dash and a sentence" "$([char]0x2014) $($words.hud.bad) Collapsed" "$($layer.Parts.ExternalNumber.Text) $($layer.Parts.ExternalKind.Text) $($layer.Level.Slider.Visibility)"
    $wanted = " $((& $hint 80).say) True False"
    foreach ($try in 1..3) {
        # On a busy computer a pause can be longer than it should.
        $layer.Parts.Say.Text = ""
        foreach ($to in 70, 75, 80) { Show-StudioDisplayHint -Model (& $hint $to); Wait-Look 60 }
        $quiet = $layer.Parts.Say.Text
        Wait-Look 650
        $said = $layer.Parts.Say.Text
        Wait-Look 700
        $still = Test-StudioDisplayHintShown
        Wait-Look 450
        $is = "$quiet $said $still $(Test-StudioDisplayHintShown)"
        if ($is -ceq $wanted) { break }
    }
    Assert-Same "It is read out when the key is let go, and leaves 1.5 s after the last one" $wanted $is
    # The key is held at the end of the scale: it pushes again and again, always from the same place.
    Set-Still $false
    $ends = foreach ($to in 100, 0) {
        Show-StudioDisplayHint -Model (& $hint $to)
        Wait-Look 400
        $slide = [StudioDisplayLook.Motion]::Shift($layer.Level.Slider.Template.FindName("Handle", $layer.Level.Slider))
        $rest = $slide.X
        $far = 0.0
        foreach ($time in 1..12) { Show-StudioDisplayHint -Model (& $hint $to); Wait-Look 40; $far = [Math]::Max($far, [Math]::Abs($slide.X - $rest)) }
        Wait-Look 400
        "$($far -gt 1 -and $far -lt 5.5) $([Math]::Round($slide.X - $rest, 2))"
    }
    Set-Still $true
    Assert-Same "Held at an end, the handle pushes there and comes back" "True 0 True 0" ($ends -join " ")
    Show-StudioDisplayHint -Model (& $hint 50)
    Hide-StudioDisplayHint -Now
    Assert-That "It can be taken away at once" (-not $layer.Window.IsVisible -and $box.Content.IsKeyboardFocused)
    Test-Passing $layer { Show-StudioDisplayHint -Model (& $hint 50) } { Hide-StudioDisplayHint -Now } "The hint"
    Test-Passing $layer { Show-StudioDisplayHint -Model (& $hint 50) } { Hide-StudioDisplayHint } "The hint that has had its time"
    Assert-Timed "A key that is pressed while it leaves makes it turn round, and it does not start again" "True True True 1 0 55" {
        Set-Still $false
        Show-StudioDisplayHint -Model (& $hint 50)
        Wait-Look 600
        Hide-StudioDisplayHint
        Wait-Look 120
        $clear = $layer.Stage.Opacity
        Show-StudioDisplayHint -Model (& $hint 55)
        Wait-Look 30
        $clear -lt 1 -and $layer.Stage.Opacity -ge $clear
        $null -eq $layer.Parts.Reveal.Clip
        Wait-Look 500
        "$($layer.Window.IsVisible) $($layer.Stage.Opacity) $([StudioDisplayLook.Motion]::Shift($layer.Parts.Reveal).Y) $($layer.Parts.ExternalNumber.Text)"
        Set-Still $true
    }
    Show-StudioDisplayHint -Model (& $hint 50) # it is still there when the program leaves
    $box.Close()
}

# --- the guide to the icon

function Test-Guide {
    . (Join-Path $SourceRoot "StudioDisplayShell.ps1") # the icon that it shows
    $clicks = foreach ($case in @($true, 120, 30), @($false, 120, 30), @($true, 90, 30), @($true, 120, 70)) { Test-GuideClicked @{ Near = New-Object Drawing.Rectangle 100, 10, 64, 48 } $case[0] (New-Object Drawing.Point $case[1], $case[2]) }
    Assert-Same "Only a press on the place counts as one" "True False False False" "$clicks"
    function Test-GuideClicked { param([hashtable]$Layer) $clicked = $script:guideClicked; $script:guideClicked = $false; $clicked }
    $script:guideClicked = $false
    $script:guideLooks = 0
    $box = New-TestBox
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $scale = [StudioDisplayLook.Native]::ScaleAt($work.Left + $work.Width / 2, $work.Top + $work.Height / 2)
    $place = { param([double]$Middle, [double]$Top = $work.Bottom) New-Object Drawing.Rectangle ([int]($Middle - 16 * $scale)), ([int]$Top), ([int](32 * $scale)), ([int](48 * $scale)) }
    $model = { param([string]$Language = "zh-CN", [bool]$Out) Get-StudioDisplayPanelGuideModel -State (New-State "" $Language) -Out $Out }
    $at = $work.Right - 340 * $scale
    $near = { $script:guidePlace }
    $script:guidePlace = & $place $at
    $shown = Show-StudioDisplayGuide -Model (& $model) -Near $near -Look { $script:guideLooks++ }
    $layer = $studioDisplayGuideView
    Wait-Look 60
    $style = [TestWindows]::GetLong((Get-Handle $layer), -20).ToInt64()
    Assert-Same "The guide takes no focus, is not in Alt+Tab and is on top, and its link can be clicked" "True True False 134217856 True" "$shown $($box.Content.IsKeyboardFocused) $($layer.Window.IsActive) $($style -band 0x080000A0) $($layer.Window.Topmost)"
    Assert-Same "It is read out" (& $model).say $layer.Parts.Say.Text

    # Where the line ends, for every place of the icon: at both ends of the taskbar and in between. The guide follows when the screens
    # or the taskbar have changed.
    $ends = {
        param([double]$Middle)
        $layer.Window.UpdateLayout()
        $parts = $layer.Parts
        $square = $parts.Square.PointToScreen([Windows.Point]::new(7.5, 15))
        $foot = $parts.Leg.PointToScreen([Windows.Point]::new($parts.Leg.ActualWidth, $parts.Leg.ActualHeight))
        $from = $parts.Sheet.PointToScreen([Windows.Point]::new(0, 0))
        $to = $parts.Sheet.PointToScreen([Windows.Point]::new($parts.Sheet.ActualWidth, $parts.Sheet.ActualHeight))
        $corner = $parts.Across.PointToScreen([Windows.Point]::new($parts.Across.ActualWidth, 0)).X - $parts.Drop.PointToScreen([Windows.Point]::new(3, 0)).X
        if ([Math]::Abs($square.X - $Middle) -gt 1.5 * $scale -or [Math]::Abs($foot.Y - $work.Bottom) -gt 1 -or $from.X -lt $work.Left -or $to.X -gt $work.Right -or $foot.X -gt $to.X -or [Math]::Abs($corner) -gt 1) { "$Middle`: square $square, foot $foot, sheet $from to $to, corner $corner" }
        # The setup window stands on the left of it, so it goes as far to the right as the line or the screen allows.
        $straight = [Math]::Abs($Middle - $from.X - 25.5 * $scale) -le 1.5 * $scale
        if (-not $straight -and [Math]::Abs($work.Right - $to.X - 12 * $scale) -gt 1.5 * $scale -and $from.X -gt $work.Left + 1) { "$Middle`: the sheet could stand further to the right than $to" }
    }
    $wrong = foreach ($middle in ($work.Left + 40 * $scale), ($work.Left + 300 * $scale), ($work.Left + $work.Width / 2), $at, ($work.Right - 60 * $scale)) {
        Hide-StudioDisplayGuide -Now
        $script:guidePlace = & $place $middle
        [void](Show-StudioDisplayGuide -Model (& $model) -Near $near)
        & $ends $middle
        $script:guidePlace = & $place ($work.Left + $work.Width - ($middle - $work.Left))
        Move-StudioDisplayGuide
        & $ends ($work.Left + $work.Width - ($middle - $work.Left))
    }
    $script:guidePlace = & $place $at
    Assert-None "Its line always ends above the icon, also when that has moved, and all of it stands on the screen" 10 $wrong

    # The corners of the line, in pixels, for every scale of Windows and wherever the icon is.
    $wrong = @()
    $count = 0
    foreach ($size in 1.0, 1.25, 1.5, 1.75, 2.0, 2.25, 2.5, 3.0) {
        foreach ($step in 0..20) {
            $count++
            $lines = Get-GuideLines (200 + 0.37 * $step) (240 + 0.41 * $step) 52 $size
            $px = @{}
            foreach ($line in $lines.GetEnumerator()) { $px[$line.Key] = @(foreach ($value in $line.Value) { [Math]::Round($value * $size, 6) }) }
            $down, $across, $drop, $square, $leg = $px.Down, $px.Across, $px.Drop, $px.Square, $px.Leg
            $whole = -not @($px.Values | ForEach-Object { $_ } | Where-Object { [Math]::Abs($_ - [Math]::Round($_)) -gt 0.001 })
            $meet = $down[0] -eq $across[0] -and $down[1] + $down[3] -eq $across[1] + $across[3] -and $across[0] + $across[2] -eq $drop[0] + $drop[2] -and $across[1] -eq $drop[1] -and $drop[1] + $drop[3] -eq $square[1]
            $middle = $drop[0] - $square[0] -eq $square[0] + $square[2] - $drop[0] - $drop[2] -and $drop[0] - $leg[0] -eq $leg[0] + $leg[2] - $drop[0] - $drop[2]
            if (-not $whole -or -not $meet -or -not $middle) { $wrong += "[$size $step] whole $whole, meet $meet, middle $middle" }
        }
    }
    Assert-None "At every scale the parts of its line meet on whole pixels, and the square stands in the middle" $count $wrong

    # Other screens: width, height, scale, and whether the guide has room beside the setup window, which stands in the middle. And
    # with the largest letters, all of it still stands on the screen.
    $wrong = & {
        function Get-LookScreen { param($Near) @{ Work = New-Object Drawing.Rectangle 0, 0, $screen[0], ($screen[1] - 48 * $screen[2]); Found = $true; Scale = $screen[2] } }
        foreach ($screen in @(5120, 2880, 2.0, $true), @(1920, 1080, 1.0, $true), @(1920, 1080, 1.25, $true), @(1920, 1080, 1.5, $false), @(1366, 768, 1.0, $false), @(2880, 1800, 2.0, $false), @(1366, 768, 1.5, $false), @(1080, 1920, 1.5, $false)) {
            $size = $screen[2]
            $low = $screen[1] - 48 * $size
            $there = New-Object Drawing.Rectangle ([int]($screen[0] - 354 * $size)), ([int]$low), ([int](32 * $size)), ([int](48 * $size))
            $window = [Drawing.Rectangle]::FromLTRB($screen[0] / 2 - 340 * $size, $low / 2 - 292 * $size, $screen[0] / 2 + 340 * $size, $low / 2 + 292 * $size)
            $room = Test-StudioDisplayGuideRoom $there $window
            if ($room -ne $screen[3]) { "$screen has room: $room" }
            $studioDisplayTheme.TextScale = 2.25
            $most = Get-GuideRoom $there 340 282
            $studioDisplayTheme.TextScale = 0
            if ($most.Floor - 282 * $most.Unit -lt 0 -or $most.Right - 340 * $most.Unit -lt 0 -or $most.Right -gt $screen[0]) { "$screen with large letters: $($most.Right) $($most.Unit)" }
        }
    }
    Assert-None "Where it would cover the setup window, it knows that, and large letters do not push it off a small screen" 8 $wrong

    # The icon that it shows: the same rectangles as in the taskbar, in the colours of the window.
    $colors = foreach ($dark in $false, $true) {
        Set-StudioDisplayTheme -Dark $dark -HighContrast $false
        foreach ($key in "ok", "act", "fail") { Set-GuideIcon $layer $key; "$key $($layer.Parts.Icon.Children.Count) $(($layer.Parts.Icon.Children | ForEach-Object { "$($_.Fill.Color)" } | Select-Object -Unique) -join ' ')" }
    }
    Set-GuideIcon $layer "ok"
    $before = "$($layer.Parts.Icon.Children[0].Fill.Color)"
    Set-StudioDisplayTheme -Dark $false -HighContrast $false
    Assert-Same "It shows the icon in its own colours, and follows when Windows changes from dark to light" ("ok 3 #FF001122, act 6 #FF001122 #FFF4A000, fail 5 #FF001122 #FFFF514D, ok 3 #FFF8F7F5, act 6 #FFF8F7F5 #FFF4A000, fail 5 #FFF8F7F5 #FFFF514D | #FFF8F7F5 #FF001122") "$($colors -join ', ') | $before $($layer.Parts.Icon.Children[0].Fill.Color)"

    $all = $others + @("en", "zh-CN")
    $wrong = foreach ($size in 1.0, 2.25) {
        $studioDisplayTheme.TextScale = $size
        foreach ($language in $all) {
            foreach ($out in $false, $false, $true) { # the same text twice, and then another one
                Hide-StudioDisplayGuide -Now
                [void](Show-StudioDisplayGuide -Model (& $model $language $out) -Near $near)
                $layer.Window.UpdateLayout()
                foreach ($cut in [TestLook]::Cut($layer.Parts.Sheet)) { "[$language $out $size] $cut" }
                $edges = [StudioDisplayLook.Native]::Where($layer.Window)
                $from = $layer.Parts.Sheet.PointToScreen([Windows.Point]::new(0, 0))
                if ($edges.Bottom -ne $work.Bottom -or $from.X -lt $work.Left -or $from.Y -lt $work.Top) { "[$language $out $size] $from, $($edges.Bottom)" }
                if ([Math]::Abs($layer.Parts.Sheet.ActualHeight - $layer.High) -gt 1) { "[$language $out $size] $($layer.Parts.Sheet.ActualHeight) high, but the leg begins at $($layer.High)" }
                $icon = $layer.Parts.Icon.PointToScreen([Windows.Point]::new(0, 24)).Y; $text = $layer.Parts.Text.PointToScreen([Windows.Point]::new(0, 0)).Y
                if ($icon -gt $text) { "[$language $out $size] the icon reaches into the text" }
            }
        }
    }
    $studioDisplayTheme.TextScale = 0
    Assert-None "It shows every text whole, also with large letters, and the leg begins where the sheet ends" ($all.Count * 6) $wrong

    Hide-StudioDisplayGuide -Now
    $none = foreach ($where in $null, (& $place $at $work.Top)) { $script:guidePlace = $where; Show-StudioDisplayGuide -Model (& $model) -Near $near }
    Assert-Same "It does not come when nobody knows where the icon is, or when the taskbar is not below" "False False False" "$none $(Test-StudioDisplayGuideShown)"
    $script:guidePlace = & $place $at

    $show = { [void](Show-StudioDisplayGuide -Model (& $model) -Near $near -Look { $script:guideLooks++ }) }
    Test-Passing $layer $show { Hide-StudioDisplayGuide } "The guide"
    & $show
    $link = $layer.Parts.Acts.Children[0]
    Assert-Same "Its link does not take the focus" "False True" "$($link.Focus()) $($box.Content.IsKeyboardFocused)"
    $link.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent, $link))
    $closed = "$($link.Content.Text) $(Test-StudioDisplayGuideShown)"
    $script:guideClicked = $true # before it comes
    & $show
    Wait-Look 250
    $closed += " $(Test-StudioDisplayGuideShown)"
    $script:guideClicked = $true
    Wait-Look 250
    Assert-Same "Its link closes it, and so does a click on the place that it points at, but no earlier one" "$((& $model).act) False True False" "$closed $(Test-StudioDisplayGuideShown)"
    Assert-Timed "The square at the end of its line knocks three times and rests in between" "3 True" {
        Set-Still $false
        & $show
        $size = [StudioDisplayLook.Motion]::Size($layer.Parts.Square)
        $knocks = $large = $looks = 0
        $was = 1.0
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while ($watch.ElapsedMilliseconds -lt 3800) {
            Wait-Look 15
            $now = $size.ScaleX
            if ($now -gt $was + 0.1) { $knocks++ }
            if ($now -gt 1.05) { $large++ }
            $looks++
            $was = $now
        }
        Hide-StudioDisplayGuide -Now
        Set-Still $true
        "$knocks $($large -lt 0.4 * $looks)"
    }
    Assert-Timed "It leaves by itself when its time is over. Until then the tray is called several times a second" "True False True" {
        $layer.Limit = 0.6
        $script:guideLooks = 0
        & $show
        Wait-Look 400
        "$(Test-StudioDisplayGuideShown)"
        $looks = $script:guideLooks
        Wait-Look 500
        "$(Test-StudioDisplayGuideShown) $($looks -ge 2)"
        $layer.Limit = 60.0
    }
    # The setup window does this while it waits for the panel, and may do so more than once.
    $asks = foreach ($raises in $false, $false, $true, $true) { [StudioDisplayLook.Native]::Raises($box, $raises); [TestWindows]::Clicked((New-Object Windows.Interop.WindowInteropHelper $box).Handle) }
    Assert-Same "A window can be kept from coming to the front when it is clicked" "3 3 1 1" "$asks"
    $after = foreach ($where in (& $place ($at - 200 * $scale)), (& $place $at $work.Top)) {
        & $show
        $was = [StudioDisplayLook.Native]::Where($layer.Window).Left
        $script:guidePlace = $where
        [TestWindows]::Screens((Get-Handle $layer))
        Wait-Look 900
        "$(Test-StudioDisplayGuideShown) $([Math]::Round(([StudioDisplayLook.Native]::Where($layer.Window).Left - $was) / $scale))"
    }
    Assert-Same "When the screens change, it follows the icon, or goes when the taskbar is no longer below" "True -200, False 0 True" "$($after -join ', ') $($box.Content.IsKeyboardFocused)"
    $box.Close()
}

# --- the repair window

function Test-WindowDrawn {
    Initialize-StudioDisplayRepairWindow -Invoke $invoke
    $layer = $studioDisplayRepairView
    $parts = $layer.Parts
    Set-Still $true
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one")
    Wait-Look 100
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $middle = $parts.Sheet.PointToScreen([Windows.Point]::new($parts.Sheet.ActualWidth / 2, $parts.Sheet.ActualHeight / 2))
    Assert-That "The repair window opens in the middle of the screen, on no button" ([Math]::Abs($middle.X - $work.Left - $work.Width / 2) -le 2 -and [Math]::Abs($middle.Y - $work.Top - $work.Height / 2) -le 2 -and (Get-LookFocus $layer) -eq "sheet") "$middle, $(Get-LookFocus $layer)"
    Assert-Same "It is a window of its own in the taskbar" "True False $($layer.Model.label)" "$($layer.Window.ShowInTaskbar) $($layer.Window.Topmost) $($layer.Window.Title)"

    foreach ($language in "zh-CN", "en") {
        Assert-Situations "The repair window ($language)" (Test-Situations $layer ${function:New-WindowModel} $drawWindow $windowStops $language $true) $true
    }
    foreach ($size in 1.0, 1.25, 1.5) {
        foreach ($language in $(if ($size -eq 1.0) { "zh-CN", "en" } else { "en" })) { Assert-Situations "At $($size * 100) %, the repair window ($language)" (Test-Situations $layer ${function:New-WindowModel} $drawWindow $windowStops $language $false $size) $false }
        if ($size -eq 1.0) { Assert-Same "At 100 %, only the large letters on the band are drawn between the pixels" "Ideal Ideal Display" (@($parts.Word.Children[0].Children[0].Tag.Block, $parts.PercentUnit, $layer.Rows[0].Parts.Label | ForEach-Object { [Windows.Media.TextOptions]::GetTextFormattingMode($_) }) -join " ") }
    }
    Hide-StudioDisplayRepairWindow
}

function Test-WindowSpoken {
    Initialize-StudioDisplayRepairWindow -Invoke $invoke
    $layer = $studioDisplayRepairView
    $parts = $layer.Parts
    $sheet = $parts.Sheet
    Set-Still $true
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    Wait-Look 100
    $layer.Window.UpdateLayout()
    $fresh = [TestLook]::Picture($sheet)

    # The language changes while the window is open: it stays where it is, and only its right edge moves.
    $before = [StudioDisplayLook.Native]::Where($layer.Window)
    $wrong = foreach ($language in $others) {
        $words = Get-PanelWords @{ lang = $language }
        Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one" $language)
        $unit = $parts.PercentUnit.Text
        Update-StudioDisplayRepairWindow -Model (New-WindowModel "last=one" $language)
        $layer.Window.UpdateLayout()
        $edges = [StudioDisplayLook.Native]::Where($layer.Window)
        $end = $sheet.ActualWidth - $parts.Turn.TranslatePoint([Windows.Point]::new($parts.Turn.ActualWidth, 0), $sheet).X
        $wide = if ($words.wide) { 704 } else { 680 }
        $is = "$($sheet.ActualWidth), $end, $($edges.Left), $($edges.Right - $edges.Left), $unit"
        $wanted = "$wide, 41, $($before.Left), $([Math]::Ceiling(($wide + 120) * $layer.Zoom * $layer.Scale)), $($words.unit)"
        if ($is -cne $wanted) { "$language has $is, expected $wanted" }
        # Two words of Korean need more room than there is, so their letters get a little smaller. Nothing else changes.
        $cells = $parts.Word.Children[0]
        $needs = ($cells.Children | Measure-Object Height -Sum).Sum
        $large = $cells.LayoutTransform.Value
        if ($words.cjk -and [Math]::Abs($parts.Word.ActualHeight - [Math]::Min(356, $needs)) -gt 0.6 -or $large.M11 -ne $large.M22) { "$language has $($parts.Word.ActualHeight) of $needs for the word on the band, $($large.M11) x $($large.M22)" }
    }
    Assert-None "In every language the repair window has its width and its percent sign, and stays where it is" $others.Count $wrong
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    $layer.Window.UpdateLayout()
    Assert-Same "Back in Chinese, nothing of another language is left in the repair window" 0 ([TestLook]::Differ($fresh, [TestLook]::Picture($sheet)))

    # At the edge of the screen it moves to the left if it gets wider, so that all of it stays in sight.
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    [StudioDisplayLook.Native]::Place($layer.Window, [int]($work.Right - ($edges.Right - $edges.Left) + 60 * $layer.Zoom * $layer.Scale), $edges.Top, $edges.Right - $edges.Left, $edges.Bottom - $edges.Top)
    $wrong = foreach ($language in $others) {
        Update-StudioDisplayRepairWindow -Model (New-WindowModel "last=one" $language)
        $layer.Window.UpdateLayout()
        $beyond = $sheet.PointToScreen([Windows.Point]::new($sheet.ActualWidth, 0)).X - $work.Right
        if ($beyond -gt 1) { "$language $beyond pixels" }
    }
    Assert-None "At the edge of the screen nothing of the repair window leaves it" $others.Count $wrong
    foreach ($language in $others) { Assert-Situations "The repair window ($language)" (Test-Situations $layer ${function:New-WindowModel} $drawWindow $windowStops $language $false) $false }
    foreach ($language in $others) { Assert-Situations "At 100 %, the repair window ($language)" (Test-Situations $layer ${function:New-WindowModel} $drawWindow $windowStops $language $false 1.0) $false }
    Hide-StudioDisplayRepairWindow
}

function Test-WindowUsed {
    Initialize-StudioDisplayRepairWindow -Invoke $invoke
    $layer = $studioDisplayRepairView
    $parts = $layer.Parts
    Set-Still $true

    # Where the line is
    $work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    Show-StudioDisplayRepairWindow -Model (New-WindowModel)
    Wait-Look 100
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one" "zh-CN" 52)
    $layer.Window.UpdateLayout()
    $steps = { @(foreach ($row in $layer.Rows) { "$($row.State):$([int]$row.High)" }) -join " " }
    Assert-Same "The present step gets the space that the others leave" "ok:64 now:274 todo:48 todo:48 todo:48 todo:0" (& $steps)
    $car = [StudioDisplayLook.Motion]::Shift($layer.Rows[1].Parts.Car).Y
    Assert-That "The square is as far down as the step has come" ([Math]::Abs($car - $layer.Model.f * 274) -lt 0.5 -and $car -gt 20) "$car of 274"
    Assert-Same "Below the last step there is a line and nothing else" "" (@("Head", "Dash", "Thin", "Mark", "Car", "SumBox" | Where-Object { $layer.Rows[5].Parts[$_].IsVisible }) -join " ")
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost last=one res=failed tried=repair")
    Assert-Same "A repair that has failed has no percentage, and the steps after it are open again" "ok:64 ok:64 cut:258 todo:48 todo:48 todo:0 Collapsed 1" "$(& $steps) $($parts.Progress.Visibility) $($parts.Machine.Opacity)"
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    Assert-Same "When everything is done, the line goes on to the button" "ok:64 ok:64 ok:64 ok:64 ok:64 ok:162 1" "$(& $steps) $([StudioDisplayLook.Motion]::Size($parts.Turn).ScaleX)"
    $layer.Window.UpdateLayout()
    Assert-None "Steps that are over are not there for a screen reader" 5 @($layer.Rows[0..4] | Where-Object { $_.Parts.More.IsVisible } | ForEach-Object { $_.Parts.Title.Text })

    # What needs more space makes the window higher; nothing is cut off.
    $model = New-WindowModel "hdr=lost last=one res=broken tried=repair"
    $model.desc = "$($model.desc) " * 80
    $before = [StudioDisplayLook.Native]::Where($layer.Window)
    Update-StudioDisplayRepairWindow -Model $model
    $layer.Window.UpdateLayout()
    $after = [StudioDisplayLook.Native]::Where($layer.Window)
    Assert-That "A long text makes the window higher" ($layer.Tall -gt 600 -and $after.Bottom - $after.Top -gt $before.Bottom - $before.Top -and $after.Left -eq $before.Left -and -not [TestLook]::Cut($parts.Sheet).Count) "$($layer.Tall)"
    # A word, a step and a sentence at the foot that are longer than they are with the fonts of the design
    $model = New-WindowModel "cable=out hdr=lost last=one res=replug" "en"
    $model.word = "Wiederherstellung"
    $model.note = "a rather long sentence " * 3
    $model.acts = @("a rather long step " * 6), ([regex]::Unescape("\uAE34 \uB2E8\uACC4\uC785\uB2C8\uB2E4 ") * 9), $model.acts[2]
    Update-StudioDisplayRepairWindow -Model $model
    $layer.Window.UpdateLayout()
    $longer = [TestLook]::Cut($parts.Sheet)
    Assert-That "A long word gets smaller, a long step and a long sentence take a second line" (-not $longer.Count -and $parts.Word.ActualHeight -eq 372 -and $layer.Rows[2].Acts[0].Text.ActualHeight -gt 40) "$($longer -join ' / ')"
    Hide-StudioDisplayRepairWindow
    $studioDisplayTheme.TextScale = 2.25
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost last=one res=replug" "en")
    $layer.Window.UpdateLayout()
    $large = [StudioDisplayLook.Native]::Where($layer.Window)
    $wrong = [TestLook]::Cut($parts.Sheet)
    $studioDisplayTheme.TextScale = 0
    Hide-StudioDisplayRepairWindow
    Show-StudioDisplayRepairWindow -Model (New-WindowModel)
    Assert-That "With the largest text the repair window fills the screen and shows all of it" ($layer.Zoom -eq 1 -and -not $wrong.Count -and $large.Bottom - $large.Top -le $work.Height + 2 -and $large.Bottom - $large.Top -gt $work.Height * 0.9) "$($large.Top) to $($large.Bottom) $($wrong -join ' / ')"

    # Put aside with the taskbar, it cannot take another size. It does when it comes back.
    $layer.Window.WindowState = "Minimized"
    Wait-Look 60
    $model = New-WindowModel "hdr=lost last=one res=broken tried=repair"
    $model.desc = "$($model.desc) " * 40
    Update-StudioDisplayRepairWindow -Model $model
    $layer.Window.WindowState = "Normal"
    Wait-Look 60
    $layer.Window.UpdateLayout()
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    Assert-That "A window that was put aside comes back as high as its text has become" ($layer.Tall -gt 600 -and $edges.Bottom - $edges.Top -eq [Math]::Ceiling(($layer.Tall + 120) * $layer.Zoom * $layer.Scale) -and -not [TestLook]::Cut($parts.Sheet).Count) "$($edges.Bottom - $edges.Top) pixels for $($layer.Tall)"
    Update-StudioDisplayRepairWindow -Model (New-WindowModel)

    Test-WindowKeys $layer
    Test-WindowMotion $layer
    $words = Get-PanelWords @{ lang = "zh-CN" }
    # Black, how far it is, and which situation
    $said = foreach ($case in @($false, 52), @($true, 52), @($false, 52), @($true, 80), @($true, 80), @($false, 0, "hdr=lost last=one res=failed tried=repair")) {
        $model = if ($case[2]) { New-WindowModel $case[2] } else { New-WindowModel "hdr=lost run=one" "zh-CN" $case[1] }
        $model.black = $case[0]
        $parts.Say.Text = ""
        Update-StudioDisplayRepairWindow -Model $model
        $text = $parts.Say.Text
        foreach ($piece in @("dark", $words.black[0]), @("lit", $words.black[1]), @("step", $model.say)) { $text = $text.Replace($piece[1], "$($piece[0]),") }
        "[$text]"
    }
    Assert-Same "Every step is read out, and when the screen goes black and is back; the end of a repair says nothing of the screen" "[step,] [dark,] [lit,] [dark,step,] [] [step,]" ($said -join " ")
    $percent = foreach ($changes in "hdr=lost run=one", "last=one") { Update-StudioDisplayRepairWindow -Model (New-WindowModel $changes); "$($parts.Percent.Visibility)" }
    Assert-Same "A percentage that nobody sees is not there for a screen reader either" "Visible Hidden" ($percent -join " ")
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost last=one res=replug" "en")
    $list = $layer.Rows[2].Acts
    $who = (Get-PanelWords @{ lang = "en" }).actsWho
    Assert-Same "The list says what to do and who does it" "1 Strong $($who[0]), 2 Muted $($who[1]), 3 Muted $($who[2])" (@(foreach ($line in $list) { "$($line.Number.Text) $(if ($line.Text.Foreground.Color -eq $layer.Window.FindResource('Strong').Color) { 'Strong' } else { 'Muted' }) $($line.Who.Text)" }) -join ", ")

    # The user is in the panel while the repair window changes behind it.
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one")
    [void](Find-Control $layer "win:stop").Focus()
    Initialize-StudioDisplayPanel -Invoke $invoke
    Show-StudioDisplayPanel -Model (New-PanelModel "hdr=lost run=one")
    Wait-Look 60
    [void](Get-Did)
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    Wait-Look 60
    Assert-Same "A repair window that changes does not take the panel's focus" "True False " "$($studioDisplayPanelView.Window.IsActive) $($layer.Window.IsActive) $(Get-Did)"
    Hide-StudioDisplayPanel
    [void]$layer.Window.Activate()
    Wait-Look 60

    # Closed as a button in the taskbar. What WPF says of its state is not what Windows shows.
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    $layer.Window.WindowState = "Minimized"
    Hide-StudioDisplayRepairWindow
    Wait-Look 60
    Assert-That "After closing, the repair window is gone" (-not $layer.Window.IsVisible)
    $model = New-WindowModel "hdr=lost last=one res=replug"
    $parts.Say.Text = $model.say
    Show-StudioDisplayRepairWindow -Model $model
    $early = $parts.Say.Text
    Wait-Look 100
    $now = [StudioDisplayLook.Native]::Where($layer.Window)
    Assert-Same "Closed while it was minimised, it opens as a window again, and only then it is read out" "Normal True $($edges.Right - $edges.Left) $($edges.Bottom - $edges.Top) [] True" "$($layer.Window.WindowState) $($layer.Window.IsActive) $($now.Right - $now.Left) $($now.Bottom - $now.Top) [$early] $($parts.Say.Text -ceq $model.say)"

    # The screens change: the one where the window stands is gone. Windows knows it, but the list of .NET still has it.
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    $field = { param([string]$Name) [Windows.Forms.Screen].GetField($Name, [Reflection.BindingFlags]"NonPublic,Instance,Static") }
    $gone = [Windows.Forms.Screen]::FromPoint([Drawing.Point]::Empty)
    (& $field "bounds").SetValue($gone, (New-Object Drawing.Rectangle ($work.Right + 2000), $edges.Top, 5120, 2880))
    (& $field "hmonitor").SetValue($gone, [IntPtr]12345)
    (& $field "screens").SetValue($null, [Windows.Forms.Screen[]](@($gone) + [Windows.Forms.Screen]::AllScreens))
    [StudioDisplayLook.Native]::Place($layer.Window, $work.Right + 3000, $edges.Top, $edges.Right - $edges.Left, $edges.Bottom - $edges.Top)
    Test-RepairPlace $layer
    $now = [StudioDisplayLook.Native]::Where($layer.Window)
    (& $field "screens").SetValue($null, $null)
    Assert-Same "A window whose screen is gone comes to the one that is left, as large as before" "$($edges.Left) $($edges.Top) $($edges.Right) $($edges.Bottom)" "$($now.Left) $($now.Top) $($now.Right) $($now.Bottom)"
    Hide-StudioDisplayRepairWindow
}

function Test-WindowKeys {
    param([hashtable]$Layer)

    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost last=one res=failed tried=repair")
    [void]$Layer.Parts.Sheet.Focus()
    [void](Get-Did)
    $order = foreach ($step in 1..8) { Send-Key $Layer Tab; Get-LookFocus $Layer }
    Assert-Same "Tab goes round in the repair window" "win:aside win:close log settings accept win:repair win:aside win:close" ($order -join " ")
    Send-Key $Layer Enter, Esc
    Assert-Same "Enter presses, Esc reports a step back" "win:close esc" (Get-Did)
    [void](Find-Control $Layer "win:repair").Focus()
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "ask=repair at=win hdr=lost last=one res=failed tried=repair")
    $asked = Get-LookFocus $Layer
    $Layer.Window.UpdateLayout()
    $no = (Find-Control $Layer "ask:no").TranslatePoint([Windows.Point]::new((Find-Control $Layer "ask:no").ActualWidth, 0), $Layer.Parts.Sheet).X
    [void](Get-Did)
    Wait-Look 750
    $yes = Find-Control $Layer "repair:go"
    $said = foreach ($wait in $true, $false) {
        $model = New-WindowModel "ask=repair at=win hdr=lost last=one res=failed tried=repair"
        $model.primary.wait = $wait
        Update-StudioDisplayRepairWindow -Model $model
        Send-Click $Layer $yes
        "$(Get-Did)$($yes.Opacity)"
    }
    Assert-Same "In the repair window, too, the button of a question can wait" "0.45 repair:go1 True" "$said $([object]::ReferenceEquals($yes, (Find-Control $Layer 'repair:go')))"
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost last=one res=failed tried=repair")
    $Layer.Window.UpdateLayout()
    $button = (Find-Control $Layer "win:repair").TranslatePoint([Windows.Point]::new((Find-Control $Layer "win:repair").ActualWidth, 0), $Layer.Parts.Sheet).X
    Assert-That "A question stands on 'no', which is where the button was; afterwards the focus is on that button again" ($asked -eq "ask:no" -and (Get-LookFocus $Layer) -eq "win:repair" -and [Math]::Abs($no - $button) -lt 1) "$asked $(Get-LookFocus $Layer) $no $button"
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one")
    [void]$Layer.Parts.Sheet.Focus()
    $handle = Get-Handle $Layer
    [void](Get-Did)
    [TestWindows]::Key($handle, 32, $true, $false)
    Wait-Look 1700
    $before = Get-Did
    Wait-Look 500
    [TestWindows]::Key($handle, 32, $false, $false)
    Wait-Look 40
    Assert-Same "Space held for 2 s is reported from the window's frame, too" " hold" "$before $(Get-Did)"
    Send-Click $Layer (Find-Control $Layer "win:stop")
    Send-Click $Layer (Find-Control $Layer "win:close")
    Assert-Same "Clicks on a link and on the cross" "win:stop win:close" (Get-Did)
    $words = (Get-PanelWords @{ lang = "zh-CN" }).win
    $names = foreach ($name in "Aside", "Close") { "$((Get-Peer $Layer.Parts[$name]).GetName())/$($Layer.Parts[$name].ToolTip)" }
    Send-Click $Layer (Find-Control $Layer "win:aside")
    $aside = "$($Layer.Window.WindowState) $(Test-StudioDisplayRepairWindowAside) $(Test-StudioDisplayRepairWindowShown) $(Get-Did)"
    Update-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one" "zh-CN" 80)
    $still = "$($Layer.Window.WindowState)"
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "hdr=lost run=one" "zh-CN" 80)
    Assert-Same "The button beside the cross puts the window aside, a new model leaves it there, and opening it again brings it back" `
        "$($words.aside)/$($words.aside) $($words.close)/$($words.close) | Minimized True True  | Minimized | Normal False" "$names | $aside | $still | $($Layer.Window.WindowState) $(Test-StudioDisplayRepairWindowAside)"
    $Layer.Window.Close()
    Wait-Look 30
    Assert-Same "Alt+F4 only asks for it" "win:close True" "$(Get-Did) $($Layer.Window.IsVisible)"
}

# The setup program ends with its window. WPF lets nobody close a window in the middle of its own closing event.
function Test-WindowEnd {
    $ends = foreach ($way in "cross", "Alt+F4") {
        $script:asked = 0
        Initialize-StudioDisplayRepairWindow -Invoke { param($Do) if ($Do -ceq "win:close") { $script:asked++; Close-StudioDisplayWindows } }
        $layer = $studioDisplayRepairView
        Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
        if ($way -eq "cross") { Send-Click $layer (Find-Control $layer "win:close") } else { $layer.Window.Close() }
        Wait-Look 100
        "$way $asked $($layer.Window.IsVisible) $($studioDisplayTheme.Layers.Count)"
    }
    Assert-Same "The cross and Alt+F4 can both end the program" "cross 1 False 0, Alt+F4 1 False 0" ($ends -join ", ")
}

function Test-WindowMotion {
    param([hashtable]$Layer)

    $wrong = @()
    foreach ($case in @("hdr=lost run=one", 52, "hdr=lost run=one", 80), @("hdr=lost run=one", 104, "last=one", 0), @("last=one", 0, "ask=repair at=win hdr=lost last=one res=failed tried=repair", 0), @("hdr=lost run=one", 60, "hdr=lost last=one res=replug", 0)) {
        Set-Still $true
        Update-StudioDisplayRepairWindow -Model (New-WindowModel $case[0] "zh-CN" $case[1])
        Set-Still $false
        Update-StudioDisplayRepairWindow -Model (New-WindowModel $case[2] "zh-CN" $case[3])
        Wait-Look 950
        $Layer.Window.UpdateLayout()
        $moved = [TestLook]::Picture($Layer.Parts.Sheet)
        Set-Still $true
        Update-StudioDisplayRepairWindow -Model (New-WindowModel "cable=dark")
        Update-StudioDisplayRepairWindow -Model (New-WindowModel $case[2] "zh-CN" $case[3])
        $Layer.Window.UpdateLayout()
        $differ = [TestLook]::Differ($moved, [TestLook]::Picture($Layer.Parts.Sheet))
        if ($differ) { $wrong += "[$($case[0]) $($case[1])] to [$($case[2])]: $differ" }
    }
    Assert-None "Every movement of the repair window ends in the same picture as without it" 4 $wrong
    Hide-StudioDisplayRepairWindow
    Test-Passing $Layer { Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one") } { Hide-StudioDisplayRepairWindow } "The repair window"
    $whole = {
        $Layer.Window.UpdateLayout()
        "$($Layer.Window.WindowState) $($Layer.Stage.Opacity) $($null -eq $Layer.Parts.Reveal.Clip) $([TestLook]::Differ($before, [TestLook]::Picture($Layer.Parts.Sheet)))"
    }
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    $Layer.Window.UpdateLayout()
    $before = [TestLook]::Picture($Layer.Parts.Sheet)
    Assert-Timed "It also goes down to the taskbar and comes back in steps, and is whole at the end" "Normal Minimized True Normal 1 True 0" {
        Set-Still $false
        [TestWindows]::Minimise((Get-Handle $Layer))
        Wait-Look 40
        $Layer.Window.WindowState
        Wait-Look 500
        $Layer.Window.WindowState
        $Layer.Window.WindowState = "Normal"
        $Layer.Parts.Reveal.Clip.HasAnimatedProperties
        Wait-Look 700
        & $whole
        Set-Still $true
    }
    Assert-Timed "Asked for on its way there, it stays; closed while it is there, it goes and can be opened again" "Normal True Minimized False Normal 1 True 0" {
        Set-Still $false
        [TestWindows]::Minimise((Get-Handle $Layer))
        Wait-Look 60
        Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
        Wait-Look 500
        "$($Layer.Window.WindowState) $($null -eq $Layer.Parts.Reveal.Clip)"
        [TestWindows]::Minimise((Get-Handle $Layer))
        Wait-Look 500
        $Layer.Window.WindowState
        Hide-StudioDisplayRepairWindow
        Wait-Look 600
        $Layer.Window.IsVisible
        Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
        Wait-Look 900
        & $whole
        Set-Still $true
    }
    Set-Still $false
    Hide-StudioDisplayRepairWindow
    [TestWindows]::Minimise((Get-Handle $Layer))
    Wait-Look 600
    Assert-That "A click on the taskbar while it closes does not keep it" (-not $Layer.Window.IsVisible) "$($Layer.Window.WindowState)"
    Show-StudioDisplayRepairWindow -Model (New-WindowModel "last=one")
    Set-Still $true
    Test-Rest $Layer $drawWindow ${function:New-WindowModel} "the repair window"
}

# A window comes and goes so that one can see it. Windows gets a clear picture first, or all of it would flash up before.
function Test-Passing {
    param([hashtable]$Layer, [scriptblock]$Show, [scriptblock]$Hide, [string]$What)

    $sheet = if ($Layer.Name -eq "Menu") { $Layer.Parts.Sheet } else { $Layer.Parts.Reveal }
    $clear = New-Object Collections.Generic.List[string]
    $note = { if ($this.IsVisible) { $clear.Add("$($this.DataContext.Stage.Opacity)") } }.GetNewClosure()
    Assert-Timed "$What comes and goes in steps, and not all of it at first" "0 1 True | 1 True 0 | True False" {
        [StudioDisplayLook.Motion]::Rest(0)
        Set-Still $false
        $clear.Clear()
        $Layer.Window.add_IsVisibleChanged($note)
        & $Show
        $Layer.Window.remove_IsVisibleChanged($note)
        "$($clear -join ',') $($Layer.Stage.Opacity) $([bool]($sheet.Clip -and $sheet.Clip.HasAnimatedProperties)) |"
        Wait-Look 700
        "$($Layer.Stage.Opacity) $($null -eq $sheet.Clip) $([StudioDisplayLook.Motion]::Shift($sheet).Y) |"
        & $Hide
        Wait-Look 40
        $Layer.Window.IsVisible
        Wait-Look 500
        $Layer.Window.IsVisible
        Set-Still $true
    }
}

# Windows can stop drawing a window for seconds while the displays change. Then its picture must be whole.
function Test-Rest {
    param([hashtable]$Layer, [scriptblock]$Draw, [scriptblock]$Make, [string]$What)

    $from = "calm=yes hdr=lost last=one res=failed tried=repair"
    $wrong = foreach ($case in @("busy=check $from", $false), @("cable=out", $true)) {
        Set-Still $true
        & $Draw (& $Make $from)
        Set-Still $false
        [StudioDisplayLook.Motion]::Rest(0)
        & $Draw (& $Make $case[0])
        if ($case[1] -and (Test-LookStill)) { "[$($case[0])] does not move at all" }
        Wait-Look 60
        if ($case[1]) {
            # Windows also says it when the screens are the same as before.
            [TestWindows]::Screens((Get-Handle $Layer))
            Wait-Look 30
            if (Test-LookStill) { "[$($case[0])] stops although no screen has changed" }
            [StudioDisplayLook.Native]::Known = ""
            [TestWindows]::Screens((Get-Handle $Layer))
            Wait-Look 30
            if (-not (Test-LookStill)) { "[$($case[0])] goes on moving" }
        }
        $Layer.Window.UpdateLayout()
        $picture = [TestLook]::Picture($Layer.Parts.Sheet)
        Set-Still $true
        & $Draw (& $Make "blind=yes")
        & $Draw (& $Make $case[0])
        $Layer.Window.UpdateLayout()
        $differ = [TestLook]::Differ($picture, [TestLook]::Picture($Layer.Parts.Sheet))
        if ($differ) { "[$($case[0])] is $differ pixels away from its end" }
    }
    [StudioDisplayLook.Motion]::Rest(0)
    Assert-None "While the displays change, $What is at the end of every movement at once" 2 $wrong
}

try {
    $files = @(Join-Path $SourceRoot "StudioDisplayPanel.strings.json") + @(Get-ChildItem -LiteralPath $SourceRoot -Filter "StudioDisplayPanel.strings.*.json" -File | ForEach-Object { $_.FullName })
    Initialize-StudioDisplayPanelText -Path $files | Out-Null
    # Words from before the other languages do not say how a percentage is written and what stands between two sentences.
    foreach ($words in $studioDisplayPanelWords.Values) {
        if (-not $words.unit) { $words.unit = "%"; $words.wide = $false; $words.join = if ($words.cjk) { "" } else { " " }; $words.comma = if ($words.cjk) { [string][char]0xFF0C } else { ", " } }
    }
    $others = @(if ($Languages) { $Languages.Split(",") } else { $studioDisplayPanelWords.Keys | Where-Object { $_ -notin "zh-CN", "en" } })
    $failures = New-Object Collections.Generic.List[string]
    Initialize-StudioDisplayTheme -Root $SourceRoot -Failed { param($Exception) $failures.Add($Exception.Message) }
    [TestWindows]::Shift($false)
    switch ($Part) {
        "PanelDrawn" { Test-PanelDrawn }
        "PanelUsed" { Test-PanelUsed; Test-Menu }
        "PanelSpoken" { Test-PanelSpoken }
        "WindowDrawn" { Test-WindowDrawn; Test-Hint }
        "WindowUsed" { Test-WindowUsed; Test-WindowEnd }
        "WindowSpoken" { Test-WindowSpoken; Test-Guide }
    }
    $open = @($studioDisplayTheme.Layers | Where-Object { $_.Shown })
    Set-Still $false
    Close-StudioDisplayWindows
    $clear = "$($open.Count) open, now $($open.Stage.Opacity -join ' ')"
    Assert-None "No event of a window of the part $Part ended in an error" 0 $failures
    Assert-That "The windows of the part $Part can be ended for good, and what is open fades first" ($studioDisplayTheme.Layers.Count -eq 0 -and -not @($open | Where-Object { $_.Stage.Opacity })) "$clear, after $([int]$clock.Elapsed.TotalSeconds) s"
}
catch { Assert-That "The part $Part runs to its end" $false "$($_.Exception.Message) $($_.ScriptStackTrace)" }
[IO.File]::WriteAllText($Report, (@{ Results = $results.ToArray() } | ConvertTo-Json -Depth 4))
