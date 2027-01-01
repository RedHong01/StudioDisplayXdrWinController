[CmdletBinding()]
param([string]$SourceRoot, [switch]$WriteIcon, [string]$Desktop, [string]$Fixture)

# Checks the start of WPF, the tray icon, notices, the entry in the Start menu, the request to open the panel, and that a tray
# that is stuck is started again: made-up ones really get stuck, each in a process of its own. The checks run in a process on an invisible desktop, so that no window, icon or notice appears. Notices, the restart and the user's
# colours are stand-ins, and the entry goes into a temporary folder. Exits with 1 when a check fails. -WriteIcon draws
# StudioDisplay.ico instead.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

# --- the invisible desktop
if (-not $Desktop -and -not $WriteIcon) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class StudioDisplayTestDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Startup {
        public int Size; public string Unused1, Desktop, Title; public int X, Y, Width, Height, Columns, Rows, Fill, Flags;
        public short Show, Unused2; public IntPtr Unused3, Input, Output, Error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Started { public IntPtr Process, Thread; public int ProcessId, ThreadId; }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string program, StringBuilder command, IntPtr a, IntPtr b, bool inherit, int flags, IntPtr environment, string folder, ref Startup startup, out Started started);
    [DllImport("kernel32.dll")] static extern int WaitForSingleObject(IntPtr handle, int milliseconds);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr process, out int code);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process, int code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);

    // Runs a command on a new desktop, waits for it and returns its exit code, or 124 after the time limit.
    public static int Run(string name, string command, int milliseconds) {
        IntPtr desktop = CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
        try {
            Startup startup = new Startup(); Started started;
            startup.Size = Marshal.SizeOf(startup); startup.Desktop = "winsta0\\" + name;
            if (!CreateProcess(null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, null, ref startup, out started)) throw new System.ComponentModel.Win32Exception();
            int code = 124;
            if (WaitForSingleObject(started.Process, milliseconds) == 0) GetExitCodeProcess(started.Process, out code);
            else TerminateProcess(started.Process, code);
            CloseHandle(started.Thread); CloseHandle(started.Process);
            return code;
        }
        finally { CloseDesktop(desktop); }
    }
}
"@
    $Desktop = "StudioDisplayShellTest$PID"
    # Spaces, an apostrophe and Chinese characters, as in the name of a user
    $Fixture = Join-Path ([IO.Path]::GetTempPath()) "Studio Display $([char]0x5F20)$([char]0x4E09) O'Neil $PID"
    [void][IO.Directory]::CreateDirectory($Fixture)
    $output = Join-Path $Fixture "output.txt"
    try {
        $code = [StudioDisplayTestDesktop]::Run($Desktop, ("cmd.exe /d /s /c `"`"$(Join-Path $PSHOME 'powershell.exe')`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA " +
            "-File `"$PSCommandPath`" -SourceRoot `"$SourceRoot`" -Desktop $Desktop -Fixture `"$Fixture`" > `"$output`" 2>&1`""), 55000)
        if ([IO.File]::Exists($output)) { [IO.File]::ReadAllText($output, [Console]::OutputEncoding).TrimEnd() }
        if ($code -eq 124) { "[FAIL] the checks did not end within 55 seconds" }
    }
    finally { Remove-Item -LiteralPath $Fixture -Recurse -Force -ErrorAction SilentlyContinue }
    exit $code
}

$watch = [Diagnostics.Stopwatch]::StartNew()
foreach ($module in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayShell.ps1") { . (Join-Path $SourceRoot $module) }
$loadedAfter = $watch.ElapsedMilliseconds
$quiet = -not ("StudioDisplayShellApi" -as [type]) -and -not ([AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq "PresentationCore" })

# --- the icon of the program
$appIconSizes = 16, 20, 24, 28, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256

# The tray icon for "everything works" on a dark ground of its own, because the Start menu, the taskbar and a notice can be
# light or dark. The line comes in at the top edge.
function New-AppPicture {
    param([int]$Size)

    $line = [Math]::Max(2, [Math]::Floor($Size / 8))
    $block = [Math]::Floor($Size * 3 / 8 + 0.5)
    if (($block - $line) % 2) { $block++ }
    $space = [Math]::Floor($Size / 8 + 0.5)
    $right = $Size - $space - $block
    $turn = $right + ($block - $line) / 2
    $picture = New-Object System.Drawing.Bitmap $Size, $Size
    $graphics = [System.Drawing.Graphics]::FromImage($picture)
    $graphics.Clear([System.Drawing.ColorTranslator]::FromHtml("#001122"))
    $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml("#F8F7F5"))
    $graphics.FillRectangle($brush, [int]$space, 0, [int]$line, [int]($turn + $line))
    $graphics.FillRectangle($brush, [int]$space, [int]$turn, [int]($right - $space), [int]$line)
    $graphics.FillRectangle($brush, [int]$right, [int]$right, [int]$block, [int]$block)
    $brush.Dispose()
    $graphics.Dispose()
    $picture
}

function Get-AppIconFile {
    Initialize-StudioDisplayShellApi
    , [StudioDisplayShellApi]::GetIconFile([System.Drawing.Bitmap[]]@($appIconSizes | ForEach-Object { New-AppPicture -Size $_ }))
}

if ($WriteIcon) {
    [IO.File]::WriteAllBytes((Join-Path $SourceRoot "StudioDisplay.ico"), (Get-AppIconFile))
    Write-Host "StudioDisplay.ico written."
    exit 0
}

# --- helpers
$script:failed = 0
$script:passed = 0
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail = "")

    if ($Condition) { $script:passed++; Write-Host "[PASS] $Name" }
    else { $script:failed++; Write-Host "[FAIL] $Name $Detail" }
}

