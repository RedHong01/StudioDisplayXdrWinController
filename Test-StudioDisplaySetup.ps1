[CmdletBinding()]
param([string]$SourceRoot, [string]$Pictures)

# Checks the program that people download: it is really built, started and clicked, on an invisible desktop and with a profile
# in a temporary folder. The registry, the tasks, the driver, the tray and the question of Windows are stand-ins, so nothing on
# this PC changes. Exits with 1 when a check fails.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Text;
public static class SetupDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup { public int Size; public string A, Desktop, Title; public int X, Y, W, H, CX, CY, Fill, Flags; public short Show, B; public IntPtr C, In, Out, Err; }
    [StructLayout(LayoutKind.Sequential)] struct Started { public IntPtr Process, Thread; public int ProcessId, ThreadId; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktop(string name, IntPtr a, IntPtr b, int flags, uint access, IntPtr c);
    [DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcess(string program, StringBuilder command, IntPtr a, IntPtr b, bool inherit, int flags, IntPtr environment, string folder, ref Startup startup, out Started started);
    public static IntPtr Create(string name) { return CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero); }
    public static int Start(string desktop, string command) {
        Startup startup = new Startup(); startup.Size = Marshal.SizeOf(startup); startup.Desktop = "winsta0\\" + desktop; Started started;
        return CreateProcess(null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, null, ref startup, out started) ? started.ProcessId : 0;
    }
}
"@

$passed = $failed = 0
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail)
    if ($Condition) { $script:passed++; Write-Host "[PASS] $Name" } else { $script:failed++; Write-Host "[FAIL] $Name | $Detail" }
}

$fixture = Join-Path ([IO.Path]::GetTempPath()) "Studio Display $([char]0x5F20)$([char]0x4E09) O'Neil $PID"
$source = Join-Path $fixture "source"
$utf8 = New-Object Text.UTF8Encoding($true)
$kept = @{}
foreach ($name in "LOCALAPPDATA", "APPDATA", "TEMP", "TMP", "FAKE", "FAKE_PLAN", "FAKE_STOP", "FAKE_REFUSE", "FAKE_TAKES", "FAKE_PICTURES") { $kept[$name] = [Environment]::GetEnvironmentVariable($name) }
$desktop = [IntPtr]::Zero
$started = @()
try {
    [void][IO.Directory]::CreateDirectory("$source\fonts")
    Get-ChildItem -LiteralPath $SourceRoot -File | Where-Object { $_.Name -notlike "Test-*" -or $_.Name -in "Test-StudioDisplayHotplugAutomation.ps1", "Test-StudioDisplayResolutionLadder.ps1" } | Copy-Item -Destination $source
    Get-ChildItem -LiteralPath "$SourceRoot\fonts" -File | Copy-Item -Destination "$source\fonts"

    # --- the stand-ins. A later function of the same name takes the place of the real one.
    function Set-Fake {
        param([string]$File, [string]$Text, [hashtable]$Replace, [switch]$Whole)
        $path = Join-Path $source $File
        $old = [IO.File]::ReadAllText($path).Replace("`r`n", "`n")
        foreach ($pair in $(if ($Replace) { $Replace.GetEnumerator() })) {
            if (-not $old.Contains($pair.Key)) { throw "$File no longer contains: $($pair.Key)" }
            $old = $old.Replace($pair.Key, $pair.Value)
        }
        [IO.File]::WriteAllText($path, $(if ($Whole) { $Text } else { "$old`r`n$Text" }), $utf8)
    }
    $sign = 'function Add-Sign { param([string]$Text) [IO.File]::AppendAllText("$env:FAKE\signs.txt", "$Text,") }'
    Set-Fake "StudioDisplayProcess.ps1" @"
$sign
function Test-StudioDisplayMutexHeld {
    param([string]`$Name)
    if (`$env:FAKE_STOP -eq "repair" -and `$Name -eq "StudioDisplayXdrTargetRefresh") {
        # A repair begins after the first look and takes some seconds.
        [IO.File]::AppendAllText("`$env:FAKE\looks.txt", ".")
        return (New-Object IO.FileInfo "`$env:FAKE\looks.txt").Length -in 2..5
    }
    [IO.File]::Exists("`$env:FAKE\`$Name")
}
function Test-StudioDisplayDriverCertificate { [IO.File]::Exists("`$env:FAKE\certificate") }
function Test-IsAdministrator { [bool]`$env:FAKE_ELEVATED }
function Start-StudioDisplayScript {
    param([string]`$Path, [string[]]`$Arguments = @(), [switch]`$Sta, [switch]`$Elevated, [string]`$ErrorPath)
    if (`$Elevated) {
        Add-Sign "ask"
        if (`$env:FAKE_REFUSE -eq "1" -or (`$env:FAKE_REFUSE -eq "once" -and -not [IO.File]::Exists("`$env:FAKE\refused"))) { [IO.File]::WriteAllText("`$env:FAKE\refused", ""); throw "The operation was canceled by the user." }
        `$env:FAKE_ELEVATED = "1"
    }
    try { Start-Process -FilePath (Resolve-StudioDisplayPowerShellExe) -ArgumentList (@("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "``"`$Path``"") + `$Arguments) -WindowStyle Hidden -PassThru }
    finally { `$env:FAKE_ELEVATED = `$null }
}
function Get-ScheduledTask { param(`$TaskPath, `$TaskName, `$ErrorAction) if ([IO.File]::Exists("`$env:FAKE\task") -and (-not `$TaskName -or `$TaskName -like "*Auto Repair")) { [pscustomobject]@{ TaskName = "Studio Display XDR Win Controller Auto Repair"; State = `$(if ([IO.File]::ReadAllText("`$env:FAKE\task") -eq "off") { `$(if (`$ErrorAction) { "Disabled" } else { 1 }) } else { "Ready" }); Actions = @([pscustomobject]@{ Execute = "powershell.exe"; Arguments = "" }) } } }
function Unregister-ScheduledTask { [CmdletBinding()] param([Parameter(ValueFromPipeline = `$true)]`$Task, [bool]`$Confirm) process { [IO.File]::Delete("`$env:FAKE\task"); Add-Sign "task deleted" } }
function Test-StudioDisplayRepairTask { param(`$Task, `$ScriptPath) [bool]`$Task }
function Remove-ItemProperty { param(`$LiteralPath, `$Name, `$ErrorAction) if (`$Name -like "*Win Controller") { Add-Sign "no autostart" } }
"@
    Set-Fake "StudioDisplayShell.ps1" @'
function Set-StudioDisplayStartMenuShortcut { param($Root) Add-Sign "menu" }
function Set-StudioDisplayDesktopEntry { param($Root) Add-Sign "desktop" }
function Set-StudioDisplayUninstallEntry { param($Root, $Name, $Version) Add-Sign "listed as $Name $Version" }
function Remove-StudioDisplayStartMenuShortcut { Add-Sign "no menu" }
function Remove-StudioDisplayDesktopEntry { Add-Sign "no desktop" }
function Remove-StudioDisplayUninstallEntry { Add-Sign "not listed" }
function Get-StudioDisplayWindowsLanguage { "en-US" }
# The program takes what it is asked for after some seconds, or at once.
function Write-StudioDisplayPanelRequest { param([string]$Root, [string]$Show = "panel", [int[]]$Beside) if ($Beside.Count -ne 4 -or $Beside[2] - $Beside[0] -lt 600 -or $Beside[3] - $Beside[1] -lt 500) { Add-Sign "beside $Beside" }; Add-Sign "show $Show$(if (-not [IO.File]::Exists("$Root\StudioDisplayManager.ps1") -or $Root -notlike "*\Local\*") { ' elsewhere' })"; $script:fakeAsked = [DateTime]::UtcNow; $script:fakeRoot = $Root }
function Test-StudioDisplayPanelRequest { param([string]$Root) $Root -ne $script:fakeRoot -or ([DateTime]::UtcNow - $script:fakeAsked).TotalSeconds -lt [double]$env:FAKE_TAKES }
function Remove-Item { [CmdletBinding()] param([string[]]$LiteralPath, [switch]$Recurse, [switch]$Force) foreach ($path in $LiteralPath) { if ($path -like "HKCU:*") { Add-Sign "no notices" } else { Microsoft.PowerShell.Management\Remove-Item -LiteralPath $path -Recurse:$Recurse -Force:$Force -ErrorAction $ErrorActionPreference } } }
'@
    Set-Fake "StudioDisplayQuiet.ps1" 'function Restore-StudioDisplayMakerNotice { Add-Sign "notices of others back" }'
    Set-Fake "Stop-StudioDisplayManager.ps1" ". `"`$PSScriptRoot\StudioDisplayProcess.ps1`"; Add-Sign 'stop'; if (`$env:FAKE_STOP -eq '1') { exit 1 }; Write-Host 'Studio Display XDR Win Controller stopped.'; exit 0" -Whole
    Set-Fake "Start-StudioDisplayManager.ps1" "param([switch]`$OpenPanel) . `"`$PSScriptRoot\StudioDisplayProcess.ps1`"; if (`$env:FAKE -notlike '*never.fake') { [IO.File]::WriteAllText(`"`$env:FAKE\StudioDisplayManager`", '') }; Add-Sign `"start`$(if (`$OpenPanel) { ' and open' })`"" -Whole
    Set-Fake "Register-StudioDisplayAutoRepairTask.ps1" "param(`$TaskName, `$AppName, `$InstallRoot, `$UserSid, [switch]`$Quiet) . `"`$PSScriptRoot\StudioDisplayProcess.ps1`"; if (`$UserSid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) { exit 5 }; if (`$env:FAKE -like '*foreign.fake') { exit 6 }; [IO.File]::WriteAllText(`"`$env:FAKE\task`", ''); Add-Sign 'task'" -Whole
    Set-Fake "Remove-StudioDisplayLocalSigningCertificate.ps1" ". `"`$PSScriptRoot\StudioDisplayProcess.ps1`"; Add-Sign 'no certificate'; [IO.File]::Delete(`"`$env:FAKE\certificate`")" -Whole
    Set-Fake "Install-StudioDisplayManager.ps1" "" @{ "    Register-AutoStart`n    Remove-StartupShortcuts" = "    Add-Sign 'autostart'" }
    Set-Fake "Uninstall-StudioDisplayTools.ps1" "" @{ '(Join-Path $env:SystemRoot "System32\pnputil.exe")' = '"$env:FAKE\pnputil.cmd"' }
    Set-Fake "StudioDisplaySetup.cs" "" @{
        '"StudioDisplaySetup", out first' = '"StudioDisplaySetupTest" + Path.GetFileName(Environment.GetEnvironmentVariable("FAKE")), out first'
        '"StudioDisplaySetupWindow"' = '"StudioDisplaySetupWindowTest" + Path.GetFileName(Environment.GetEnvironmentVariable("FAKE"))'
    }
    # Presses what the plan says, as soon as the window waits for the user.
    Set-Fake "StudioDisplaySetup.ps1" "" @{ '$service.GetFolder("\").GetTask("Studio Display XDR Win Controller Auto Repair")' = 'Get-ScheduledTask'
        '"StudioDisplaySetupWindow"' = '"StudioDisplaySetupWindowTest$([IO.Path]::GetFileName($env:FAKE))"'; '"$env:SystemRoot\System32\DriverStore\FileRepository"' = '"$env:FAKE\store"'
        '[Environment]::OSVersion.Version.Build -lt 26100' = '$env:FAKE -like "*older.fake"'
        '$setup.Waits.Elapsed.TotalSeconds -ge 20' = '$setup.Waits.Elapsed.TotalSeconds -ge $(if ($env:FAKE -match "(never|stuck)\.fake$") { 1.5 } else { 20 })'
        '[Windows.Threading.Dispatcher]::Run()' = @'
$plan = New-Object Collections.Generic.Queue[string] (, [string[]]$env:FAKE_PLAN.Split(";"))
$hand = New-Object Windows.Threading.DispatcherTimer
$hand.Interval = [TimeSpan]::FromMilliseconds(100)
$hand.add_Tick({
    if ($studioDisplayRepairView.Model.name -ne "$($setup.Phase) $($setup.Said)") { return } # It is being drawn just now.
    $asks = "$($setup.Phase) $([bool]$setup.Waits) $($studioDisplayRepairView.Main.Tag)".Trim()
    if ($asks -ne $script:askLast) {
        $script:askLast = $asks
        [IO.File]::AppendAllText("$env:FAKE\asks.txt", "$asks`r`n")
        if ($setup.Phase -eq "done") { [IO.File]::WriteAllText("$env:FAKE\text.txt", $studioDisplayRepairView.Model.desc) }
    }
    $said = "$($setup.Phase) $($setup.Kind) $($setup.Old)|$($studioDisplayRepairView.Model.title)$(if ($studioDisplayRepairView.Model.next) { ' Windows will ask.' })"
    if ($said -ne $script:saidLast -and $setup.Phase -ne "run") {
        $script:saidLast = $said
        [IO.File]::AppendAllText("$env:FAKE\window.txt", "$said`r`n")
        [IO.File]::WriteAllText("$env:FAKE\text.txt", $studioDisplayRepairView.Model.desc)
        $stop = [Windows.Input.FocusManager]::GetFocusedElement($studioDisplayRepairView.Window)
        [IO.File]::AppendAllText("$env:FAKE\focus.txt", "$($setup.Phase) $($stop.Uid) $([bool]($stop -and $studioDisplayRepairView.Parts.Acts.IsAncestorOf($stop)))`r`n")
    }
    if ($setup.Phase -eq "run") { $script:saidLast = "" }
    if ($setup.Phase -eq "run" -and $setup.Said -ne $script:stepLast) { $script:stepLast = $setup.Said; [IO.File]::AppendAllText("$env:FAKE\steps.txt", "$($setup.Said)`r`n") }
    if ($setup.Phase -eq "run" -or $setup.Waits -or -not $plan.Count) { return }
    $do = $plan.Dequeue()
    if ($do -eq "Alt+F4") { $studioDisplayRepairView.Window.Close(); return }
    if ($do -eq "gone") { [IO.File]::Delete("$env:FAKE\StudioDisplayManager"); return } # The program has been ended meanwhile.
    $control = [StudioDisplayLook.Tree]::Find($studioDisplayRepairView.Parts.Sheet, $do)
    if (-not $control) { [IO.File]::AppendAllText("$env:FAKE\window.txt", "there is no $do`r`n"); Close-Setup; return }
    $control.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent, $control))
})
$hand.Start()
[Windows.Threading.Dispatcher]::Run()
'@ }

    # --- the program
    & "$source\Build-Setup.ps1" -Name "Test-Setup" -OutputFolder "$fixture\dist" | Out-Null
    $setup = Get-ChildItem -LiteralPath "$fixture\dist" -Filter "*.exe"
    $version = [IO.File]::ReadAllText("$source\VERSION").Trim()
    $about = [Diagnostics.FileVersionInfo]::GetVersionInfo($setup.FullName)
    Assert-That "one program is built, with its version and its checksum" (@($setup).Count -eq 1 -and $about.FileVersion -eq "$version.0" -and [IO.File]::ReadAllText("$($setup.FullName).sha256").StartsWith((Get-FileHash -LiteralPath $setup.FullName).Hash.ToLowerInvariant())) "$($setup.Name) $($about.FileVersion)"

    $desktopName = "StudioDisplaySetupTest$PID"
    $desktop = [SetupDesktop]::Create($desktopName)
    function Start-Case {
        param([string]$Name, [string]$Plan, [scriptblock]$Prepare, [string]$Program = $setup.FullName, [hashtable]$With = @{}, [string]$Profile = $Name)
        $case = @{ Name = $Name; Root = "$fixture\$Profile"; Fake = "$fixture\$Name.fake"; Install = "$fixture\$Profile\Local\StudioDisplayTools\StudioDisplayManager" }
        foreach ($folder in "$($case.Root)\Local", "$($case.Root)\Roaming", "$($case.Root)\Temp", $case.Fake) { [void][IO.Directory]::CreateDirectory($folder) }
        [IO.File]::WriteAllText("$($case.Fake)\pnputil.cmd", "@echo off`r`necho %* >> `"%FAKE%\pnputil.txt`"`r`nif `"%1`"==`"/enum-drivers`" if exist `"%FAKE%\store`" if not exist `"%FAKE%\gone`" (echo Published Name: oem7.inf& echo Original Name: other.inf& echo Published Name: oem77.inf& echo Original Name: studiodisplayxdrbootcampstylemonitor.inf)`r`nif `"%1`"==`"/delete-driver`" echo x > `"%FAKE%\gone`"`r`nexit /b 0`r`n", [Text.Encoding]::ASCII)
        if ($Prepare) { & $Prepare $case }
        $env:LOCALAPPDATA = "$($case.Root)\Local"; $env:APPDATA = "$($case.Root)\Roaming"; $env:TEMP = $env:TMP = "$($case.Root)\Temp"
        $env:FAKE = $case.Fake; $env:FAKE_PLAN = $Plan; $env:FAKE_STOP = $With.Stop; $env:FAKE_REFUSE = $With.Refuse; $env:FAKE_TAKES = $With.Takes
        $case.Id = [SetupDesktop]::Start($desktopName, "`"$Program`"")
        $script:started += $case.Id
        $case
    }
    function Complete-Case {
        param([hashtable]$Case, [int]$Seconds = 40)
        $until = [DateTime]::UtcNow.AddSeconds($Seconds)
        while ([DateTime]::UtcNow -lt $until -and ((Get-Process -Id $Case.Id -ErrorAction SilentlyContinue) -or @(Get-ChildItem -LiteralPath "$($Case.Root)\Temp" -Directory | Where-Object { $_.Name -match "^StudioDisplaySetup-\w{32}$" }).Count)) { Start-Sleep -Milliseconds 200 }
        $read = { param([string]$File) if ([IO.File]::Exists("$($Case.Fake)\$File")) { [IO.File]::ReadAllText("$($Case.Fake)\$File").Trim(" ,`r`n".ToCharArray()) -replace "\r?\n", " / " } else { "" } }
        $Case.Window = & $read "window.txt"; $Case.Signs = & $read "signs.txt"; $Case.Driver = (& $read "pnputil.txt") -replace " +/ ", " / "; $Case.Text = & $read "text.txt"; $Case.Focus = & $read "focus.txt"; $Case.Steps = & $read "steps.txt"; $Case.Asks = & $read "asks.txt"
        $Case.Left = @(Get-ChildItem -LiteralPath "$($Case.Root)\Temp" -Directory -Filter "StudioDisplaySetup-*" | Where-Object { $_.Name -ne "StudioDisplaySetup-logs" }).Count
        $Case.All = "$($Case.Window) | $($Case.Signs) | left $($Case.Left)"
    }
    $old = { param($Case) [void][IO.Directory]::CreateDirectory("$($Case.Install)\reports"); foreach ($pair in @("StudioDisplayManager.ps1", "old"), @("StudioDisplaySettings.json", '{ "KeyStep": 2 }'), @("BrightnessKeyBridge.log", "old"), @("reports\x.log", "old")) { [IO.File]::WriteAllText("$($Case.Install)\$($pair[0])", $pair[1]) } }

    $first = Start-Case "first" "setup:go;setup:open"
    $update = Start-Case "update" "setup:go;win:close" $old
    $busy = Start-Case "busy" "setup:go;win:close" { param($Case) & $old $Case; [IO.File]::WriteAllText("$($Case.Fake)\StudioDisplayXdrTargetRefresh", "") }
    $stays = Start-Case "stays" "setup:go;win:close" $old -With @{ Stop = "1" }
    $refused = Start-Case "refused" "setup:go;win:close" -With @{ Refuse = "1" }
    $cancel = Start-Case "cancel" "win:close"
    $keys = Start-Case "keys" "Alt+F4"
    $older = Start-Case "older" "win:close"
    $begins = Start-Case "begins" "setup:go;win:close" $old -With @{ Stop = "repair" }
    $foreign = Start-Case "foreign" "setup:go;win:close"
    $disabled = Start-Case "disabled" "setup:go;win:close" { param($Case) & $old $Case; [IO.File]::WriteAllText("$($Case.Fake)\task", "off") }
    $locked = Start-Case "locked" "setup:go;win:close" { param($Case) & $old $Case; $Case.File = [IO.File]::Open("$($Case.Install)\StudioDisplayManager.ps1", "Open", "Read", "None") }
    foreach ($case in $first, $update, $busy, $stays, $refused, $cancel, $keys, $older, $begins, $foreign, $disabled, $locked) { Complete-Case $case }
    $locked.File.Dispose()
    $listed = "listed as Dropline $version"
    Assert-That "a first installation asks once, brings everything, shows where the icon is and opens the panel" ($first.All -eq "ask install |Install Dropline Windows will ask. / done install |Dropline is installed | stop,ask,task,menu,desktop,$listed,autostart,start,show guide,show panel | left 0") $first.All
    $have = @(Get-ChildItem -LiteralPath $first.Install -Recurse -File).Count
    Assert-That "its files are there, with the program that removes them and both licences" ($have -gt 60 -and [IO.File]::Exists("$($first.Install)\Uninstall.exe") -and [IO.File]::Exists("$($first.Install)\LICENSE") -and [IO.File]::Exists("$($first.Install)\fonts\OFL.txt")) "$have files"
    Assert-That "it does not speak of an old version that has to be stopped" ($first.Steps -notlike "*stop*") $first.Steps
    Assert-That "on a Windows that does not tell about HDR nothing is installed" ($older.All -eq "ask install |Dropline needs Windows 11 24H2 |  | left 0" -and -not [IO.Directory]::Exists($older.Install)) $older.All
    Assert-That "a repair that begins meanwhile is waited for, and the window says so" ($begins.Window -like "*done update 0.1.x|Dropline is installed" -and $begins.Steps -like "*repair*" -and $begins.Signs -like "stop,stop,*") "$($begins.All) | $($begins.Steps)"
    Assert-That "whoever gives the password of another account hears what automatic repair needs" ($foreign.Signs -notlike "*task,*" -and $foreign.Text -eq "It does not repair by itself: your own Windows account must be an administrator for that. Everything else works.") "$($foreign.All) $($foreign.Text)"
    Assert-That "for a task that the user has disabled, no question is announced, and the window says that nothing is repaired" ($disabled.Window -eq "ask update 0.1.x|Update to $version / done update 0.1.x|Dropline is installed" -and $disabled.Steps -notlike "*permission*" -and
        $disabled.Signs -notlike "*ask*" -and $disabled.Text -like "It has no permission yet, *") "$($disabled.All) $($disabled.Steps) $($disabled.Text)"
    Assert-That "an update replaces the files and leaves the settings and the reports" ($update.All -eq "ask update 0.1.x|Update to $version Windows will ask. / done update 0.1.x|Dropline is installed | stop,ask,task,menu,desktop,$listed,autostart,start,show guide | left 0" -and
        [IO.File]::ReadAllText("$($update.Install)\StudioDisplaySettings.json") -eq '{ "KeyStep": 2 }' -and [IO.File]::Exists("$($update.Install)\reports\x.log") -and -not [IO.File]::Exists("$($update.Install)\BrightnessKeyBridge.log") -and (Get-Item -LiteralPath "$($update.Install)\StudioDisplayManager.ps1").Length -gt 1000) $update.All
    Assert-That "nothing changes while a repair is running" ($busy.All -eq "ask update 0.1.x|Update to $version Windows will ask. / failed update 0.1.x|The external display is being repaired |  | left 0" -and [IO.File]::ReadAllText("$($busy.Install)\StudioDisplayManager.ps1") -eq "old") $busy.All
    Assert-That "nor when the old version cannot be stopped" ($stays.All -eq "ask update 0.1.x|Update to $version Windows will ask. / failed update 0.1.x|The present version could not be stopped | stop | left 0" -and [IO.File]::ReadAllText("$($stays.Install)\StudioDisplayManager.ps1") -eq "old") $stays.All
    Assert-That "without the permission everything else is installed" ($refused.All -eq "ask install |Install Dropline Windows will ask. / done install |Dropline is installed | stop,ask,menu,desktop,$listed,autostart,start,show guide | left 0") $refused.All
    Assert-That "a file that another program holds is named, and what to do is said in full" ($locked.Window -like "*failed update 0.1.x|A file is in use" -and $locked.Text -eq "StudioDisplayManager.ps1 could not be replaced. Dropline is stopped and only partly updated. Close the program that uses this file, or wait a moment, and try again.") "$($locked.Window) $($locked.Text)"
    Assert-That "the keyboard begins at the harmless button and not at the close box" ($first.Focus -like "ask win:close True*") $first.Focus
    Assert-That "whoever cancels gets nothing" ($cancel.All -eq "ask install |Install Dropline Windows will ask. |  | left 0" -and -not [IO.Directory]::Exists($cancel.Install)) $cancel.All
    Assert-That "Alt+F4 does the same, and nothing of the program stays behind" ($keys.All -eq $cancel.All -and -not (Get-Process -Id $keys.Id -ErrorAction SilentlyContinue)) $keys.All

    # --- the program needs some seconds for its windows, or does not answer at all
    $slow = Start-Case "slow" "setup:go;setup:open" -With @{ Takes = "1.2" }
    $never = Start-Case "never" "setup:go;setup:open;win:close" -With @{ Takes = "99" }
    $stuck = Start-Case "stuck" "setup:go;setup:open;win:close" -With @{ Takes = "99" }
    $ended = Start-Case "ended" "setup:go;gone;setup:open"
    foreach ($case in $slow, $never, $stuck, $ended) { Complete-Case $case }
    Assert-That "the window says that it is installed when the program is ready, and it stays until the panel is there" ($slow.Asks -like "ask False setup:go / run False* / run True / done False setup:open / done True*" -and $slow.Asks -notlike "*done True / done False setup:open*" -and $slow.Signs -like "*,start,show guide,show panel") "$($slow.Asks) | $($slow.Signs)"
    $again = "* / run True / done False setup:open / done True / done False setup:open"
    Assert-That "it does not wait for ever, and then says that the program has not started" ($never.Asks -like $again -and $never.Text -eq "It has not started yet. Choose $([char]0x201C)Open panel$([char]0x201D), or sign in to Windows again." -and $never.Signs -like "*,start,show guide,*start*") "$($never.Asks) | $($never.Text) | $($never.Signs)"
    Assert-That "it does not say so of a program that runs and only does not answer" ($stuck.Asks -like $again -and $stuck.Text -like "Its icon is at the right end of the taskbar.*") "$($stuck.Asks) | $($stuck.Text)"
    Assert-That "a program that has been ended meanwhile is started again" ($ended.Signs -match ",start,show guide,(start,show panel|show panel,start)$") $ended.Signs

    # --- again, and away. Each of these goes on with a profile from above.
    $keep = { param($From) { param($Case) if ([IO.File]::Exists("$fixture\$From.fake\task")) { Copy-Item -LiteralPath "$fixture\$From.fake\task" -Destination $Case.Fake } }.GetNewClosure() }
    $same = Start-Case "same" "setup:go;win:close" (& $keep "refused") -Profile "refused"
    $away = Start-Case "away" "setup:go;win:close" (& $keep "first") -Program "$($first.Install)\Uninstall.exe" -Profile "first"
    $newer = Start-Case "newer" "setup:go;win:close" { param($Case) & (& $keep "update") $Case; [IO.File]::WriteAllText("$($Case.Install)\VERSION", "0.1.99") } -Profile "update"
    foreach ($case in $same, $away, $newer) { Complete-Case $case }
    Assert-That "the same version can be installed again, and the permission given now" ($same.All -eq "ask same $version|Install $version again Windows will ask. / done same $version|Dropline is installed | stop,ask,task,menu,desktop,$listed,autostart,start,show guide | left 0") $same.All
    Assert-That "with the permission given before, Windows does not ask, and nor does the window say so" ($newer.Steps -notlike "*permission*" -and $newer.All -eq "ask update 0.1.99|Update to $version / done update 0.1.99|Dropline is installed | stop,menu,desktop,$listed,autostart,start,show guide | left 0") $newer.All
    $gone = "stop,ask,task deleted,no autostart,no menu,no desktop,not listed,notices of others back,no notices"
    Assert-That "removing it asks once and leaves nothing behind" ($away.All -eq "ask remove |Remove Dropline? Windows will ask. / done remove |Dropline has been removed | $gone | left 0" -and -not [IO.Directory]::Exists("$($away.Root)\Local\StudioDisplayTools") -and -not [IO.Directory]::Exists("$($away.Root)\Temp\StudioDisplaySetup-logs") -and $away.Driver -notlike "*delete*") "$($away.All) $($away.Driver)"
    $store = { param($From) { param($Case) & (& $keep $From) $Case; [IO.File]::WriteAllText("$($Case.Fake)\certificate", ""); [void][IO.Directory]::CreateDirectory("$($Case.Fake)\store\studiodisplayxdrbootcampstylemonitor.inf_amd64_1") }.GetNewClosure() }
    # The first answer to Windows is No, so nothing is removed. Then it is asked again.
    $driver = Start-Case "driver" "setup:go;driver:drop;setup:go;win:close" (& $store "update") -Program "$($update.Install)\Uninstall.exe" -Profile "update" -With @{ Refuse = "once" }
    $stay = Start-Case "stay" "setup:go;driver:keep;win:close" (& $store "same") -Program "$($same.Install)\Uninstall.exe" -Profile "refused"
    foreach ($case in $driver, $stay) { Complete-Case $case }
    Assert-That "without the permission nothing is removed, and with it the driver, too, but only on request and only this one" ($driver.Window -eq "ask remove |Remove Dropline? Windows will ask. / driver remove |Remove the driver of the external display, too? / failed remove |Dropline is still installed / done remove |Dropline has been removed" -and
        $driver.Signs -eq "stop,ask,$($gone.Replace("task deleted,", "task deleted,no certificate,"))" -and $driver.Text -eq "The app, its settings and its logs are deleted." -and
        ([regex]::Matches($driver.Driver, "/delete-driver [^/]+/uninstall").Value.Trim() -join ", ") -eq "/delete-driver oem77.inf /uninstall" -and -not [IO.Directory]::Exists("$($driver.Root)\Local\StudioDisplayTools")) "$($driver.All) $($driver.Driver) $($driver.Text)"
    Assert-That "a driver that stays is named, and the keyboard begins at the button that keeps it" ($stay.Text -eq "The driver of the external display and its certificate stay, so 5K60 remains available." -and $stay.Driver -notlike "*delete*" -and $stay.Focus -like "*driver driver:keep True*") "$($stay.All) $($stay.Driver) $($stay.Text) $($stay.Focus)"
    # Only a certificate is there that the user cannot or does not want to remove: it is named, and the program goes all the same.
    $lone = Start-Case "lone" "setup:go;win:close" { param($Case) [IO.File]::WriteAllText("$($Case.Fake)\certificate", "") } -Program "$($begins.Install)\Uninstall.exe" -Profile "begins" -With @{ Refuse = "1" }
    # The script is started by hand in the installed folder.
    $env:LOCALAPPDATA = "$fixture\foreign\Local"; $env:APPDATA = "$fixture\foreign\Roaming"; $env:FAKE = "$fixture\hand.fake"; $env:FAKE_STOP = $env:FAKE_REFUSE = $null
    [void][IO.Directory]::CreateDirectory($env:FAKE)
    Copy-Item -LiteralPath "$($foreign.Fake)\pnputil.cmd" -Destination $env:FAKE
    $hand = Start-Process -FilePath "powershell.exe" -ArgumentList "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", ".\Uninstall-StudioDisplayTools.ps1" -WorkingDirectory $foreign.Install.Replace("[", "``[") -WindowStyle Hidden -PassThru
    $null = $hand.Handle
    $again = Start-Case "again" "setup:go;win:close"
    foreach ($case in $again, $lone) { Complete-Case $case }
    [void]$hand.WaitForExit(30000)
    Assert-That "a certificate alone does not keep the program" ($lone.Window -eq "ask remove |Remove Dropline? Windows will ask. / done remove |Dropline has been removed" -and $lone.Text -like "Some things could not be deleted: StudioDIsplayWithWindows Local Driver Signing" -and
        -not [IO.Directory]::Exists("$($lone.Root)\Local\StudioDisplayTools")) "$($lone.All) $($lone.Text)"
    $rest = @(Get-ChildItem -LiteralPath "$fixture\foreign\Local" -Recurse -File -ErrorAction SilentlyContinue).Count
    Assert-That "started by hand in the installed folder, the script deletes that folder, too" ($hand.HasExited -and $hand.ExitCode -eq 0 -and $rest -eq 0) "code $($hand.ExitCode), $rest files left"
    $file = [IO.File]::Open("$($again.Install)\VERSION", "Open", "Read", "None")
    try {
        # Windows trusts a certificate whose driver is not there.
        $held = Start-Case "held" "setup:go;win:close" { param($Case) & (& $keep "again") $Case; [IO.File]::WriteAllText("$($Case.Fake)\certificate", "") } -Program "$($again.Install)\Uninstall.exe" -Profile "again"
        Complete-Case $held 60
    }
    finally { $file.Dispose() }
    Assert-That "a certificate whose driver is gone goes, too, without a question" ($held.Signs -like "stop,ask,task deleted,no certificate,*" -and $held.Window -notlike "*driver*") "$($held.Window) $($held.Signs)"
    Assert-That "what cannot be deleted is named" ($held.Window -like "*done remove |Dropline has been removed" -and $held.Text -like "Some things could not be deleted: *StudioDisplayTools" -and [IO.File]::Exists("$($again.Install)\VERSION")) "$($held.All) $($held.Text)"
}
catch { Assert-That "the test runs to its end" $false "$($_.Exception.Message) $($_.ScriptStackTrace)" }
finally {
    foreach ($id in $started) { Get-Process -Id $id -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$fixture\*" } | Stop-Process -Force }
    foreach ($name in $kept.Keys) { [Environment]::SetEnvironmentVariable($name, $kept[$name]) }
    if ($desktop -ne [IntPtr]::Zero) { [void][SetupDesktop]::CloseDesktop($desktop) }
    foreach ($try in 1..20) { try { [IO.Directory]::Delete($fixture, $true); break } catch { Start-Sleep -Milliseconds 250 } }
}
Write-Host "$passed passed, $failed failed."
if ($failed) { exit 1 }