# Lets this thread answer its messages until the condition holds.
function Wait-For {
    param([scriptblock]$Condition, [int]$Milliseconds = 5000)

    $until = [DateTime]::UtcNow.AddMilliseconds($Milliseconds)
    while (-not (& $Condition) -and [DateTime]::UtcNow -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
}

Add-Type -Namespace StudioDisplayTest -Name Api -UsingNamespace System.Text -MemberDefinition @"
[DllImport("kernel32.dll")] static extern int GetCurrentThreadId();
[DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(int thread);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetUserObjectInformation(IntPtr handle, int index, StringBuilder text, int size, out int needed);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string kind, string title);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int RegisterWindowMessage(string name);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, int message, IntPtr first, IntPtr second);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr window, int message, IntPtr first, IntPtr second);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr window, int message, IntPtr first, int[] second);
[DllImport("user32.dll")] public static extern int GetGuiResources(IntPtr process, int kind);
[DllImport("user32.dll")] static extern bool ChangeWindowMessageFilterEx(IntPtr window, int message, int action, int[] result);
// Allows (1) or forbids (2) a message for a window and returns what held before: 0 nothing, 1 allowed for the window, 3 for the process.
public static int ChangeFilter(IntPtr window, string message, int action) { int[] result = { 8, 0 }; ChangeWindowMessageFilterEx(window, RegisterWindowMessage(message), action, result); return result[1]; }
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int GetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] out string id);
[DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern int RegLoadAppKey(string file, out Microsoft.Win32.SafeHandles.SafeRegistryHandle key, uint rights, uint options, uint reserved);
// A registry in a file, for this process alone
public static Microsoft.Win32.RegistryKey LoadRegistry(string file) { Microsoft.Win32.SafeHandles.SafeRegistryHandle key; int code = RegLoadAppKey(file, out key, 0xF003F, 0, 0); if (code != 0) throw new System.ComponentModel.Win32Exception(code); return Microsoft.Win32.RegistryKey.FromHandle(key); }
public static string GetAppId() { string id; return GetCurrentProcessExplicitAppUserModelID(out id) == 0 ? id : ""; }
public static string GetDesktopName() { StringBuilder text = new StringBuilder(256); int needed; GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()), 2, text, 512, out needed); return text.ToString(); }
"@
$started = New-Object System.Collections.Generic.List[object]
$realEntry = Join-Path ([Environment]::GetFolderPath("Programs")) "Studio Display.lnk"
$realEntryBefore = [IO.File]::GetLastWriteTimeUtc($realEntry)
try {
    if ([StudioDisplayTest.Api]::GetDesktopName() -ne $Desktop) { throw "This process is not on the invisible desktop." }
    # From here on the folders of the user are out of reach.
    $env:APPDATA = $Fixture
    $env:LOCALAPPDATA = $Fixture
    $root = Join-Path $Fixture "StudioDisplayTools\StudioDisplayManager"
    [void][IO.Directory]::CreateDirectory($root)

    # --- trays that get stuck. They start here and are looked at in the end.
    $stuckRoot = Join-Path $Fixture "stuck"
    [void][IO.Directory]::CreateDirectory($stuckRoot)
    foreach ($module in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayShell.ps1") { Copy-Item -LiteralPath (Join-Path $SourceRoot $module) -Destination $stuckRoot }
    $stuckTray = @'
param([string]$After = "", [int]$Times, [switch]$Slept, [switch]$ShowWindow)
$how = [IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
function Add-Line { param([string]$Text) [IO.File]::AppendAllText("$PSScriptRoot\$how.txt", "$Text|") }
if ($After) { Add-Line "next: $After $Times $ShowWindow$(if ($Slept) { ' slept' })"; exit }
$ErrorActionPreference = "Stop"
trap { Add-Line "error: $($_.Exception.Message)"; [Environment]::Exit(1) }
foreach ($module in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayShell.ps1") { . "$PSScriptRoot\$module" }
$watch = @{ Path = $PSCommandPath; LogPath = "$PSScriptRoot\$how.log"; Times = [int]($how -eq "early"); Seconds = $(if ($how -eq "back") { 20 } elseif ($how -eq "busy") { 2 } else { 1 }) }
if ($how -in "start", "back") { Start-StudioDisplayWatch @watch; Step-StudioDisplayWatch -Doing "starting" }
if ($how -eq "start") { Start-Sleep -Seconds 30 }
$scales = Initialize-StudioDisplayShell
Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.Diagnostics; using System.Runtime.InteropServices;
public static class Break {
    [DllImport("gdi32.dll")] static extern IntPtr CreateSolidBrush(uint color);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr item);
    [DllImport("kernel32.dll")] static extern IntPtr OpenThread(int access, bool inherit, int id);
    [DllImport("kernel32.dll")] static extern int SuspendThread(IntPtr thread);
    [DllImport("ntdll.dll")] static extern int NtQueryInformationThread(IntPtr thread, int kind, out IntPtr value, int size, IntPtr back);
    // A window that grows needs a new picture. While this process has all the pictures that Windows allows it, that fails.
    public static void Pictures(Action grow) {
        List<IntPtr> all = new List<IntPtr>(); IntPtr one;
        while (all.Count < 20000 && (one = CreateSolidBrush(1)) != IntPtr.Zero) all.Add(one);
        try { grow(); } finally { foreach (IntPtr item in all) DeleteObject(item); }
    }
    // Holds the thread on which WPF draws: the one that has begun in wpfgfx.
    public static int Drawing() {
        int held = 0; Process me = Process.GetCurrentProcess();
        foreach (ProcessModule module in me.Modules) if (module.ModuleName.StartsWith("wpfgfx", StringComparison.OrdinalIgnoreCase)) foreach (ProcessThread thread in me.Threads) {
            IntPtr handle = OpenThread(0x42, false, thread.Id), start; long first = module.BaseAddress.ToInt64();
            if (NtQueryInformationThread(handle, 9, out start, IntPtr.Size, IntPtr.Zero) == 0 && start.ToInt64() >= first && start.ToInt64() < first + module.ModuleMemorySize) { SuspendThread(handle); held++; }
        }
        return held;
    }
}
"@
[System.Windows.Forms.Application]::add_ThreadException({ }) # what a broken window says
$window = New-Object System.Windows.Window
$window.WindowStyle = "None"; $window.AllowsTransparency = $true; $window.Width = $window.Height = 200
$window.Show()
$context = New-Object System.Windows.Forms.ApplicationContext
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 200
$step = 0
$timer.add_Tick({
    $script:step++
    Step-StudioDisplayWatch -Doing "step $step" -ShowWindow ($how -eq "silent")
    if ($how -eq "broken" -and (Get-StudioDisplayDrawingError)) { Restart-StudioDisplayTray -Reason "Broken." }
    if ($step -eq 5) {
        switch ($how) {
            "hang" { Start-Sleep -Seconds 30 }
            "asleep" { [StudioDisplayWatch].GetField("beatAt", "NonPublic, Static").SetValue($null, [DateTime]::UtcNow.AddHours(-1).Ticks); Start-Sleep -Seconds 30 }
            "back" { [System.Threading.Thread]::Sleep(8000) } # Start-Sleep would keep the steps for later and take them all at once.
            "silent" { [void][Break]::Drawing() }
            "broken" { [Break]::Pictures({ $window.Width = 900 }) }
            "leave" { Stop-StudioDisplayWatch; Start-Sleep -Seconds 30 }
            "busy" { Start-Sleep -Seconds 2 }
            "early" { Restart-StudioDisplayTray -Reason "Too early." }
        }
    }
    if ($step -eq $(if ($how -in "busy", "early", "back") { 25 } else { 100 })) {
        $stuck = Receive-StudioDisplayStuckTime
        Add-Line "ended: '$(Get-StudioDisplayDrawingError)'$(if ($how -eq 'back') { " scales=$scales stuck=$($stuck -in 6..9) and $(Receive-StudioDisplayStuckTime)" })"
        $context.ExitThread()
    }
})
if ($how -ne "back") { Start-StudioDisplayWatch @watch }
Set-StudioDisplayWatchIcon -NotifyIcon (New-Object System.Windows.Forms.NotifyIcon)
$timer.Start()
[System.Windows.Forms.Application]::Run($context)
[Environment]::Exit(0)
'@
    $ways = "hang", "asleep", "start", "silent", "broken", "leave", "back", "busy", "early"
    $stuck = @{}
    [IO.File]::WriteAllText("$stuckRoot\StudioDisplayManager.pid", "1")
    foreach ($way in $ways) {
        [IO.File]::WriteAllText("$stuckRoot\$way.ps1", $stuckTray)
        $stuck[$way] = Start-StudioDisplayScript -Path "$stuckRoot\$way.ps1" -Sta
        $started.Add($stuck[$way])
    }
    # The service of the brightness keys looks after a tray that is gone. It runs here without anything that has to do with
    # brightness, and with mutexes of its own.
    $keeper = "$stuckRoot\keeper"
    [void][IO.Directory]::CreateDirectory($keeper)
    foreach ($module in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplaySettings.ps1") { Copy-Item -LiteralPath (Join-Path $SourceRoot $module) -Destination $keeper }
    [IO.File]::WriteAllText("$keeper\StudioDisplayHid.ps1", "function Register-WmiEvent { throw 'none' }; function New-BrightnessState { @{} }; function Read-PanelLevel { }; function Invoke-BrightnessCycle { }")
    [IO.File]::WriteAllText("$keeper\StudioDisplayManager.pid", "999999")
    [IO.File]::WriteAllText("$keeper\StudioDisplayManager.ps1", '[IO.File]::AppendAllText("$PSScriptRoot\starts.txt", "$args|")')
    $parts = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "SystemBrightnessMirror.ps1"), [ref]$null, [ref]$null)
    $service = $parts.ParamBlock.Extent.Text + "`n" + (@($parts.EndBlock.Statements | Where-Object { $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst] -or $_.Name -in "Write-Log", "Write-Problem" } | ForEach-Object { $_.Extent.Text }) -join "`n")
    foreach ($pair in @('$mutexName = "', "`$mutexName = `"Test$PID"), @('-Seen $traySeen', "-Seen `$traySeen -MutexName Test$($PID)Tray")) {
        if (-not $service.Contains($pair[0])) { throw "The service no longer contains: $($pair[0])" }
        $service = $service.Replace($pair[0], $pair[1])
    }
    [IO.File]::WriteAllText("$keeper\SystemBrightnessMirror.ps1", "[CmdletBinding()]`n$service")
    $started.Add((Start-StudioDisplayScript -Path "$keeper\SystemBrightnessMirror.ps1" -Arguments "-EnableLogging"))

    # --- the Start menu, written here and read by Windows
    Set-StudioDisplayStartMenuShortcut -Root $root
    $entry = Get-StudioDisplayShortcutPath
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($entry)
    $item = (New-Object -ComObject Shell.Application).Namespace((Split-Path -Parent $entry)).ParseName((Split-Path -Leaf $entry))
    $starterPath = Join-Path $root "Start-StudioDisplayManager.ps1"
    Assert-That "the entry in the Start menu starts the starter, minimized, and asks for the panel" (
        $entry -eq "$Fixture\Microsoft\Windows\Start Menu\Programs\Studio Display.lnk" -and $link.TargetPath -eq (Resolve-StudioDisplayPowerShellExe) -and $link.WindowStyle -eq 7 -and
        $link.Arguments -eq "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$starterPath`" -OpenPanel" -and $link.WorkingDirectory -eq $root) "$entry | $($link.TargetPath) | $($link.Arguments) | $($link.WindowStyle)"
    $appId = $item.ExtendedProperty("System.AppUserModel.ID")
    Assert-That "it has the program's icon and its name for Windows" ($link.IconLocation -eq "$root\StudioDisplay.ico,0" -and $appId -eq "StudioDisplay.XdrWinController") "$($link.IconLocation) | $appId"
    Set-StudioDisplayStartMenuShortcut -Root "C:\Elsewhere"
    $again = (New-Object -ComObject WScript.Shell).CreateShortcut($entry)
    Assert-That "writing it again replaces it" ($again.WorkingDirectory -eq "C:\Elsewhere" -and @(Get-ChildItem -LiteralPath (Split-Path -Parent $entry)).Count -eq 1) $again.WorkingDirectory
    Remove-StudioDisplayStartMenuShortcut
    Remove-StudioDisplayStartMenuShortcut
    Assert-That "it can be removed, also when it is not there any more" (-not [IO.File]::Exists($entry))
    Set-StudioDisplayStartMenuShortcut -Root $root

    # --- the menu of the desktop, in a registry of the test
    $user = [StudioDisplayTest.Api]::LoadRegistry("$Fixture\user.dat")
    $read = {
        $entry = $user.OpenSubKey("Software\Classes\DesktopBackground\Shell\StudioDisplay")
        if (-not $entry) { return "nothing" }
        $command = $entry.OpenSubKey("command")
        "$($entry.GetValue('MUIVerb')) | $($entry.GetValue('Icon')) | $($command.GetValue(''))"
        $command.Dispose(); $entry.Dispose()
    }
    $said = foreach ($time in 1, 2) { Set-StudioDisplayDesktopEntry -Root $root -User $user; & $read; Remove-StudioDisplayDesktopEntry -User $user; Remove-StudioDisplayDesktopEntry -User $user; & $read }
    # and the list of installed apps
    $listed = {
        $entry = $user.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Uninstall\StudioDisplayXdrWinController")
        if (-not $entry) { return "nothing" }
        foreach ($name in "DisplayName", "DisplayVersion", "UninstallString", "DisplayIcon") { $entry.GetValue($name) }
        $entry.GetValueKind("EstimatedSize"); $entry.GetValue("EstimatedSize") -ge 0
        $entry.Dispose()
    }
    $apps = foreach ($version in "0.2.0", "0.3.0") { Set-StudioDisplayUninstallEntry -Root $root -Name "Dropline" -Version $version -User $user; (& $listed) -join " | " }
    $apps += foreach ($time in 1, 2) { Remove-StudioDisplayUninstallEntry -User $user; & $listed }
    $user.Dispose()
    $line = "Dropline | {0} | `"$root\Uninstall.exe`" | $root\StudioDisplay.ico | DWord | True"
    Assert-That "Windows lists it with its version and the program that removes it, and that can be taken back" (($apps -join "; ") -eq "$($line.Replace('{0}', '0.2.0')); $($line.Replace('{0}', '0.3.0')); nothing; nothing") ($apps -join "; ")
    $wanted = "Studio Display | $root\StudioDisplay.ico | `"$env:SystemRoot\explorer.exe`" `"$entry`""
    Assert-That "a right click on the desktop offers the entry of the Start menu, and that can be taken back" (($said -join "; ") -eq "$wanted; nothing; $wanted; nothing") ($said -join "; ")

    # --- the start of WPF
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $errors = New-Object System.Collections.Generic.List[string]
    [System.Windows.Forms.Application]::add_ThreadException({ param($source, $eventArgs) $errors.Add($eventArgs.Exception.Message) }) # as the tray does
    $watch.Restart()
    $scales = Initialize-StudioDisplayShell
    $readyAfter = $loadedAfter + $watch.ElapsedMilliseconds
    $markup = '<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ShowInTaskbar="False" Width="300" Height="200" Left="100" Top="100"><StackPanel><Button x:Name="Button" Content="one"/><TextBlock x:Name="Open" Text="two"/><TextBlock x:Name="Folded" Text="three" Visibility="Collapsed"/></StackPanel></Window>'
    $window = [System.Windows.Markup.XamlReader]::Parse($markup)
    [System.Windows.Forms.Integration.ElementHost]::EnableModelessKeyboardInterop($window)
    $window.Show()
    $window.Dispatcher.Invoke([Action]{ }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
    $shownAfter = $loadedAfter + $watch.ElapsedMilliseconds
    Assert-That "loading the module compiles nothing and does not load WPF" $quiet
    Assert-That "Windows leaves the scaling to the tray, which draws without the graphics driver" ($scales -eq $true -and [System.Windows.Media.RenderOptions]::ProcessRenderMode -eq "SoftwareOnly") "$scales $([System.Windows.Media.RenderOptions]::ProcessRenderMode)"
    $names = @(Get-StudioDisplayWindowsLanguage)
    Assert-That "Windows tells its languages by name" ($names.Count -ge 1 -and -not ($names | Where-Object { $_ -notmatch "^[a-z]{2,3}(-\w+)*$" })) ($names -join ", ")
    Assert-That "the process has the name of the entry in the Start menu" ([StudioDisplayTest.Api]::GetAppId() -eq "StudioDisplay.XdrWinController") ([StudioDisplayTest.Api]::GetAppId())

    $handle = (New-Object System.Windows.Interop.WindowInteropHelper $window).Handle
    $before = [System.Windows.Media.VisualTreeHelper]::GetDpi($window).PixelsPerDip
    $dpi = if ($before -eq 1.5) { 192 } else { 144 }
    [void][StudioDisplayTest.Api]::SendMessage($handle, 0x2E0, [IntPtr](($dpi -shl 16) -bor $dpi), [int[]](200, 200, (200 + 300 * $dpi / 96), (200 + 200 * $dpi / 96))) # WM_DPICHANGED
    $window.Dispatcher.Invoke([Action]{ }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
    Assert-That "a window keeps its size when it moves to a display with another scaling" ([System.Windows.Media.VisualTreeHelper]::GetDpi($window).PixelsPerDip -eq $dpi / 96 -and $window.ActualWidth -eq 300) "$before -> $([System.Windows.Media.VisualTreeHelper]::GetDpi($window).PixelsPerDip), $($window.ActualWidth)"
    $read = foreach ($name in "Open", "Folded") { [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($window.FindName($name)).IsControlElement() }
    Assert-That "a screen reader does not read a text that is folded away" (($read -join " ") -eq "True False") ($read -join " ")

    [void](Initialize-StudioDisplayShell)
    $button = $window.FindName("Button")
    $button.add_Click({ throw "broken handler" })
    $press = [System.Windows.Automation.Provider.IInvokeProvider](New-Object System.Windows.Automation.Peers.ButtonAutomationPeer $button)
    $press.Invoke()
    Wait-For { $errors.Count }
    Assert-That "an error in a window goes to the tray's own handler, once, and ends nothing" ($errors.Count -eq 1 -and $errors[0] -eq "broken handler") ($errors -join " | ")
    $window.Close()
    $second = [System.Windows.Markup.XamlReader]::Parse($markup)
    $second.Show()
    Assert-That "a window opens after the last one was closed" $second.IsVisible
    $second.Close()

    # --- the tray icon
    $names = @{ "FF001122" = "#"; "FFF8F7F5" = "#"; "FFF4A000" = "o"; "00000000" = "." }
    function Get-Picture { # One character for each pixel
        param([System.Drawing.Icon]$Icon)
        $bitmap = $Icon.ToBitmap()
        $rows = for ($y = 0; $y -lt $bitmap.Height; $y++) {
            -join $(for ($x = 0; $x -lt $bitmap.Width; $x++) { $name = $names[$bitmap.GetPixel($x, $y).ToArgb().ToString("X8")]; if ($name) { $name } else { "?" } })
        }
        $bitmap.Dispose()
        $rows
    }
    # The pictures of the design for 16 pixels, as rectangles. "-" is transparent again and "o" the orange of the waiting block.
    $design = [ordered]@{
        "ok 0" = "# 3 1 2 13; # 5 12 4 2; # 9 10 6 6"
        "calm 0" = "# 3 1 2 13; # 5 12 4 2; # 9 10 6 6; - 10 11 4 4"
        "act 0" = "# 3 1 2 2; # 3 11 2 3; # 5 12 4 2; # 9 10 6 6; # 1 4 6 6; o 2 5 4 4"
        "off 0" = "# 3 1 2 2; # 1 4 6 6; - 2 5 4 4; # 3 13 2 1; # 7 13 2 1; # 11 13 2 1"
        "run 24" = "# 3 1 2 4; # 3 5 1 9; # 4 13 11 1"
        "run 25" = "# 3 1 2 9; # 3 10 1 4; # 4 13 11 1"
        "run 74" = "# 3 1 2 13; # 5 13 10 1"
        "run 75" = "# 3 1 2 13; # 5 12 5 2; # 10 13 5 1"
        "run 100" = "# 3 1 2 13; # 5 12 5 2; # 10 13 5 1"
    }
    $wrong = foreach ($name in $design.Keys) {
        $key, $percent = $name.Split(" ")
        $grid = New-Object "char[,]" 16, 16
        for ($y = 0; $y -lt 16; $y++) { for ($x = 0; $x -lt 16; $x++) { $grid[$y, $x] = "." } }
        foreach ($shape in $design[$name] -split "; ") {
            $sign, $left, $top, $width, $height = $shape.Split(" ")
            for ($y = [int]$top; $y -lt [int]$top + [int]$height; $y++) { for ($x = [int]$left; $x -lt [int]$left + [int]$width; $x++) { $grid[$y, $x] = $sign.Replace("-", ".") } }
        }
        $expected = for ($y = 0; $y -lt 16; $y++) { -join (0..15 | ForEach-Object { $grid[$y, $_] }) }
        foreach ($dark in $false, $true) {
            $icon = New-StudioDisplayTrayIcon -Key $key -Size 16 -Percent $percent -Dark:$dark
            $drawn = Get-Picture $icon
            if (($drawn -join "`n") -ne ($expected -join "`n")) { "$name dark=$dark`n$($drawn -join "`n")" }
            $icon.Dispose()
        }
    }
    Assert-That "the icons of 16 pixels are those of the design, light and dark" (-not $wrong) ($wrong -join "`n")

    $wrong = foreach ($size in 16, 20, 24, 28, 32, 36, 40, 48) {
        foreach ($key in "ok", "run", "act", "fail", "off", "calm") {
            $outside = Get-StudioDisplayTrayIconShapes -Key $key -Size $size -Percent 80 | Where-Object { $_[1] -lt 0 -or $_[2] -lt 0 -or $_[3] -lt 1 -or $_[4] -lt 1 -or $_[1] + $_[3] -gt $size -or $_[2] + $_[4] -gt $size }
            $icon = New-StudioDisplayTrayIcon -Key $key -Size $size -Percent 80 -Dark
            if ($outside -or $icon.Width -ne $size -or ($key -ne "fail" -and $size -le 32 -and (Get-Picture $icon) -match "\?")) { "$key $size" }
            $icon.Dispose()
        }
    }
    Assert-That "in every size an icon is sharp and lies inside its square" (-not $wrong) ($wrong -join ", ")

    # The cross is the only shape with a soft edge. A soft pixel has the same red as the others and is only less opaque.
    $icon = New-StudioDisplayTrayIcon -Key fail -Size 32
    $bitmap = $icon.ToBitmap()
    $soft = $solid = $dirty = 0
    for ($y = 0; $y -lt 32; $y++) {
        for ($x = 0; $x -lt 16; $x++) {
            $color = $bitmap.GetPixel($x, $y)
            if ($color.R -lt 200 -or $color.A -lt 64) { continue }
            if ($color.A -eq 255) { $solid++ } else { $soft++ }
            if ([Math]::Abs($color.R - 255) + [Math]::Abs($color.G - 81) + [Math]::Abs($color.B - 77) -gt 12) { $dirty++ }
        }
    }
    $dark = 0
    for ($y = 0; $y -lt 32; $y++) { for ($x = 0; $x -lt 16; $x++) { $color = $bitmap.GetPixel($x, $y); if ($color.A -gt 0 -and $color.A -lt 255 -and $color.R -lt 200) { $dark++ } } }
    Assert-That "the red cross has soft edges without a dark rim" ($solid -gt 60 -and $soft -gt 10 -and $dirty -eq 0 -and $dark -eq 0) "solid=$solid soft=$soft dirty=$dirty dark=$dark"
    $bitmap.Dispose()
    $icon.Dispose()

    $self = [Diagnostics.Process]::GetCurrentProcess().Handle
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    $handles = foreach ($kind in 0, 1) { [StudioDisplayTest.Api]::GetGuiResources($self, $kind) }
    for ($i = 0; $i -lt 60; $i++) { (New-StudioDisplayTrayIcon -Key act -Size 20).Dispose() }
    $left = foreach ($kind in 0, 1) { [StudioDisplayTest.Api]::GetGuiResources($self, $kind) }
    Assert-That "a disposed icon leaves nothing behind" ($left[0] -le $handles[0] + 5 -and $left[1] -le $handles[1] + 5) "$($handles -join '/') -> $($left -join '/')"
    Assert-That "without a taskbar the size of an icon comes from the scaling of Windows" ((Get-StudioDisplayTrayIconSize) -ge 16) (Get-StudioDisplayTrayIconSize)

    # An icon that Windows does not know. It gets only the window that .NET would create for it.
    $notifyIcon = New-Object System.Windows.Forms.NotifyIcon
    $native = [System.Windows.Forms.NotifyIcon].GetField("window", [Reflection.BindingFlags]"Instance, NonPublic").GetValue($notifyIcon)
    $native.CreateHandle((New-Object System.Windows.Forms.CreateParams))
    $name = Get-StudioDisplayTrayIconName -NotifyIcon $notifyIcon
    Assert-That "the window and the number of a tray icon can be read" ($name.Window -ne [IntPtr]::Zero -and $name.Window -eq $native.Handle -and $name.Id -gt 0) "$($name.Window) $($name.Id)"
    Assert-That "an icon that Windows does not show has no place and gets no focus" ($null -eq (Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon) -and -not (Set-StudioDisplayTrayIconFocus -NotifyIcon $notifyIcon))
    # What Windows keeps of each icon: the program, the number that it has given it, and whether the user has dragged it onto the taskbar.
    $user = [StudioDisplayTest.Api]::LoadRegistry("$Fixture\icons.dat")
    $powershell = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
    $keep = { param([string]$Name, [string]$Path, [int]$Number, $Out) $key = $user.CreateSubKey("Control Panel\NotifyIconSettings\$Name"); $key.SetValue("ExecutablePath", $Path); $key.SetValue("UID", $Number); if ($null -ne $Out) { $key.SetValue("IsPromoted", $Out) }; $key.Dispose() }
    $out = @(Test-StudioDisplayTrayIconOut -NotifyIcon $notifyIcon -User $user)
    & $keep "1" "C:\Program Files\Other\other.exe" $name.Id 1
    & $keep "2" $powershell ($name.Id + 1) 1
    $out += Test-StudioDisplayTrayIconOut -NotifyIcon $notifyIcon -User $user
    foreach ($value in $null, 1, 0) { & $keep "3" $powershell $name.Id $value; $out += Test-StudioDisplayTrayIconOut -NotifyIcon $notifyIcon -User $user }
    $user.Dispose()
    Assert-That "whether the icon stands on the taskbar comes from what Windows keeps of it, and not of another program or icon" ("$out" -eq "False False False True False") "$out"
    $native.DestroyHandle()

    # --- the icon of the program
    function Get-IconPart { # The pictures in an icon file: size and pixels
        param([byte[]]$File)
        for ($i = 0; $i -lt [BitConverter]::ToInt16($File, 4); $i++) {
            $at = 6 + 16 * $i
            $content = New-Object byte[] ([BitConverter]::ToInt32($File, $at + 8))
            [Array]::Copy($File, [BitConverter]::ToInt32($File, $at + 12), $content, 0, $content.Length)
            $size = $File[$at]
            if ($size -eq 0) { # 256 pixels as a PNG, which every Windows may pack in its own way
                $picture = New-Object System.Drawing.Bitmap (New-Object IO.MemoryStream (, $content))
                $size = $picture.Width
                $pixels = $picture.LockBits((New-Object System.Drawing.Rectangle 0, 0, $size, $size), "ReadOnly", "Format32bppArgb")
                $content = New-Object byte[] (4 * $size * $size)
                [Runtime.InteropServices.Marshal]::Copy($pixels.Scan0, $content, 0, $content.Length)
                $picture.UnlockBits($pixels)
            }
            [pscustomobject]@{ Size = [int]$size; Content = [Convert]::ToBase64String($content) }
        }
    }
    $iconPath = Join-Path $SourceRoot "StudioDisplay.ico"
    $kept = @(Get-IconPart ([IO.File]::ReadAllBytes($iconPath)))
    $drawn = @(Get-IconPart (Get-AppIconFile))
    $different = @(for ($i = 0; $i -lt $drawn.Count; $i++) { if ($kept[$i].Size -ne $appIconSizes[$i] -or $kept[$i].Content -ne $drawn[$i].Content) { $appIconSizes[$i] } })
    Assert-That "StudioDisplay.ico has every size from 16 to 256, each drawn for itself" ($kept.Count -eq $appIconSizes.Count -and $different.Count -eq 0) "$($kept.Size -join ',') different: $($different -join ',')"
    $fromFile = New-Object System.Drawing.Icon $iconPath, 32, 32
    $decoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create((New-Object Uri $iconPath), "None", "OnLoad")
    Assert-That "Windows Forms and WPF can read it" ($fromFile.Width -eq 32 -and $decoder.Frames.Count -eq $appIconSizes.Count) "$($fromFile.Width) $($decoder.Frames.Count)"
    $fromFile.Dispose()

    # --- what Windows says
    $before = [Diagnostics.Process]::GetCurrentProcess().WorkingSet64
    Clear-StudioDisplayMemory
    $after = [Diagnostics.Process]::GetCurrentProcess().WorkingSet64
    Assert-That "Windows gets the memory back that nobody uses" ($after -lt $before / 2) ("{0:n0} MB, then {1:n0} MB" -f ($before / 1MB), ($after / 1MB))

    $answers = foreach ($test in "Test-StudioDisplayDarkTaskbar", "Test-StudioDisplayDarkApps", "Test-StudioDisplayHighContrast", "Test-StudioDisplayReducedMotion", "Test-StudioDisplayLidPresent") { & $test }
    Assert-That "every question to Windows has the answer yes or no" (@($answers).Count -eq 5 -and -not ($answers | Where-Object { $_ -isnot [bool] })) ($answers -join ",")
    $contrast = $false
    function Test-StudioDisplayHighContrast { $contrast }
    function Get-StudioDisplayPersonalization { param($Name) $setting[$Name] }
    $seen = foreach ($setting in @{ SystemUsesLightTheme = 0; AppsUseLightTheme = 1 }, @{ SystemUsesLightTheme = 1; AppsUseLightTheme = 0 }, @{ }) { "$(Test-StudioDisplayDarkTaskbar) $(Test-StudioDisplayDarkApps)" }
    Assert-That "the taskbar and the programs each have their own colour, and light is the usual one" (($seen -join ", ") -eq "True False, False True, False False") ($seen -join ", ")
    $contrast = $true
    $setting = @{ SystemUsesLightTheme = 0 }
    $ground = [System.Drawing.SystemColors]::Window.GetBrightness()
    Assert-That "with a contrast theme its own colours decide" ((Test-StudioDisplayDarkTaskbar) -eq ($ground -lt 0.5)) "ground $ground"
    . (Join-Path $SourceRoot "StudioDisplayShell.ps1")

    $calls = New-Object System.Collections.Generic.List[string]
    $windowsFolder = $env:SystemRoot
    $env:SystemRoot = "C:\No Windows here"
    function Start-Process { param([string]$FilePath, [string[]]$ArgumentList, $WindowStyle, [switch]$PassThru) $calls.Add("$FilePath $ArgumentList") }
    try { Restart-StudioDisplayWindows | Out-Null }
    finally { $env:SystemRoot = $windowsFolder; Remove-Item -LiteralPath Function:\Start-Process }
    Assert-That "Windows is asked once to restart and may refuse for unsaved work" (($calls -join "; ") -eq "C:\No Windows here\System32\shutdown.exe /r /t 0") ($calls -join "; ")

    # --- messages from the brightness keys and from Windows
    $steps = New-Object System.Collections.Generic.List[string]
    $changes = New-Object System.Collections.Generic.List[int]
    $thread = [Threading.Thread]::CurrentThread.ManagedThreadId
    $keys = New-StudioDisplayKeyWindow -Arrived { param($To, $Control) $steps.Add("$To/$Control$(if ([Threading.Thread]::CurrentThread.ManagedThreadId -ne $thread) { ' other thread' })") } -Changed { $changes.Add($thread) }
    $handle = [StudioDisplayTest.Api]::FindWindow([NullString]::Value, "StudioDisplayKeyNotice")
    Assert-That "the programs of the keys find the tray's window by its title, and nobody sees it" ($handle -ne [IntPtr]::Zero -and $handle -eq $keys.Handle -and -not [StudioDisplayTest.Api]::IsWindowVisible($handle)) "$handle $($keys.Handle)"
    $notice = [StudioDisplayTest.Api]::RegisterWindowMessage("StudioDisplayKeyNotice")
    foreach ($pair in @(65, 1), @(101, 1), @(-1, 2), @(-2, 1), @(0, 2), @(50, 0), @(50, 3), @(100, 1)) { [void][StudioDisplayTest.Api]::PostMessage($handle, $notice, [IntPtr]$pair[0], [IntPtr]$pair[1]) }
    Wait-For { $steps.Count -ge 4 }
    Assert-That "every step arrives in order on the tray's thread, and nonsense does not" (($steps -join " ") -eq "65/1 -1/2 0/2 100/1") ($steps -join " ")
    Assert-That "a key press is not a change of Windows" ($changes.Count -eq 0) $changes.Count
    foreach ($message in 0x1A, 0x1A, 0x15, 0x31A, 0x7E, 0x1A) { [void][StudioDisplayTest.Api]::SendMessage($handle, $message, [IntPtr]::Zero, [IntPtr]::Zero) }
    $during = $changes.Count
    Wait-For { $changes.Count }
    Wait-For { $false } -Milliseconds 100
    $once = $changes.Count
    [void][StudioDisplayTest.Api]::SendMessage($handle, 0x2E0, [IntPtr]((144 -shl 16) -bor 144), [int[]](0, 0, 0, 0))
    Wait-For { $changes.Count -gt $once }
    Assert-That "a change of colours that Windows reports many times counts once, and Windows does not wait for it" ($during -eq 0 -and $once -eq 1 -and $changes.Count -eq 2) "$during $once $($changes.Count)"
    $filter = [StudioDisplayTest.Api]::ChangeFilter($handle, "StudioDisplayKeyNotice", 1), [StudioDisplayTest.Api]::ChangeFilter($handle, "TaskbarCreated", 2), [StudioDisplayTest.Api]::ChangeFilter($handle, "StudioDisplayTest", 1)
    Assert-That "a tray with administrator rights hears of the keys and of a new taskbar, and of nothing else" (($filter -join " ") -eq "1 3 0") ($filter -join " ")
    $keys.Dispose()
    Assert-That "the window is gone when it is disposed" ([StudioDisplayTest.Api]::FindWindow([NullString]::Value, "StudioDisplayKeyNotice") -eq [IntPtr]::Zero)
    $errors.Clear()
    $keys = New-StudioDisplayKeyWindow -Arrived { throw "broken step" }
    [void][StudioDisplayTest.Api]::PostMessage($keys.Handle, $notice, [IntPtr]5, [IntPtr]1)
    Wait-For { $errors.Count }
    $keys.Dispose()
    Assert-That "an error after a key press goes to the tray's own handler" (($errors -join "; ") -eq "broken step") ($errors -join "; ")

    # --- notices. Only stand-ins are asked to show one.
    $balloons = New-Object System.Collections.Generic.List[string]
    $tray = New-Object psobject | Add-Member -MemberType ScriptMethod -Name ShowBalloonTip -Value { param($Time, $Title, $Text, $Icon) $balloons.Add("$Title | $Text | $Icon") } -PassThru
    $done = New-Object System.Collections.Generic.List[string]
    $invoke = { param($Do, $Value) $done.Add("$Do $Value$(if ([Threading.Thread]::CurrentThread.ManagedThreadId -ne $thread) { ' other thread' })") }

    $studioDisplayAppId = "StudioDisplay.Test$([Guid]::NewGuid().ToString('N'))" # Nobody has registered this name.
    $watch.Restart()
    $clickable = Show-StudioDisplayToast -NotifyIcon $tray -Title "Title" -Text "Click here" -PlainText "Open the panel" -Key auto -Invoke $invoke
    $firstNotice = $watch.ElapsedMilliseconds
    Assert-That "without the entry in the Start menu a balloon says it, with words that fit" ($clickable -eq $false -and ($balloons -join "; ") -eq "Title | Open the panel | None") "$clickable $($balloons -join '; ')"
    $balloons.Clear()

    $shown = New-Object System.Collections.Generic.List[object]
    $hidden = New-Object System.Collections.Generic.List[object]
    $removed = New-Object System.Collections.Generic.List[string]
    $setting = "Enabled"
    function New-StudioDisplayToastNotifier {
        $notifier = New-Object psobject -Property @{ Setting = $setting }
        $notifier | Add-Member -MemberType ScriptMethod -Name Show -Value { param($Toast) if ($shown.Count -ge 9) { throw "full" }; $shown.Add($Toast) }
        $notifier | Add-Member -MemberType ScriptMethod -Name Hide -Value { param($Toast) $hidden.Add($Toast) } -PassThru
    }
    function Remove-StudioDisplayToastHistory { param($Toast) $removed.Add("$($Toast.Tag)/$($Toast.Group)") }
    $watch.Restart()
    $clickable = Show-StudioDisplayToast -NotifyIcon $tray -Title "5K60 & <HDR>" -Text "`"Click`" 'here' $([char]0x4FEE)" -PlainText "Open the panel" -Key auto -Invoke $invoke
    $nextNotice = $watch.ElapsedMilliseconds
    $texts = if ($shown.Count) { ([xml]$shown[0].Content.GetXml()).toast.visual.binding.text -join " | " }
    Assert-That "with the entry the notice comes from this program and can be clicked" ($clickable -eq $true -and $shown.Count -eq 1 -and $balloons.Count -eq 0) "$clickable $($shown.Count) $($balloons -join '; ')"
    Assert-That "it says exactly what it was given" ($texts -eq "5K60 & <HDR> | `"Click`" 'here' $([char]0x4FEE)") $texts
    Assert-That "it does not outlive a restart" ($shown[0].ExpiresOnReboot -eq $true)

    # What Windows does with a click, on a thread of its own
    function Send-FromElsewhere { param([string]$Name) $listener = $script:studioDisplayToast.Listener; [void]([Action[object, object]][Delegate]::CreateDelegate([Action[object, object]], $listener, $Name)).BeginInvoke($null, $null, $null, $null) }
    Send-FromElsewhere "Activated"
    Wait-For { $done.Count }
    Assert-That "a click opens on the tray's thread what the notice is about" (($done -join "; ") -eq "note:open auto") ($done -join "; ")
    $done.Clear()
    Send-FromElsewhere "Dismissed"
    Wait-For { $done.Count }
    Assert-That "a notice that is closed or that goes away says so" (($done -join "; ") -eq "note:close auto") ($done -join "; ")
    $done.Clear()

    $listener = $script:studioDisplayToast.Listener
    [void](Show-StudioDisplayToast -NotifyIcon $tray -Title "Second" -Text "Text" -Key done -Invoke $invoke)
    $listener.Dismissed($null, $null)
    Wait-For { $done.Count } -Milliseconds 200
    Assert-That "the next notice takes the place of the last one without a word" ($shown.Count -eq 2 -and $hidden.Count -eq 1 -and $hidden[0] -eq $shown[0] -and ($removed -join ";") -eq "StudioDisplay/StudioDisplay" -and $done.Count -eq 0) "$($shown.Count) $($hidden.Count) $($removed -join ';') $($done -join '; ')"
    Hide-StudioDisplayToast
    Hide-StudioDisplayToast
    Assert-That "it can be taken away, once" ($hidden.Count -eq 2 -and $removed.Count -eq 2) "$($hidden.Count) $($removed.Count)"

    foreach ($setting in "DisabledForApplication", "DisabledForUser") { $clickable = "$clickable $(Show-StudioDisplayToast -NotifyIcon $tray -Title 'No' -Text 'No' -Key done -Invoke $invoke)" }
    Assert-That "nothing appears when the user has switched the notices off" ($clickable -eq "True False False" -and $shown.Count -eq 2 -and $balloons.Count -eq 0) "$clickable $($shown.Count) $($balloons -join '; ')"
    $setting = "Enabled"
    while ($shown.Count -lt 9) { $shown.Add($null) }
    $clickable = Show-StudioDisplayToast -NotifyIcon $tray -Title "Title" -Text "Text" -Key done -Invoke $invoke
    Assert-That "a notice that Windows does not take becomes a balloon" ($clickable -eq $false -and ($balloons -join "; ") -eq "Title | Text | None") "$clickable $($balloons -join '; ')"
    . (Join-Path $SourceRoot "StudioDisplayShell.ps1")

    # --- the request to open the panel
    $request = Join-Path $root "StudioDisplayPanelRequest.json"
    $granted = New-Object System.Collections.Generic.List[string]
    function Grant-StudioDisplayForeground { param([int]$ProcessId) $granted.Add("$ProcessId $([IO.File]::Exists($request))") }
    Assert-That "without a request nothing opens" ("" -ceq (Read-StudioDisplayPanelRequest -Root $root) -and -not (Test-StudioDisplayPanelRequest -Root $root))
    Write-StudioDisplayPanelRequest -Root $root
    $waits = Test-StudioDisplayPanelRequest -Root $root
    $answers = 1..2 | ForEach-Object { "'$(Read-StudioDisplayPanelRequest -Root $root)' $(Test-StudioDisplayPanelRequest -Root $root)" }
    Assert-That "a request counts once, and whoever has made it sees that it was taken" ("$waits $answers" -ceq "True 'panel' False '' False" -and -not [IO.File]::Exists($request)) "$waits $answers"
    $asked = $granted.Count
    Write-StudioDisplayPanelRequest -Root $root -Show guide
    $answers = "$(Read-StudioDisplayPanelRequest -Root $root), $($granted.Count - $asked)"
    Write-StudioDisplayPanelRequest -Root $root -Show guide -Beside -10, 20, 690, 604
    $answers += ", $(Read-StudioDisplayPanelRequest -Root $root)"
    foreach ($show in "guide", "panel") { Write-StudioDisplayPanelRequest -Root $root -Show $show -Beside 1, 2, 3, 4 }
    $answers += ", $(Read-StudioDisplayPanelRequest -Root $root)"
    Assert-That "the guide can be asked for, too, and hears what it must not cover; it needs no focus, and the panel comes before it" ($answers -ceq "guide, 0, guide -10 20 690 604, panel") $answers
    $open = "$(Test-StudioDisplaySetupOpen -Name "StudioDisplaySetupTest$PID")"
    $window = New-Object Threading.Mutex $false, "StudioDisplaySetupTest$PID" # as the setup window makes it, without owning it
    $open += " $(Test-StudioDisplaySetupOpen -Name "StudioDisplaySetupTest$PID")"
    $window.Dispose()
    Assert-That "whether the setup window is there can be seen from outside" ("$open $(Test-StudioDisplaySetupOpen -Name "StudioDisplaySetupTest$PID")" -eq "False True False") $open
    $granted.RemoveRange(1, $granted.Count - 1)
    Set-Content -LiteralPath (Join-Path $root "StudioDisplayManager.pid") -Value $PID
    Write-StudioDisplayPanelRequest -Root $root
    Assert-That "before the request is there, the tray may take the focus, or any program while the tray is starting" (($granted -join "; ") -eq "-1 False; $PID False") ($granted -join "; ")
    $answers = foreach ($case in @(20), @(45), @(-45), @(-2), @(100, "guide"), @(140, "guide")) {
        Write-StudioDisplayStateFile -Path $request -State @{ Version = 1; UpdatedAt = (Get-Date).AddSeconds(-$case[0]).ToString("o"); Show = $case[1] }
        "$(Read-StudioDisplayPanelRequest -Root $root) $([IO.File]::Exists($request))"
    }
    [IO.File]::WriteAllText($request, "{ damaged")
    $answers += "$(Read-StudioDisplayPanelRequest -Root $root) $([IO.File]::Exists($request))"
    Assert-That "a request for the panel that is older than 30 seconds, one for the guide after two minutes, one from the future and a damaged one are removed" (($answers -join "; ") -ceq "panel False;  False;  False; panel False; guide False;  False;  False") ($answers -join "; ")
    Write-StudioDisplayPanelRequest -Root $root
    $lock = New-Object IO.FileStream $request, "Open", "Read", "ReadWrite"
    $locked = Read-StudioDisplayPanelRequest -Root $root
    $lock.Dispose()
    Assert-That "a request that another program holds for a moment counts later, but still once" ($locked -ceq "" -and (Read-StudioDisplayPanelRequest -Root $root) -ceq "panel" -and -not (Read-StudioDisplayPanelRequest -Root $root))
    . (Join-Path $SourceRoot "StudioDisplayShell.ps1")

    # --- the real starter, with a made-up tray, started just as the entry in the Start menu does it
    Remove-Item -LiteralPath (Join-Path $root "StudioDisplayManager.pid")
    $mutex = "StudioDisplayShellTest$PID"
    foreach ($module in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayShell.ps1") { Copy-Item -LiteralPath (Join-Path $SourceRoot $module) -Destination $root }
    [IO.File]::WriteAllText($starterPath, [IO.File]::ReadAllText((Join-Path $SourceRoot "Start-StudioDisplayManager.ps1")).Replace('"StudioDisplayManager"', "`"$mutex`""))
    [IO.File]::WriteAllText((Join-Path $root "StudioDisplayManager.ps1"), "`$held = New-Object System.Threading.Mutex(`$true, '$mutex'); " +
        'Set-Content -LiteralPath (Join-Path $PSScriptRoot "arguments.txt") -Value "$args"; ' +
        'Set-Content -LiteralPath (Join-Path $PSScriptRoot "StudioDisplayManager.pid") -Value $PID; Add-Content -LiteralPath (Join-Path $PSScriptRoot "starts.txt") -Value $PID; Start-Sleep -Seconds 40')
    function Invoke-Starter {
        param([string]$Arguments)
        $process = Start-Process -FilePath $link.TargetPath -ArgumentList $Arguments -WorkingDirectory $Fixture -WindowStyle Hidden -PassThru
        $started.Add($process)
        $null = $process.Handle # keeps the exit code
        $ended = $process.WaitForExit(20000)
        $starts = @(Get-Content -LiteralPath (Join-Path $root "starts.txt") -ErrorAction SilentlyContinue)
        foreach ($id in $starts) { Get-Process -Id $id -ErrorAction SilentlyContinue | ForEach-Object { $started.Add($_) } }
        "$ended $($process.ExitCode), $($starts.Count) started, open=$(Read-StudioDisplayPanelRequest -Root $root)"
    }
    $seen = Invoke-Starter $link.Arguments
    Assert-That "the entry in the Start menu starts the tray and has it open the panel" ($seen -ceq "True 0, 1 started, open=panel") $seen
    $seen = Invoke-Starter $link.Arguments
    Assert-That "while the tray runs, the entry only opens the panel" ($seen -ceq "True 0, 1 started, open=panel") $seen
    $seen = Invoke-Starter $link.Arguments.Replace(" -OpenPanel", "")
    Assert-That "signing in to Windows does not open it" ($seen -ceq "True 0, 1 started, open=") $seen

    # --- a tray that is gone without having left
    $look = { Restore-StudioDisplayTray -Root $root -Seen $table -MutexName $mutex }
    $table = @{}
    $end = {
        $ids = @(Get-Content -LiteralPath (Join-Path $root "starts.txt"))
        Get-Process -Id $ids -ErrorAction SilentlyContinue | Stop-Process -Force
        Wait-For { -not (Test-StudioDisplayMutexHeld -Name $mutex) }
        $ids.Count
    }
    $now = { [Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency }
    $answers = @("$(& $look)") # it runs
    [void](& $end)
    $answers += "$(& $look)" # gone just now
    $table.GoneSince = (& $now) - 11
    $answers += "$(& $look)" # gone for a while
    Wait-For { @(Get-Content -LiteralPath (Join-Path $root "starts.txt") -ErrorAction SilentlyContinue).Count -eq 2 } 15000
    $answers += "$(& $look)"
    $with = [IO.File]::ReadAllText((Join-Path $root "arguments.txt")).Trim()
    $starts = & $end
    $table.GoneSince = (& $now) - 11
    $answers += "$(& $look)" # gone again within ten minutes
    Remove-Item -LiteralPath (Join-Path $root "arguments.txt")
    $table = @{ GoneSince = (& $now) - 3600 }
    $answers += "$(& $look)" # The PC has slept, so nobody knows any more how the display is.
    Wait-For { $(try { @(Get-Content -LiteralPath (Join-Path $root "starts.txt") -ErrorAction Stop).Count -eq 3 -and (Test-StudioDisplayMutexHeld -Name $mutex) } catch { $false }) } 15000
    $with += " | " + [IO.File]::ReadAllText((Join-Path $root "arguments.txt")).Trim()
    [void](& $end)
    Remove-Item -LiteralPath (Join-Path $root "StudioDisplayManager.pid")
    $table = @{ GoneSince = (& $now) - 60 }
    $answers += "$(& $look) $($table.Count)" # it has left
    Assert-That "a tray that is gone without having left is started again, after ten seconds and once in ten minutes" (
        ($answers -join ", ") -eq "False, False, True, False, False, True, False 0" -and $with -eq "-After end -Times 1 | " -and $starts -eq 2) "$($answers -join ', ') | $with | $starts"

    # --- the trays that got stuck
    $read = { param([string]$File) if ([IO.File]::Exists("$stuckRoot\$File")) { ([IO.File]::ReadAllText("$stuckRoot\$File").Trim() -replace "(?m)^[\d :.-]{24}", "") } else { "-" } }
    $wanted = [ordered]@{
        hang = "a tray that does not answer is ended and started again", "next: hang 1 False|", "The tray has not answered for 2 s: step 5. It is ended and started again."
        asleep = "the next one hears that the PC has slept in between", "next: hang 1 False slept|", "The tray has not answered for 2 s: step 5. It is ended and started again."
        start = "so is one that gets stuck while it starts", "next: hang 1 False|", "The tray has not answered for 2 s: starting. It is ended and started again."
        silent = "so is one whose windows wait for ever to be drawn, and it knows whether the repair window was open", "next: drawing 1 True|", "The windows of the tray have not been drawn for 2 s. It is ended and started again."
        broken = "when their drawing has ended with an error, the tray hears of it and starts itself again", "next: drawing 1 False|", "Broken. It is ended and started again."
        leave = "a tray that does not get to its end while it leaves is ended, and that is all", "-", "The tray has not ended by itself: step 5."
        back = "a tray that answers again in time goes on, and the time in which it was stuck does not count as sleep", "ended: '' scales=True stuck=True and 0|", "The tray did not answer for N s: step 5."
        busy = "a tray that is only busy goes on", "ended: ''|", "-"
        early = "the second start in a row does not come at once", "ended: ''|", "-"
    }
    Wait-For { -not @($ways | Where-Object { -not $stuck[$_].HasExited -or ((& $read "$_.txt") -ne $wanted[$_][1]) }) } 25000
    foreach ($way in $ways) {
        $is = "$($stuck[$way].HasExited) $(& $read "$way.txt") $((& $read "$way.log") -replace 'did not answer for \d', 'did not answer for N')"
        Assert-That $wanted[$way][0] ($is -eq "True $($wanted[$way][1]) $($wanted[$way][2])") $is
    }
    Assert-That "a tray that had to be ended while it left is not started again" (-not [IO.File]::Exists("$stuckRoot\StudioDisplayManager.pid"))
    Wait-For { [IO.File]::Exists("$keeper\starts.txt") } 25000
    $is = "$(& $read "keeper\starts.txt") $(([regex]::Matches((& $read "keeper\SystemBrightnessMirror.log"), "The tray was gone without having left\. It is started again\.")).Count)"
    Assert-That "the service of the brightness keys starts a tray that is gone" ($is -eq "-After end -Times 1| 1") "$is $(& $read "keeper\SystemBrightnessMirror.log")"

    Assert-That "the user's own Start menu was left alone" ([IO.File]::GetLastWriteTimeUtc($realEntry) -eq $realEntryBefore)
    Write-Host "The module is loaded after $loadedAfter ms, a window can be opened after $readyAfter ms and the first one is there after $shownAfter ms. The first notice takes $firstNotice ms, the next $nextNotice ms."
}
finally {
    foreach ($process in $started) { if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } }
}

Write-Host "$script:passed passed, $script:failed failed."
exit $(if ($script:failed) { 1 } else { 0 })
