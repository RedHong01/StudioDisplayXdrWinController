[CmdletBinding()]
param([string]$SourceRoot)

# Checks what the tray does with a click, with the time and with what happens to the display. The real tray script runs in
# a process of its own, together with the real automation and the real state module. Its windows, its icon, its notices and
# its sounds are stand-ins that write down what they are asked for, and so are Windows, the workers and the repairs. So
# nothing appears on the screen and nothing on this PC changes.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
$powershellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
$folder = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayTrayTest-" + [Guid]::NewGuid().ToString("N"))
[void][IO.Directory]::CreateDirectory("$folder\reports")
$utf8 = New-Object Text.UTF8Encoding($true)

# --- stand-ins for what is seen, loaded in the places of the real files
$shell = @'
$test = @{
    Mutexes = @(); Admin = $false; StopWorks = $true; StartWorks = $true; UserAllows = $true; Request = ""; Guide = @{ Points = $true; Time = 9; Look = $null }
    Workers = @{ SystemBrightnessMirror = $true; BrightnessKeyBridge = $true; HdrScreenshotGuard = $true }
    Calls = New-Object System.Collections.Generic.List[string]    # workers, scripts, programs and levels
    Views = New-Object System.Collections.Generic.List[string]    # what the windows are asked for
    Notices = New-Object System.Collections.Generic.List[string]
    Sounds = New-Object System.Collections.Generic.List[string]
    Results = New-Object System.Collections.Generic.List[object]
    Shown = @{}; Models = @{}; Aside = $false; Left = $false; Undrawn = ""; BusyLane = ""; Levels = @{ External = 60; Internal = 70 }; Dark = $true; Icon = ""; Answer = $true; Task = 3
    Display = @{}
}
function Get-StudioDisplayWindowsLanguage { "sv-SE", "en-GB" }
function Initialize-StudioDisplayShell { $test.Views.Add("scaling"); $true }
function Write-StudioDisplayPanelRequest { param([string]$Root) [IO.File]::WriteAllText("$Root\requested.txt", "") }
function Test-StudioDisplayPanelRequest { param([string]$Root) [bool]$test.Request }
function Read-StudioDisplayPanelRequest { param([string]$Root) $asked = "$($test.Request)"; $test.Request = ""; $asked }
function Test-StudioDisplayTrayIconOut { param($NotifyIcon) [bool]$test.Out }
function Test-StudioDisplaySetupOpen { [bool]$test.SetupOpen }
function New-StudioDisplayTrayIcon { param([string]$Key, [switch]$Dark, [int]$Size, [int]$Percent) $test.Icon = "$Key$(if ($Dark) { ' dark' })"; $test.IconPercent = $Percent; $test.Drawn++; [System.Drawing.Icon][System.Drawing.SystemIcons]::Application.Clone() }
function Get-StudioDisplayTrayIconSize { 24 }
function Get-StudioDisplayTrayIconRect { param($NotifyIcon) New-Object System.Drawing.Rectangle 5000, 5000, 24, 24 }
function Set-StudioDisplayTrayIconFocus { param($NotifyIcon) $test.Views.Add("focus on the icon"); $true }
function Test-StudioDisplayDarkTaskbar { $test.Dark }
function Test-StudioDisplayDarkApps { $test.Dark }
function Test-StudioDisplayHighContrast { $false }
function Test-StudioDisplayLidPresent { $true }
function Restart-StudioDisplayWindows { $test.Calls.Add("restart Windows"); $test.Restart = [pscustomobject]@{ HasExited = $false; ExitCode = 0 }; $test.Restart }
function New-StudioDisplayKeyWindow {
    param([scriptblock]$Arrived, [scriptblock]$Changed)
    $test.KeyArrived = $Arrived
    $test.Changed = $Changed
    [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $test.Views.Add("key window ended") } -PassThru
}
function Show-StudioDisplayToast { param($NotifyIcon, [string]$Title, [string]$Text, [string]$PlainText, [string]$Key, [scriptblock]$Invoke) $test.Notices.Add($Key); $test.Notice = @{ Title = $Title; Text = $Text; Plain = $PlainText; Invoke = $Invoke; Key = $Key }; $true }
function Hide-StudioDisplayToast { $test.Views.Add("notice taken back") }
function Set-StudioDisplayStartMenuShortcut { param([string]$Root) $test.Calls.Add("shortcut") }
function Clear-StudioDisplayMemory { $test.Views.Add("memory given back") }
function Disable-StudioDisplayMakerNotice { $test.Quiet++ }
function Start-StudioDisplayWatch { param([string]$Path, [string]$LogPath, [int]$Times) $test.Watch = "$(Split-Path -Leaf $Path) $Times" }
function Set-StudioDisplayWatchIcon { param($NotifyIcon) $test.Watch += " with its icon" }
function Receive-StudioDisplayStuckTime { $stuck = $test.Stuck; $test.Stuck = 0; $stuck }
function Restore-StudioDisplayTrayIcon { param($NotifyIcon) $lost = [bool]$test.Lost; $test.Lost = $false; $lost }
function Step-StudioDisplayWatch { param([string]$Doing, [bool]$ShowWindow) $test.Doing = $Doing; $test.NextWindow = $ShowWindow; if ($null -ne $test.Did) { $test.Did.Add($Doing) } }
function Stop-StudioDisplayWatch { param([switch]$Now) $test.Watch = "leaving" }
function Get-StudioDisplayDrawingError { $test.Undrawn }
function Restart-StudioDisplayTray { param([string]$Reason) $test.Calls.Add("start again, window=$($test.NextWindow): $Reason") }
function Test-StudioDisplayRepairWindowAside { $test.Shown.RepairWindow -and $test.Aside }
function Test-StudioDisplayPanelLeft { $left = $test.Left; $test.Left = $false; $left }
function Add-TestSound { param([string]$Name) $test.Sounds.Add($Name) }
'@
$data = @'
function Initialize-StudioDisplayPanelData { param([string]$Root) }
function Close-StudioDisplayPanelData { $test.Calls.Add("lanes closed") }
function Update-StudioDisplayPanelData { param($Connection, $Display, [bool]$PanelShown, [bool]$Repairing) $test.Data = "$PanelShown $Repairing" }
function Get-StudioDisplayPanelLevels {
    @{
        External = @{ Percent = $test.Levels.External; Source = $(if ($test.Display.Hdr) { "sdr" } else { "back" }); Readable = $true; Failed = $false }
        Internal = @{ Exists = $true; Percent = $test.Levels.Internal; Known = $true; Failed = $false; Held = $false; Unread = $false }
    }
}
function Set-StudioDisplayExternalLevel { param([int]$Percent, [string]$Source, [switch]$End) $test.Calls.Add("external $Percent% $Source$(if ($End) { ' end' })") }
function Set-StudioDisplayInternalLevel { param([int]$Percent) $test.Calls.Add("internal $Percent%") }
function Complete-StudioDisplayExternalSlide { $test.Calls.Add("let go") }
function Receive-StudioDisplayKeyNotice { param([int]$To, [int]$Control) $To }
function Get-StudioDisplayLookBrightness { param([switch]$Fresh) @{ Ok = $test.Display.Brightness; At = Get-Date } }
function Request-StudioDisplayLum { $test.Calls.Add("read the level again"); @{ Id = 1; Goal = ""; State = "Running"; Reason = ""; At = Get-Date } }
'@
$theme = @'
function Initialize-StudioDisplayTheme { param([string]$Root, [bool]$Dark, [bool]$HighContrast) $test.Views.Add("theme dark=$Dark") }
function Set-StudioDisplayTheme { param([bool]$Dark, [bool]$HighContrast) $test.Views.Add("theme dark=$Dark") }
function Close-StudioDisplayWindows { $test.Views.Add("windows closed") }
function Clear-StudioDisplayWindows { $test.Views.Add("windows cleared") }
'@
$guide = @'
function Test-StudioDisplayGuideShown { [bool]$test.Shown.Guide }
function Get-StudioDisplayGuideTime { $test.Guide.Time }
function Show-StudioDisplayGuide { param([hashtable]$Model, [scriptblock]$Near, [scriptblock]$Look) $test.Models.Guide = $Model; $test.Guide.Look = $Look; $test.Shown.Guide = $test.Guide.Points; $test.Views.Add("show Guide at $((& $Near).X)"); $test.Guide.Points }
function Update-StudioDisplayGuide { param([string]$Icon) $test.Guide.Icon = $Icon }
function Test-StudioDisplayGuideRoom { param($Near, [System.Drawing.Rectangle]$Beside) $test.Guide.Beside = "$($Near.X) $Beside"; $test.Guide.Room }
function Hide-StudioDisplayGuide { param([switch]$Now) $test.Shown.Guide = $false; $test.Views.Add("hide Guide") }
'@
$views = foreach ($view in "Panel", "Menu", "Hint", "RepairWindow") {
    @"
function Initialize-StudioDisplay$view { param([scriptblock]`$Invoke, [scriptblock]`$Near) if (`$test.Broken -eq "$view") { throw "$view cannot be made." }; `$test.Views.Add("make $view`$(if (`$Near) { " at `$((& `$Near).X)" })"); `$test.Invoke = `$Invoke; `$test.Shown.$view = `$false }
function Test-StudioDisplay${view}Shown { `$test.Shown.$view }
function Show-StudioDisplay$view { param(`$Model, [string]`$Language, `$Near, [switch]`$ByKeyboard, `$Work) `$test.Shown.$view = `$true; `$test.Models.$view = `$Model; `$test.Views.Add("show $view`$(if (`$ByKeyboard) { ' by keyboard' })") }
function Update-StudioDisplay$view { param(`$Model, [string]`$Language) `$test.Models.$view = `$Model; if (-not `$test.Shown.$view) { `$test.Views.Add("draw $view unseen") } }
function Hide-StudioDisplay$view { param([switch]`$Now) `$test.Shown.$view = `$false; `$test.Views.Add("hide $view") }
"@
}


# --- stand-ins for the PC. They are loaded last, so they also replace functions of the modules before.
$pc = @'
function Test-StudioDisplayMutexHeld { param([string]$Name) $Name -in $test.Mutexes }
function Test-IsAdministrator { $test.Admin }
function Test-StudioDisplayScreenLit { $true }
function Test-StudioDisplayDesktopCovered { $false }
function Save-StudioDisplayWorkerError { $test.Asked++ }
function Test-StudioDisplayWorker { param([string[]]$Name) -not @($Name | Where-Object { -not $test.Workers[$_] }) }
function Start-StudioDisplayWorker {
    param([string[]]$Name, [string]$Root, [int]$TimeoutMilliseconds)
    $test.Calls.Add("start $Name")
    if ($test.StartWorks) { foreach ($worker in $Name) { $test.Workers[$worker] = $true } }
    $test.StartWorks
}
function Stop-StudioDisplayBrightnessControl { param([string]$Root) $test.Calls.Add("stop the brightness services"); if ($test.StopWorks) { $test.Workers.SystemBrightnessMirror = $test.Workers.BrightnessKeyBridge = $false }; $test.StopWorks }
function Stop-StudioDisplayScreenshotGuard { param([string]$Root) $test.Calls.Add("stop the screenshot guard"); if ($test.StopWorks) { $test.Workers.HdrScreenshotGuard = $false }; $test.StopWorks }
function New-TestProcess { [pscustomobject]@{ HasExited = $false; ExitCode = 0 } | Add-Member -MemberType ScriptMethod -Name Dispose -Value {} -PassThru }
function Start-StudioDisplayScript { param([string]$Path, [string[]]$Arguments, [switch]$Sta, [switch]$Elevated) $test.Calls.Add("$(Split-Path -Leaf $Path) $Arguments".Trim()); $test.Process = New-TestProcess; $test.Process }
function Start-StudioDisplayElevatedProcess {
    param([string]$Path, [string[]]$Arguments)
    $test.Calls.Add("$(Split-Path -Leaf $Path) $Arguments elevated")
    if (-not $test.UserAllows) { return @{ Process = $null; Error = "No."; Refused = $true } }
    $test.Process = New-TestProcess
    @{ Process = $test.Process; Error = ""; Refused = $false }
}
function Initialize-StudioDisplayLane { param([string]$Name, [string[]]$Load) }
function Test-StudioDisplayLaneFree { param([string]$Name) $Name -ne $test.BusyLane }
function Start-StudioDisplayLaneWork { param([string]$Name, [scriptblock]$Script, [hashtable]$Parameter) $work = [pscustomobject]@{ Value = $null; Error = $null }; try { $work.Value = & $Script @Parameter } catch { $work.Error = $_.Exception }; $work }
function Receive-StudioDisplayLaneWork { param([object]$Work) if ($test.Answer) { $Work } }
function Start-Process { param([string]$FilePath, [string[]]$ArgumentList, [string]$WorkingDirectory) $test.Calls.Add("run $(Split-Path -Leaf $FilePath) $ArgumentList".Trim()) }
function Get-StudioDisplayPidFileProcess { param([string]$Path) }
function Start-StudioDisplayObserver {}
function Get-StudioDisplayRepairTask { if ($test.Task) { [pscustomobject]@{ State = $test.Task } | Add-Member -MemberType ScriptMethod -Name Run -Value { $test.Calls.Add("run the repair task") } -PassThru } }
function Test-StudioDisplayRepairTask { param($Task, [string]$ScriptPath) $Task.State -eq 3 }
function Get-StudioDisplayConnectionSnapshot {
    $display = $test.Display
    [pscustomobject]@{
        Known = $true; StudioAvailable = $display.There; StudioActive = $display.There; InternalActive = $display.Both -or -not $display.There; ExternalOnly = $display.There -and -not $display.Both; CanSwitch = $display.There
        UsbPresent = $display.There; AvailableInternalTargetCount = 1; StudioSourceName = [System.Windows.Forms.Screen]::PrimaryScreen.DeviceName; Signature = "test$($display.There)$($display.Both)"; CcdStatus = 0; UsbStatus = 0
    }
}
function Get-StudioDisplayRuntimeState {
    param([switch]$SkipBrightness)
    $display = $test.Display
    [pscustomobject]@{
        Ready = $false; Connection = Get-StudioDisplayConnectionSnapshot; ExternalOnly = $display.There -and -not $display.Both; ModeKnown = $true; Current5K = $display.FiveK; FiveK60Enumerated = $display.FiveK
        HdrKnown = $true; HdrSupported = $display.Supported; HdrUnsupported = -not $display.Supported; HdrActive = $display.Hdr; BrightnessOk = $display.Brightness; Detail = "test"
        Width = $(if ($display.FiveK) { 5120 } else { 2560 }); Height = $(if ($display.FiveK) { 2880 } else { 1440 }); RefreshRate = 59
    }
}
function Get-StudioDisplayMonitorIdentity { param($Connection) [pscustomobject]@{ NeedsDriver = $false } }
. (Join-Path $PSScriptRoot "Driver.ps1")
'@

# --- what the test does instead of the tray's message loop
$driver = @'
function Assert-Tray {
    param([string]$Name, [object]$Expected, [object]$Actual)
    $ok = "$Actual" -ceq "$Expected"
    $test.Results.Add([pscustomobject]@{ Name = $Name; Ok = $ok; Detail = $(if (-not $ok) { "'$Actual', expected '$Expected'" }) })
}
# Puts the tray in front of a display, as it is some minutes after its start.
function Set-Display {
    param([hashtable]$Display = @{}, [string]$Stage = "Healthy", [string]$Action = "Complete", [hashtable]$Settings = @{})

    $test.Display = @{ There = $true; Both = $false; FiveK = $true; Supported = $true; Hdr = $true; Brightness = $true }
    foreach ($name in $Display.Keys) { $test.Display[$name] = $Display[$name] }
    foreach ($worker in "SystemBrightnessMirror", "BrightnessKeyBridge", "HdrScreenshotGuard") { $test.Workers[$worker] = $true }
    foreach ($name in "Calls", "Views", "Notices", "Sounds") { $test[$name].Clear() }
    foreach ($name in @($test.Shown.Keys)) { $test.Shown[$name] = $false }
    $test.Mutexes = @(); $test.StopWorks = $test.StartWorks = $test.UserAllows = $test.Answer = $true; $test.Task = 3; $test.Admin = $false
    $all = @{ Language = "zh-CN"; AutoRepair = $true; LitDisplays = "One"; BrightnessKeys = $true; ScreenshotGuard = $true; HdrOffByUser = $false; Accepted = ""; AcceptedAt = [DateTime]::MinValue; TroubleSince = [DateTime]::MinValue; TriedReplug = $false; TriedReboot = $false; FailedRepairs = 0; FirstNoteSent = $true }
    foreach ($name in $Settings.Keys) { $all[$name] = $Settings[$name] }
    New-StudioDisplayAutomation -Root $installRoot -TaskName "Test"
    Set-StudioDisplayAutomationSetting -ByUser -Change $all
    $now = Get-Date
    $script:automation.Event = ""
    $script:automation.RoundStartedAt = $now.AddMinutes(-10)
    $script:automation.Connection = Get-StudioDisplayConnectionSnapshot
    $script:automation.Samples = 2
    $script:automation.Permission = $true
    $script:automation.Accepted = $all.Accepted
    if ($test.Display.There) { Save-StudioDisplayReading -Display (Get-StudioDisplayRuntimeState) }
    $script:automation.Stage = $Stage
    $script:automation.Action = $Action
    $script:automation.Notice = ""
    foreach ($pair in (New-StudioDisplayPanelUi).GetEnumerator()) { $ui[$pair.Key] = $pair.Value }
    $ui.lang = "zh-CN"
    $script:wanted.Clear(); $script:stopping.Clear(); $script:leaveNow = $script:stuckTold = $script:guideWanted = $false; $script:sounding = ""; $script:awayAt = -1.0; $script:keysAskedAt = [DateTime]::MinValue
    $script:brightnessStoppedByUser = $script:screenshotGuardStoppedByUser = $false; $script:brightnessRestoreAttempts = 0; $script:state = $null
    Update-TrayInterface
    $test.Views.Clear()
}
function Send-Do { param([string[]]$Do) foreach ($one in $Do) { $name, $value = $one -split "=", 2; & $test.Invoke $name $value } }
# Presses a button on the icon and lets it go again, as Windows tells it: the press takes the focus away from what is open.
function Send-Press {
    param([string[]]$Button, [switch]$Double, [double]$Hold)

    foreach ($one in $Button) {
        $second = $Double -and $one -eq $before
        if ($second) { $script:doubled = $true }
        Start-TrayIconClick
        if ($ui.panel -or $ui.menu) { Send-Do "away" }
        $script:pressedAt -= $Hold
        $script:awayAt -= $Hold
        Complete-TrayIconDouble -Button $one
        if (-not $second) { Invoke-TrayIconClick -Button $one }
        $before = $one
    }
}
function Get-Calls { $test.Calls -join "; " }
function Get-Views { $test.Views -join "; " }
function Get-Word { Get-StudioDisplayPanelWordKey $script:state }
function Get-Settings { $saved = Read-StudioDisplayStateFile -Path (Join-Path $installRoot "StudioDisplaySettings.json"); @(foreach ($name in $args) { "$name=$($saved.$name)" }) -join " " }
function Wait-Tray {
    param([scriptblock]$Until, [int]$Seconds = 12)
    $end = [DateTime]::UtcNow.AddSeconds($Seconds)
    while ([DateTime]::UtcNow -lt $end -and -not (& $Until)) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 20 }
}

function Invoke-TestDriver {
    Assert-Tray "It speaks the language of Windows" "en" $ui.lang
    $script:nextQuietAt = 0

    # --- the start and the timer
    $test.Display = @{ There = $true; Both = $false; FiveK = $true; Supported = $true; Hdr = $true; Brightness = $true }
    $test.Workers.BrightnessKeyBridge = $test.Workers.HdrScreenshotGuard = $false
    Wait-Tray -Until { $automation.Stage -eq "Healthy" -and $script:viewsReady -and $test.Icon -like "ok*" -and $test.Calls.Count -ge 2 }
    Assert-Tray "The timer checks the display, builds the windows and starts what is missing" "Healthy True ok dark" "$($automation.Stage) $script:viewsReady $($test.Icon)"
    Assert-Tray "The missing services were started" "True True" "$($test.Calls -contains 'start HdrScreenshotGuard') $($test.Calls -contains 'start SystemBrightnessMirror BrightnessKeyBridge')"
    Assert-Tray "The scaling was settled before the windows were built" "scaling, theme dark=True" (($test.Views | Select-Object -First 2) -join ", ")
    Assert-Tray "Each window is made before anybody opens it and can ask where the icon is, and those that can be opened are drawn once" "make Panel at 5000, draw Panel unseen, make Menu at 5000, draw Menu unseen, make Hint, make RepairWindow, draw RepairWindow unseen" (@($test.Views | Where-Object { $_ -match "^(make|draw)" }) -join ", ")
    Assert-Tray "Somebody looks after the tray from the beginning, and the laptop maker's program is looked for now and then" "StudioDisplayManager.ps1 0 with its icon 1 True" "$($test.Watch) $($test.Quiet) $($script:nextQuietAt -gt 290)"
    Assert-Tray "At the first start, the guide shows where the icon is" " FirstNoteSent=True show Guide at 5000 The app is in here" "$($test.Notices -join ' ') $(Get-Settings FirstNoteSent) $(@($test.Views -like '*Guide*') -join ' ') $($test.Models.Guide.title)"
    Assert-Tray "The tooltip names the state" "Studio Display`n5K60, HDR on" $notifyIcon.Text
    $test.Request = "panel"
    Wait-Tray -Until { $ui.panel } -Seconds 4
    Assert-Tray "Started again, it opens the panel, and the guide goes" "True False" "$($test.Shown.Panel) $($test.Shown.Guide)"
    $test.Levels.External = 41
    Wait-Tray -Until { $test.Models.Panel.bright.percent -eq 41 } -Seconds 3
    Assert-Tray "While the panel is open, it follows the levels of both displays" "41 70 True" "$($test.Models.Panel.bright.percent) $($test.Models.Panel.inner.percent) $($levelTimer.Enabled)"
    $open = $test.Data
    Send-Do "esc"
    Assert-Tray "Whoever reads the levels hears at once that the panel is open or closed (shown, repairing)" "True False, False False" "$open, $($test.Data)"
    Assert-Tray "Why a service has ended is looked for" "True" "$($test.Asked -gt 0)"
    Assert-Tray "Escape closes it, and the keyboard goes on from the icon" "False False True" "$($test.Shown.Panel) $($levelTimer.Enabled) $($test.Views -contains 'focus on the icon')"
    $timer.Stop()

    # --- the memory
    $script:nextMemoryAt = 0
    $gone = foreach ($open in "panel", "menu", "win", "guide", "") {
        $test.Views.Clear()
        if ($open -eq "guide") { $test.Shown.Guide = $true } elseif ($open) { $ui[$open] = 1 }
        Update-TrayMemory
        $test.Views.Count
        if ($open -eq "guide") { $test.Shown.Guide = $false } elseif ($open) { $ui[$open] = 0 }
    }
    $script:nextMemoryAt = $uptime.Elapsed.TotalSeconds - 1
    foreach ($time in 1..3) { Update-TrayMemory }
    Assert-Tray "Windows gets the memory back once, twenty seconds after the last window has closed" "0 0 0 0 0 True | memory given back" "$gone $($script:nextMemoryAt -gt 1e9) | $($test.Views -join ', ')"

    # --- a window that cannot be made
    $script:viewStep = 1
    $script:viewsReady = $false
    $test.Broken = "Panel"
    foreach ($time in 1..2) { Step-TrayViews }
    $test.Views.Clear()
    Invoke-TrayIconClick -Button Left
    $told = [IO.File]::ReadAllText("$installRoot\message.txt")
    [IO.File]::Delete("$installRoot\message.txt")
    $waits = "$($script:viewStep) $($script:viewsReady) $($viewTimer.Interval)"
    $test.Broken = ""
    Step-TrayViews
    Assert-Tray "Windows that cannot be made are tried again later, and a click on the icon says why there are none" "1 False 30000 | True | 2 True" "$waits | $($told -like '*窗口打不开*cannot be opened*Panel cannot be made.') | $($script:viewStep) $($viewTimer.Interval -lt 100)"
    $viewTimer.Stop()
    Set-Display
    foreach ($click in "Left", "Left", "Right") { Invoke-TrayIconClick -Button $click }
    Assert-Tray "Until the windows are there, only the first click counts" "True 0" "$($ui.panel) $($ui.menu)"
    $script:viewsReady = $true

    # --- the icon
    Set-Display
    Invoke-TrayIconClick -Button Left
    $first = Get-Views
    $presses = foreach ($case in @("Left"), @("Left", "Left"), @("Right"), @("Right", "Right"), @("Left", "Right"), @("Right", "Left"), @("Left", "Left", "Left")) {
        Set-Display
        Send-Press $case
        "$($case -join '+'): $(if ($ui.panel) { 'panel' })$(if ($ui.menu) { 'menu' })"
    }
    Assert-Tray "A click opens the panel or the menu, a second one closes it, and the other button opens the other one at once" `
        "notice taken back; show Panel by keyboard | Left: panel, Left+Left: , Right: menu, Right+Right: , Left+Right: menu, Right+Left: panel, Left+Left+Left: panel" "$first | $($presses -join ', ')"
    $presses = foreach ($open in "", "panel:open") {
        Set-Display
        if ($open) { Send-Do $open }
        Send-Press Left, Left -Double
        "$($ui.panel)"
    }
    Set-Display
    Send-Press Left
    Send-Press Left -Hold 2
    Assert-Tray "A double click ends with the panel open, and a long press on the icon closes it like a short one" "True True False" "$presses $($ui.panel)"
    Set-Display
    Send-Do "panel:open", "away"
    Invoke-TrayIconClick -Button Left
    Assert-Tray "A click whose press was not told does not open it again either" "False" "$($ui.panel)"
    Assert-Tray "The menu knows the languages" "English 简体中文" "$(Send-Do 'menu:more'; @($test.Models.Menu[1] | Where-Object { $_ -isnot [string] -and $_.lang } | ForEach-Object { $_.label }) -join ' ')"
    $icons = foreach ($case in @(@{}, "Healthy"), @(@{ There = $false }, "NotConnected"), @(@{ Supported = $false; Hdr = $false }, "HdrClosed")) { Set-Display $case[0] -Stage $case[1] -Action None; $test.Icon }
    $test.Dark = $false
    & $test.Changed
    Assert-Tray "The icon shows the state and follows the colour of the taskbar" "ok dark, off dark, act dark, act" (@($icons) + $test.Icon -join ", ")
    Assert-Tray "The windows follow the colours of Windows, too" "True" "$($test.Views -contains 'theme dark=False')"
    $test.Dark = $true

    # --- the switches
    Set-Display
    Send-Do "panel:open", "row:keys", "step:2"
    Assert-Tray "How much a brightness key does is remembered and shown" "KeyStep=2 step:2 keys" "$(Get-Settings KeyStep) $((@($test.Models.Panel.rows[4].parts | Where-Object { $_.kind -eq 'pick' })[0].picks | Where-Object { $_.on }).do) $($ui.row)"
    Set-Display
    Send-Do "panel:open", "auto"
    Assert-Tray "Automatic repair is switched off and stays off" "AutoRepair=False False" "$(Get-Settings AutoRepair) $($script:state.auto)"
    Send-Do "auto"
    Assert-Tray "And on again" "AutoRepair=True" (Get-Settings AutoRepair)
    foreach ($case in @{ Do = "keys"; Setting = "BrightnessKeys"; Stop = "stop the brightness services"; Start = "start SystemBrightnessMirror BrightnessKeyBridge"; Key = "keys" }, @{ Do = "guard"; Setting = "ScreenshotGuard"; Stop = "stop the screenshot guard"; Start = "start HdrScreenshotGuard"; Key = "guard" }) {
        Set-Display
        $test.Answer = $false
        Send-Do $case.Do
        Update-TrayStopping
        $during = "$($script:state[$case.Key]) $(Get-Settings $case.Setting)"
        $test.Answer = $true
        Update-TrayStopping
        $script:nextBrightnessRestoreAt = $script:nextScreenshotGuardStartAt = 0
        Restore-BrightnessServicesWhenSafe
        Restore-HdrScreenshotGuard
        Update-TrayInterface
        $off = if ($case.Key -eq "keys") { "off" } else { "False" }
        Assert-Tray "$($case.Setting): off at once, ended in the background, and the timer leaves it off" "$off $($case.Setting)=True | $off $($case.Setting)=False | $($case.Stop)" "$during | $($script:state[$case.Key]) $(Get-Settings $case.Setting) | $(Get-Calls)"
        $test.Calls.Clear()
        Send-Do $case.Do
        Assert-Tray "$($case.Setting): on again" "$($case.Setting)=True | $($case.Start)" "$(Get-Settings $case.Setting) | $(Get-Calls)"
        Set-Display
        $test.StopWorks = $false
        Send-Do $case.Do
        1..2 | ForEach-Object { Update-TrayStopping }
        Update-TrayInterface
        Assert-Tray "$($case.Setting): what cannot be ended is shown as on" "$(if ($case.Key -eq 'keys') { 'on' } else { 'True' }) $($case.Setting)=True" "$($script:state[$case.Key]) $(Get-Settings $case.Setting)"
    }
    Set-Display
    $test.Workers.BrightnessKeyBridge = $false
    $test.StartWorks = $false
    $seen = foreach ($try in 1..3) { $script:nextBrightnessRestoreAt = 0; Restore-BrightnessServicesWhenSafe; Update-TrayInterface; Get-Word }
    $script:nextBrightnessRestoreAt = $uptime.Elapsed.TotalSeconds + 9
    Update-TrayInterface
    Assert-Tray "Services that do not start are told after three tries" "ok ok ok stopped" "$seen $(Get-Word)"
    Send-Do "keys:start"
    $during = "$(Get-Word) $($script:state.busy)"
    $script:keysAskedAt = (Get-Date).AddSeconds(-11)
    Update-TrayInterface
    $late = "$(Get-Word) $($script:state.miss)"
    $test.Workers.BrightnessKeyBridge = $true
    Restore-BrightnessServicesWhenSafe
    Update-TrayInterface
    Assert-Tray "Started by the user, they get ten seconds" "stopped keys, stopped keys, ok" "$during, $late, $(Get-Word)"
    $test.Mutexes = @("StudioDisplayXdrTargetRefresh")
    $test.Workers.BrightnessKeyBridge = $false
    $test.Calls.Clear()
    $script:nextBrightnessRestoreAt = 0
    Restore-BrightnessServicesWhenSafe
    Assert-Tray "During a repair they are not started" "" (Get-Calls)

    # --- what the user asks the automation for
    foreach ($case in @(
        @("hdr", @{}, "Disable -StudioDisplayOnly"), @("hdr", @{ Hdr = $false }, "Enable -StudioDisplayOnly", @{ HdrOffByUser = $true }), @("only:both", @{}, "Topology Extend")
    )) {
        $given = if ($case.Count -gt 3) { $case[3] } else { @{} }
        Set-Display $case[1] -Settings $given
        Send-Do $case[0]
        Assert-Tray "The click $($case[0]) switches with: $($case[2])" $true "$($automation.Wishes[0].Arguments -join ' ')".Contains($case[2])
    }
    Set-Display
    Send-Do "hdr"
    $automation.Requests.Hdr.State = "Done" # the first switch is on its way
    $automation.Child = @{ Kind = "UserHdr"; Process = $null }
    Send-Do "only:both", "hdr"
    Assert-Tray "Two wishes that wait do not push each other aside" "UserBoth UserHdr" (($automation.Wishes | Where-Object { $_ } | ForEach-Object { $_.Kind } | Sort-Object -Unique) -join " ")
    $automation.Child = $null
    Set-Display @{ Both = $true } -Settings @{ LitDisplays = "" }
    $before = Get-Word
    Send-Do "only:go"
    Assert-Tray "Asked once, only the XDR stays lit" "both LitDisplays=One Topology True" "$before $(Get-Settings LitDisplays) $($automation.Event) $($automation.OnlyAsked -gt [DateTime]::MinValue)"
    Set-Display @{ Both = $true }
    Send-Do "only"
    Assert-Tray "The switch for that goes both ways" "LitDisplays=Both" (Get-Settings LitDisplays)
    $reasons = foreach ($case in @{ Supported = $false; Hdr = $false }, @{ FiveK = $false; Supported = $false; Hdr = $false }) { Set-Display $case -Stage HdrClosed -Action Stop; Send-Do "accept"; "$(Get-Settings Accepted) $($script:state.calm)" }
    Set-Display @{ Hdr = $false; Brightness = $false } -Settings @{ HdrOffByUser = $true }
    Send-Do "accept"
    Assert-Tray "What the user puts up with is noted by what is missing" "Accepted=Hdr True, Accepted=Video True, Accepted=Lum" (@($reasons) + (Get-Settings Accepted) -join ", ")
    Set-Display @{ Hdr = $false; Brightness = $false } -Settings @{ HdrOffByUser = $true }
    Send-Do "lum:again"
    Assert-Tray "The level is read again, and the panel shows that" "read the level again lum" "$(Get-Calls) $($script:state.busy)"
    Set-Display
    [IO.File]::WriteAllText("$installRoot\Find-StudioDisplayXdr.ps1", "")
    Send-Do "find", "look"
    Assert-Tray "Windows looks for the display, and the tray looks at it" "Find-StudioDisplayXdr.ps1  elevated True Done" "$(Get-Calls) $([bool]$automation.Scan) $($automation.Requests.Look.State)"

    # --- a repair
    $closed = @{ Supported = $false; Hdr = $false }
    Set-Display $closed -Stage HdrClosed -Action Stop
    Send-Do "panel:open", "ask:repair"
    $asked = "$($test.Models.Panel.ask.title)"
    Send-Do "ask:no", "ask:repair", "repair:go"
    Assert-Tray "The repair asks first, then Windows does, and then the window opens" "现在开始修复？ True True False" "$asked $((Get-Calls) -like 'Repair-StudioDisplayIntegrated.ps1 -Apply -RestartAppleUsb4Router -LogPath * -RecoverXdrNativeHdr elevated') $($test.Shown.RepairWindow) $($test.Shown.Panel)"
    Assert-Tray "It can be heard" "Beep" ($test.Sounds -join " ")
    Send-Do "win:stop"
    $question = "$($test.Models.RepairWindow.title)"
    Send-Do "stop:go"
    Assert-Tray "It can be ended" "结束这次修复？ ending True" "$question $(Get-Word) $([bool]$automation.Ending)"
    Set-Display $closed -Stage HdrClosed -Action Stop
    $test.UserAllows = $false
    Send-Do "panel:open", "ask:repair", "repair:go"
    Assert-Tray "Without the permission the question stays and says so" "没有得到许可，什么都没改 True False" "$($test.Models.Panel.ask.title) $($test.Shown.Panel) $([bool]$automation.Launch)"
    Set-Display $closed -Stage HdrClosed -Action Stop
    $test.Answer = $false
    Send-Do "panel:open", "ask:repair", "repair:go", "away"
    Assert-Tray "While Windows asks, the panel stays open" "True repair" "$($test.Shown.Panel) $($ui.uac)"
    $test.Left = $true
    Wait-Tray -Until { -not $test.Shown.Panel } -Seconds 1
    $during = $test.Shown.Panel
    $ui.uac = ""
    Wait-Tray -Until { -not $test.Shown.Panel } -Seconds 3
    Assert-Tray "Afterwards a click beside the panel closes it, although it no longer has the focus" "True False" "$during $($test.Shown.Panel)"
    $test.Answer = $true

    $holds = foreach ($case in @{ Supported = $false; Hdr = $false }, @{ FiveK = $false; Supported = $false; Hdr = $false }) {
        Set-Display $case -Stage HdrClosed -Action Stop
        Send-Do "ask:repair", "repair:go", "hold"
        "$($automation.Ending.Then)|$(Get-Word)"
    }
    Assert-Tray "Holding the space bar ends it, or shows the simple mode where 5K60 was missing" "|ending Fallback|softing" ($holds -join " ")
    Set-Display $closed -Stage HdrClosed -Action Stop
    Send-Do "ask:repair", "repair:go"
    $script:state.stuck = $true
    $script:state.ask = "quit"
    Send-Do "hold"
    Assert-Tray "Held during the question whether to quit although the repair is stuck, it does both" "True True" "$([bool]$automation.Ending) $([bool]$ui.leave)"

    # --- a tray that gets stuck
    $test.Did = New-Object System.Collections.Generic.List[string]
    Set-Display $closed -Stage HdrClosed -Action Stop
    Send-Do "panel:open", "ask:repair", "repair:go"
    $next = "$($test.NextWindow)" # the repair window is open
    Send-Do "win:close"
    Assert-Tray "The watch hears what the tray does, and whether the next one has to open the repair window" "the action panel:open, between two steps, the action ask:repair, between two steps, the action repair:go, between two steps, the action win:close, between two steps | True False" "$($test.Did -join ', ') | $next $($test.NextWindow)"
    $test.Did = $null
    Set-Display
    Send-Do "panel:open"
    $test.Undrawn = "UCEERR."
    $test.BusyLane = "Work"
    $test.Calls.Clear(); $test.Views.Clear()
    $said = foreach ($case in @{}, @{ Uac = "repair"; Lane = ""; After = 60 }, @{ After = 14 }, @{ After = 16 }, @{ Lane = "" }) {
        if ($case.ContainsKey("Uac")) { $ui.uac = $case.Uac } else { $ui.uac = "" }
        $test.BusyLane = if ($case.ContainsKey("Lane")) { $case.Lane } else { "Work" }
        if ($case.After) { $script:undrawnAt = $uptime.Elapsed.TotalSeconds - $case.After }
        Update-TrayDrawing
        $test.Calls.Count
    }
    Assert-Tray "Windows that are no longer drawn are taken away at once. The tray starts again as soon as nothing is under way, or after 15 s, but not while Windows asks" "0 0 0 1 2 | start again, window=False: The windows of the tray are no longer drawn: UCEERR. | windows cleared | False" "$said | $($test.Calls[0]) | $(Get-Views) | $script:viewsReady"
    # A service that is being switched off, and a switch of the displays: the next tray would not know how they end.
    $ui.uac = ""
    $script:undrawnAt = $uptime.Elapsed.TotalSeconds
    $test.Calls.Clear()
    $said = foreach ($busy in "stopping", "switch", "") {
        if ($busy -eq "stopping") { $script:stopping.Add(@{ Name = "BrightnessKeys"; Work = $null }) } else { $script:stopping.Clear() }
        $script:automation.Child = if ($busy -eq "switch") { @{ Name = "test"; Kind = "Layout" } } else { $null }
        Update-TrayDrawing
        $test.Calls.Count
    }
    Assert-Tray "It waits for a service that is being switched off and for a switch of the displays" "0 0 1" $said
    [IO.File]::Delete("$installRoot\message.txt")
    $clicks = foreach ($ago in 5, 60) { $script:undrawnAt = $uptime.Elapsed.TotalSeconds - $ago; Invoke-TrayIconClick -Button Left; [IO.File]::Exists("$installRoot\message.txt") }
    [IO.File]::Delete("$installRoot\message.txt")
    Assert-Tray "Only when it does not come back soon, a click on the icon says what to do" "False True" $clicks
    $test.Undrawn = $test.BusyLane = $script:viewProblem = ""
    $script:undrawnAt = 0
    $script:viewsReady = $true
    $told = foreach ($case in @("drawing", 1), @("end", 1), @("hang", 3)) {
        Set-Display
        $script:After, $script:Times = $case
        1..2 | ForEach-Object { Update-TrayInterface }
        "$($test.Notices -join ' ')|"
        if ($test.Notices.Count) { & $test.Notice.Invoke "note:open" $test.Notices[-1]; "$([bool]$ui.panel) $([bool]$ui.win) $($test.Notice.Title)" }
    }
    Assert-Tray "The next tray says once that it was stuck or gone, and a click opens the panel; when that goes on, it says nothing" "hung| True False 刚才卡住了，已经恢复 restarted| True False 刚才意外停了，已经重新打开 |" ($told -join " ")
    $script:After = ""

    # What the user has asked for is written down at once, for a tray that gets stuck with the click.
    Set-Display
    $path = "$installRoot\StudioDisplayTrayMemory.xml"
    [IO.File]::Delete($path)
    Send-Do "panel:open", "hdr"
    Assert-Tray "The next tray would know what the user has just asked for" "True" "$([IO.File]::Exists($path) -and [IO.File]::ReadAllText($path).Contains('switch HDR off for the user'))"
    $script:automation.Wishes.Clear()

    # --- the timer: the time in which the tray was stuck, an icon that is lost, the window of a repair that goes on
    Set-Display $closed -Stage HdrClosed -Action Stop
    $script:nextServiceCheckAt = 0
    $test.Stuck = 40; $test.Lost = $true
    $script:automation.LastStepAt = (Get-Date).AddSeconds(-41)
    $script:automation.Event = ""
    $test.Mutexes = @("StudioDisplayXdrTargetRefresh")
    $script:automation.Connection = $null
    $script:ShowWindow = $true
    $timer.Start()
    Wait-Tray -Until { $ui.win } -Seconds 6
    $timer.Stop()
    Assert-Tray "A tray that was stuck for 40 s has not slept, brings a lost icon back, and shows the window of a repair that goes on" "False True False True" "$($automation.Slept) $($automation.RepairSeen) $($test.Lost) $([bool]$ui.win)"
    $test.Mutexes = @()

    # --- a repair seen from outside
    $steps = foreach ($part in @(5, "check"), @(40, "link"), @(80, "wait"), @(110, "apply")) {
        Set-Display $closed -Stage HdrClosed -Action Stop
        $now = Get-Date
        $automation.Launch = @{ Problem = "Hdr"; At = $now; Deadline = $now.AddMinutes(1); Missing = "Hdr"; HadHdr = $false; LogPath = "" }
        $automation.RepairSeen = $true
        $history = foreach ($stage in @(0, "check"), @(30, "link"), @(76, "wait"), @(100, "apply")) { if ($stage[0] -le $part[0]) { [pscustomobject]@{ UpdatedAt = $now.AddSeconds($stage[0] - $part[0]).ToString("o"); StageId = $stage[1]; Round = 1 } } }
        $automation.View = @{ LogPath = "x"; SignAt = $now; Progress = [pscustomobject]@{ Mode = "Automatic"; StartedAt = $now.AddSeconds(-$part[0]).ToString("o"); LimitSeconds = 30; History = @($history) } }
        $drawn = $test.Drawn
        1..3 | ForEach-Object { Update-TrayInterface }
        "$($test.Icon) $([Math]::Floor($test.IconPercent / 25)) $($test.Drawn - $drawn)"
    }
    Assert-Tray "The icon of a repair fills up, and is drawn only when it changes" "run dark 0 1, run dark 1 1, run dark 2 1, run dark 3 1" ($steps -join ", ")
    foreach ($open in $true, $false) {
        Set-Display $closed -Stage HdrClosed -Action Stop
        Send-Do "ask:repair", "repair:go"
        if (-not $open) { Send-Do "win:close" }
        $automation.Launch = $null
        $test.Display.Supported = $test.Display.Hdr = $true
        Save-StudioDisplayReading -Display (Get-StudioDisplayRuntimeState)
        $automation.Stage = "Healthy"
        $automation.Notice = "Healthy"
        Update-TrayInterface
        Assert-Tray "The end of a repair is heard once (window open: $open)" "Beep$(if ($open) { ' Asterisk' }) | $(if (-not $open) { 'done' })" "$($test.Sounds -join ' ') | $($test.Notices -join ' ')"
    }

    Set-Display $closed -Stage HdrClosed -Action Stop
    Send-Do "ask:repair", "repair:go"
    $test.Aside = $true
    $automation.Launch = $null
    $test.Display.Supported = $test.Display.Hdr = $true
    Save-StudioDisplayReading -Display (Get-StudioDisplayRuntimeState)
    $automation.Stage = $automation.Notice = "Healthy"
    Update-TrayInterface
    $told = $test.Notices -join " "
    $test.Views.Clear()
    & $test.Notice.Invoke "note:open" $test.Notice.Key
    Assert-Tray "While its window is minimised, the end of a repair comes as a notice, and a click on that brings the window back" "done | show RepairWindow" "$told | $(Get-Views)"
    $script:nextMemoryAt = $uptime.Elapsed.TotalSeconds - 1
    $test.Views.Clear()
    Update-TrayMemory
    Assert-Tray "Windows also gets the memory back while the window is only minimised" "memory given back" (Get-Views)
    $test.Aside = $false

    # --- leaving
    Set-Display
    Send-Do "ask:quit"
    $asked = $test.Models.Panel.ask.title
    Send-Do "ask:no"
    Assert-Tray "Leaving is asked first" "退出这个工具？ False" "$asked $script:leaveNow"
    foreach ($good in $true, $false) {
        Set-Display $closed -Stage HdrClosed -Action Stop
        Send-Do "ask:repair", "repair:go", "ask:quit"
        $title = $test.Models.Panel.ask.title
        Send-Do "quit:later"
        $during = "$($ui.leave) $script:leaveNow"
        # The repair is over, and the display was read again.
        $automation.Launch = $null
        if ($good) { $test.Display.Supported = $test.Display.Hdr = $true }
        Save-StudioDisplayReading -Display (Get-StudioDisplayRuntimeState)
        $automation.Stage = if ($good) { "Healthy" } else { "HdrClosed" }
        Update-TrayInterface
        Assert-Tray "Leaving after the repair (it helped: $good)" "修复还没做完 True False $good $(if ($good) { 'Asterisk' } else { 'Hand' })" "$title $during $script:leaveNow $($test.Sounds[-1])"
    }
    $script:leaveNow = $false

    # --- the rest of what can be clicked
    Set-Display
    foreach ($do in "settings", "log", "folder") { Send-Do $do }
    Assert-Tray "Settings, log and folder open" "run ms-settings:display; run notepad.exe `"$logPath`"; run explorer.exe `"$installRoot`"" (Get-Calls)
    $log = "$installRoot\reports\StudioDisplayIntegratedRepair-1.log"
    [IO.File]::WriteAllText($log, "")
    Set-StudioDisplayRepairRun -Root $installRoot -New -Change @{ State = "Finished"; LogPath = $log; ExitCode = 0; Reason = "Ready" }
    Set-Display
    Send-Do "log"
    Assert-Tray "After a repair, the log is that of the repair" "run notepad.exe `"$log`"" (Get-Calls)
    Set-Display
    Send-Do "panel:open", "lang:en"
    Assert-Tray "Another language appears at once and is kept" "All good Language=en" "$($test.Models.Panel.word) $(Get-Settings Language)"
    Set-Display $closed -Stage HdrClosed -Action Stop
    Send-Do "reboot:go"
    Assert-Tray "Windows is restarted" "restart Windows boot" "$(Get-Calls) $(Get-Word)"
    $test.Restart.HasExited = $true
    $test.Restart.ExitCode = 5
    $timer.Start()
    Wait-Tray -Until { -not $automation.Restarting } -Seconds 6
    $timer.Stop()
    Assert-Tray "If Windows refuses, the panel goes back to what is the matter" "False" "$($automation.Restarting)"
    Set-Display
    Send-Do "bright:external=62", "bright:external:end", "bright:external:cancel=55", "bright:external:cancel", "bright:internal=40", "bright:internal:end"
    $test.Display.Hdr = $false
    $automation.Settings.HdrOffByUser = $true
    Save-StudioDisplayReading -Display (Get-StudioDisplayRuntimeState)
    Update-TrayInterface
    Send-Do "bright:external=30"
    Assert-Tray "Each slider sets its own display, the XDR gets the kind of brightness that is on show, and letting go sets nothing" "external 62% sdr; let go; external 55% sdr end; let go; internal 40%; external 30% back" (Get-Calls)

    # --- brightness keys
    Set-Display
    & $test.KeyArrived 65 1
    $hint = "$($test.Shown.Hint) $($test.Models.Hint.value)"
    & $test.KeyArrived -1 1
    $bad = "$($test.Models.Hint.bad)"
    Send-Do "panel:open"
    $open = "$($test.Shown.Hint)"
    & $test.KeyArrived 70 1
    Assert-Tray "A brightness key brings up the hint, but not beside the open panel" "True 65% True False False" "$hint $bad $open $($test.Shown.Hint)"
    Set-Display @{ There = $false } -Stage NotConnected -Action None
    & $test.KeyArrived 65 2
    Assert-Tray "Without the XDR there is no hint" "False" "$($test.Shown.Hint)"

    # --- notices
    $told = foreach ($case in @("AutoStart", @{ Supported = $false; Hdr = $false }), @("Healthy", @{}), @("HdrClosed", @{ Supported = $false; Hdr = $false }), @("Back", @{}), @("SoftBad", @{ There = $false }), @("Soft", @{ FiveK = $false })) {
        Set-Display $case[1]
        $automation.Notice = $case[0]
        Update-TrayInterface
        $test.Notices -join "+"
    }
    Assert-Tray "Every result is told in a notice" "auto done failed back softBad soft" ($told -join " ")
    Set-Display
    Send-Do "panel:open"
    $automation.Notice = "Healthy"
    Update-TrayInterface
    Assert-Tray "Not while the panel shows it already" "0 " "$($test.Notices.Count) $($automation.Notice)"
    Set-Display $closed -Stage HdrClosed -Action Stop
    $automation.Notice = "HdrClosed"
    Update-TrayInterface
    & $test.Notice.Invoke "note:open" $test.Notice.Key
    Assert-Tray "A click on it opens the window" "True" "$($test.Shown.RepairWindow)"
    Assert-Tray "Where a notice cannot be clicked, it does not say so" "点这里看还能怎么办。 | 打开面板看还能怎么办。" "$($test.Notice.Text) | $($test.Notice.Plain)"

    # --- the guide to the icon
    $guided = { "$(@($test.Views | Where-Object { $_ -match 'Guide' }) -join ', ') $($script:guideWanted)" }
    Set-Display
    $test.Request = "guide"
    $asked = "$(Receive-TrayRequest) $(& $guided)"
    $test.Request = "panel"
    & $test.Guide.Look
    Assert-Tray "The setup program asks for the guide, and while that is there, the panel comes at once and takes its place" "False show Guide at 5000 False | show Guide at 5000, hide Guide False True" "$asked | $(& $guided) $($ui.panel)"
    $told = foreach ($out in $false, $true) { Set-Display; $test.Out = $out; $test.Request = "guide"; $null = Receive-TrayRequest; $test.Models.Guide.text; $test.Shown.Guide = $false }
    $test.Out = $false
    Assert-Tray "It says whether the icon is behind the ^ or on the taskbar" "点 ^ 就能看到这个图标。点图标打开面板，也可以把它拖到任务栏上。 | 点任务栏上的这个图标打开面板，点右键有更多。" ($told -join " | ")
    # At a first start the tray has shown it already when the setup program asks for it.
    Set-Display -Settings @{ FirstNoteSent = $false }
    $shows = "$($test.Shown.Guide)"
    $test.Request = "guide"
    $null = Receive-TrayRequest
    $test.Shown.Guide = $false # the user has closed it
    Update-TrayInterface
    Assert-Tray "Asked for while it is there, it does not come back when the user has closed it" "True False" "$shows $($test.Shown.Guide)"
    Set-Display
    $automation.RoundStartedAt = Get-Date # It has just been plugged in, and nothing has been read since.
    $automation.DisplayAt = (Get-Date).AddMinutes(-1)
    $test.Request = "guide"
    $null = Receive-TrayRequest
    $waits = "$($script:state.busy) $($test.Shown.Guide)"
    Set-Display
    $test.Shown.Guide = $true
    Update-TrayInterface
    Assert-Tray "It does not wait for the end of a check, and its icon changes with that in the taskbar" "check True | ok" "$waits | $($test.Guide.Icon)"
    $test.Shown.Guide = $false
    $waits = foreach ($open in "panel:open", "win:open") { Set-Display; Send-Do $open; $test.Views.Clear(); $test.Request = "guide"; $null = Receive-TrayRequest; & $guided; Send-Do "esc"; & $guided }
    Assert-Tray "Behind the panel and the repair window it waits" " True, show Guide at 5000 False,  True, show Guide at 5000 False" ($waits -join ", ")
    $returns = foreach ($case in @(2, "setup"), @(9, "setup"), @(2, "icon")) {
        Set-Display
        $test.Request = "guide"
        $null = Receive-TrayRequest
        $test.Guide.Time = $case[0]
        if ($case[1] -eq "icon") { Invoke-TrayIconClick -Button Left } else { $test.Request = "panel"; $null = Receive-TrayRequest }
        $opened = "$($ui.panel) $($test.Shown.Guide)"
        Send-Do "esc"
        "$opened $($test.Shown.Guide)"
    }
    $test.Guide.Time = 9
    Assert-Tray "If the panel was opened in the setup window before the guide could be read, the guide comes back after the panel, but not for whoever has found the icon" "True False True, True False False, True False False" ($returns -join ", ")
    $test.SetupOpen = $true
    $beside = foreach ($room in $true, $false) {
        Set-Display
        $test.Guide.Room = $room
        $test.Request = "guide 10 20 690 604"
        $null = Receive-TrayRequest
        "$($test.Shown.Guide)"
    }
    $test.SetupOpen = $false
    Update-TrayInterface
    Assert-Tray "On a small screen it waits until the setup window has gone, whose buttons it would cover" "True False | True | 5000 {X=10,Y=20,Width=680,Height=584}" "$beside | $($test.Shown.Guide) | $($test.Guide.Beside)"
    Set-Display
    $automation.Covered = $true
    $test.Request = "guide"
    $null = Receive-TrayRequest
    $locked = "$($test.Shown.Guide)"
    $automation.Covered = $false
    Update-TrayInterface
    Assert-Tray "While the PC is locked, it waits" "False True" "$locked $($test.Shown.Guide)"
    Set-Display -Settings @{ FirstNoteSent = $false }
    $shown = Get-Settings FirstNoteSent
    $ui.win = 1
    Set-StudioDisplayAutomationSetting -Change @{ FirstNoteSent = $false }
    $test.Shown.Guide = $false
    Update-TrayInterface
    $waits = "$(Get-Settings FirstNoteSent) $($test.Shown.Guide)"
    $ui.win = 0
    Update-TrayInterface
    Assert-Tray "That an account has seen it is written down when it has, and not when it only waits" "FirstNoteSent=True | FirstNoteSent=False False | FirstNoteSent=True True" "$shown | $waits | $(Get-Settings FirstNoteSent) $($test.Shown.Guide)"
    $delays = foreach ($request in "", "guide") { $test.Request = $request; Get-TrayViewDelay }
    $test.Request = ""
    Assert-Tray "When somebody waits for the windows, they are built at once" "2000 300" "$delays"
    $again = foreach ($time in 2, 9) {
        Set-Display
        $test.Shown.Guide = $true
        $test.Guide.Time = $time
        $ui.uac = "repair"
        Update-TrayInterface
        $ui.uac = ""
        Update-TrayInterface
        & $guided
        $test.Shown.Guide = $false
    }
    Assert-Tray "Taken away before it could be read, it comes back" "hide Guide, show Guide at 5000 False | hide Guide False" ($again -join " | ")
    $said = foreach ($out in $false, $true) {
        Set-Display
        $test.Guide.Points = $false
        $test.Out = $out
        $test.Request = "guide"
        $null = Receive-TrayRequest
        "$($test.Notices -join ' ')."
    }
    $test.Out = $false
    Set-Display
    $script:guideWanted = $true
    $automation.Notice = "Healthy"
    Update-TrayInterface
    $said += "$($test.Notices -join ' ')."
    $test.Guide.Points = $true
    Assert-Tray "Where it has nothing to point at, a notice says where the icon is, unless the user has dragged it out or another notice has just come" "first. . done." "$said"
    Set-Display
    $script:viewsReady = $false
    $test.Request = "guide"
    $asked = "$(Receive-TrayRequest) $($test.Request)"
    $script:viewsReady = $true
    Assert-Tray "A request stays until the windows are there, so whoever has made it knows when the tray is ready" "False guide" $asked
    $test.Request = ""

    # --- a window that was put aside
    Set-Display
    Send-Do "win:open"
    $test.Views.Clear()
    Update-TrayInterface
    $quiet = Get-Views
    Send-Do "win:open"
    $asked = Get-Views
    $test.Views.Clear()
    & $test.Invoke "note:open" "failed"
    Assert-Tray "The repair window comes back from the taskbar when it is asked for, and only then" " | show RepairWindow | show RepairWindow" "$quiet | $asked | $(Get-Views)"

    Set-Display
    Send-Do "ask:quit", "quit:go"
}
'@

try {
    foreach ($name in "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayRepairStatus.ps1", "StudioDisplaySettings.ps1", "StudioDisplayBackground.ps1", "StudioDisplayAutomation.ps1", "StudioDisplayPanelState.ps1", "StudioDisplayPanel.strings.json") {
        Copy-Item -LiteralPath (Join-Path $SourceRoot $name) -Destination $folder
    }
    foreach ($pair in @{ Shell = $shell; PanelData = $data; Theme = $theme; Panel = ($views[0..2] + $guide) -join "`n"; RepairWindow = $views[3]; Quiet = ""; Hid = $pc }.GetEnumerator()) { [IO.File]::WriteAllText("$folder\StudioDisplay$($pair.Key).ps1", $pair.Value, $utf8) }
    foreach ($name in "Repair-StudioDisplayIntegrated.ps1", "Register-StudioDisplayAutoRepairTask.ps1") { [IO.File]::WriteAllText("$folder\$name", "", $utf8) }
    [IO.File]::WriteAllText("$folder\Driver.ps1", $driver, $utf8)
    $mutexName = "StudioDisplayTrayTest-" + [Guid]::NewGuid().ToString("N")
    $text = [IO.File]::ReadAllText((Join-Path $SourceRoot "StudioDisplayManager.ps1")) -replace "`r`n", "`n"
    $changes = [ordered]@{
        '$true, "StudioDisplayManager", [ref]$createdNew' = "`$true, `$(if (`$env:STUDIO_TEST_MUTEX) { `$env:STUDIO_TEST_MUTEX } else { `"$mutexName`" }), [ref]`$createdNew"
        '$notifyIcon.Visible = $true' = '$notifyIcon.Visible = $false'
        '[System.Windows.Forms.MessageBox]::Show("$Text`r`n`r`n$Reason", $appName, "OK", "Warning")' = '[IO.File]::WriteAllText("$installRoot\message.txt", "$Text`r`n`r`n$Reason")'
        '[System.Windows.Forms.Application]::Run($context)' = 'try { Invoke-TestDriver } catch { Assert-Tray "The test runs to its end" "" "$($_.Exception.Message) $($_.ScriptStackTrace)" }'
        '    Write-AppLog "$appName tray stopped."' = "    Write-AppLog `"`$appName tray stopped.`"`n    ConvertTo-Json @{ Results = `$test.Results.ToArray(); Ending = (`$test.Calls -join '; '); Views = (`$test.Views -join '; ') } -Depth 4 | Set-Content -LiteralPath `"`$installRoot\results.json`" -Encoding utf8"
    }
    foreach ($old in $changes.Keys) {
        if (-not $text.Contains($old)) { throw "The tray no longer contains: $old" }
        $text = $text.Replace($old, $changes[$old])
    }
    $text = [regex]::Replace($text, '\[System\.Media\.SystemSounds\]::(\w+)\.Play\(\)', 'Add-TestSound $1')
    [IO.File]::WriteAllText("$folder\StudioDisplayManager.ps1", $text, $utf8)

    # A second tray must leave at once and touch nothing. It gets the same mutex, which this script holds. The pid file tells
    # when the first one was started: some minutes ago, or, for the twin, just now by Windows as well.
    $second = "$folder\second"
    $twin = "$folder\twin"
    $damaged = "$folder\damaged"
    $next = "$folder\next"
    $late = "$folder\late"
    foreach ($copy in $second, $twin, $damaged, $next, $late) {
        [void][IO.Directory]::CreateDirectory($copy)
        Get-ChildItem -LiteralPath $folder -File | Copy-Item -Destination $copy
    }
    foreach ($copy in $second, $twin) { [IO.File]::WriteAllText("$copy\StudioDisplayManager.pid", "first") }
    [IO.File]::SetLastWriteTime("$second\StudioDisplayManager.pid", (Get-Date).AddMinutes(-5))
    # One module of another tray was cut off, as by a full disk.
    $module = [IO.File]::ReadAllText("$damaged\StudioDisplayAutomation.ps1")
    [IO.File]::WriteAllText("$damaged\StudioDisplayAutomation.ps1", $module.Substring(0, $module.LastIndexOf("}")), $utf8)
    # The next tray starts while the one that it takes the place of still holds the mutex.
    $driver = 'try { Invoke-TestDriver } catch'
    $manager = [IO.File]::ReadAllText("$next\StudioDisplayManager.ps1")
    if (-not $manager.Contains($driver)) { throw "The driver is not in the tray." }
    $manager = $manager.Replace($driver, 'try { $test.Results.Add("$After $Times $ShowWindow $Slept, before $trayBefore, pid file $([IO.File]::ReadAllText($trayPidFile).Trim() -eq $PID)") } catch')
    [IO.File]::WriteAllText("$next\StudioDisplayManager.ps1", $manager, $utf8)
    [IO.File]::WriteAllText("$next\StudioDisplayManager.pid", "4711")
    [IO.File]::WriteAllText("$late\StudioDisplayManager.pid", "4711")
    $before = New-Object System.Threading.Mutex($true, "$mutexName-next")
    $arguments = "-Sta", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"
    $env:STUDIO_TEST_MUTEX = "$mutexName-next"
    $nextTray = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -ArgumentList ($arguments + "`"$next\StudioDisplayManager.ps1`"" + "-After", "hang", "-Times", "2", "-Slept", "-ShowWindow")
    $held = New-Object System.Threading.Mutex($true, "$mutexName-held")
    $env:STUDIO_TEST_MUTEX = "$mutexName-held"
    # Another one waits for the same, but then a third tray has taken the place.
    $lateTray = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -ArgumentList ($arguments + "`"$late\StudioDisplayManager.ps1`"" + "-After", "end", "-Times", "1")
    $null = $lateTray.Handle
    $secondTray, $twinTray = foreach ($copy in $second, $twin) { Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -ArgumentList ($arguments + "`"$copy\StudioDisplayManager.ps1`"") }
    $env:STUDIO_TEST_MUTEX = $null
    $damagedTray = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -RedirectStandardError "$damaged\errors.txt" -ArgumentList ($arguments + "`"$damaged\StudioDisplayManager.ps1`"")
    $tray = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -RedirectStandardError "$folder\errors.txt" -ArgumentList ($arguments + "`"$folder\StudioDisplayManager.ps1`"")
    $null = $secondTray.Handle, $twinTray.Handle, $damagedTray.Handle, $tray.Handle, $nextTray.Handle
    foreach ($process in $secondTray, $twinTray) { [void]$process.WaitForExit(30000) }
    $waits = -not $nextTray.HasExited -and [IO.File]::ReadAllText("$next\StudioDisplayManager.pid") -eq "4711"
    $before.ReleaseMutex()
    $before.Dispose()
    $waitsToo = -not $lateTray.HasExited
    [IO.File]::WriteAllText("$late\StudioDisplayManager.pid", "4712")
    [void]$lateTray.WaitForExit(20000)
    foreach ($process in $secondTray, $twinTray, $damagedTray, $nextTray, $tray) { if (-not $process.WaitForExit(80000)) { $process.Kill(); throw "The tray did not end." } }
    $held.ReleaseMutex()
    $held.Dispose()

    $log = if ([IO.File]::Exists("$folder\SystemBrightnessMirror.log")) { [IO.File]::ReadAllText("$folder\SystemBrightnessMirror.log") } else { "no log" }
    $errors = [IO.File]::ReadAllText("$folder\errors.txt")
    if ($errors -or -not [IO.File]::Exists("$folder\results.json")) { throw "The tray ended with code $($tray.ExitCode). $errors $log $(if ([IO.File]::Exists("$folder\message.txt")) { [IO.File]::ReadAllText("$folder\message.txt") })" }
    $report = Get-Content -LiteralPath "$folder\results.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    $results = @($report.Results)
    $results += [pscustomobject]@{ Name = "Leaving closes the windows, stops the services and the guard and removes the pid file"; Detail = "$($report.Ending) | $($report.Views)"
        Ok = $tray.ExitCode -eq 0 -and -not [IO.File]::Exists("$folder\StudioDisplayManager.pid") -and $report.Ending -eq "lanes closed; stop the brightness services; stop the screenshot guard" -and $report.Views -like "*windows closed; notice taken back; key window ended" }
    $left = foreach ($copy in $second, $twin) { "$([IO.File]::Exists("$copy\requested.txt")) $([IO.File]::ReadAllText("$copy\StudioDisplayManager.pid")) $([IO.File]::Exists("$copy\SystemBrightnessMirror.log"))" }
    $results += [pscustomobject]@{ Name = "A second tray asks the first one to show the panel and leaves at once, but not when Windows starts two at sign-in"; Detail = "exit codes $($secondTray.ExitCode) $($twinTray.ExitCode): $($left -join ', ')"
        Ok = $secondTray.ExitCode -eq 0 -and $twinTray.ExitCode -eq 0 -and ($left -join ", ") -eq "True first False, False first False" }
    $took = if ([IO.File]::Exists("$next\results.json")) { [string](Get-Content -LiteralPath "$next\results.json" -Raw -Encoding UTF8 | ConvertFrom-Json).Results } else { "nothing" }
    $results += [pscustomobject]@{ Name = "A tray that takes the place of a stuck one waits until that one has ended"; Detail = "$waits, $took"; Ok = $waits -and $took -eq "hang 2 True True, before 4711, pid file True" }
    $lateLog = if ([IO.File]::Exists("$late\SystemBrightnessMirror.log")) { [IO.File]::ReadAllText("$late\SystemBrightnessMirror.log") } else { "no log" }
    $results += [pscustomobject]@{ Name = "It leaves when a third one has taken that place"; Detail = "$waitsToo $($lateTray.HasExited) $($lateTray.ExitCode) $lateLog"
        Ok = $waitsToo -and $lateTray.HasExited -and $lateTray.ExitCode -eq 0 -and $lateLog -like "*take the place of process 4711 has left*" -and [IO.File]::ReadAllText("$late\StudioDisplayManager.pid") -eq "4712" }
    $told = foreach ($file in "message.txt", "SystemBrightnessMirror.log") { if ([IO.File]::Exists("$damaged\$file")) { [IO.File]::ReadAllText("$damaged\$file") } else { "no $file" } }
    $results += [pscustomobject]@{ Name = "A tray that cannot start tells the user why and writes it down"; Detail = "exit code $($damagedTray.ExitCode): $($told -join ' / ')"
        Ok = $damagedTray.ExitCode -eq 1 -and $told[0] -like "*已经停止运行*run the installer again*StudioDisplayAutomation.ps1*" -and $told[1] -like "*was ended by an error: *StudioDisplayAutomation.ps1*" }
    $unexpected = @($log -split "`r?`n" | Where-Object { $_ -match "Unexpected error|Watching the display failed|has failed:|words are missing" })
    $results += [pscustomobject]@{ Name = "The log has no unexpected error"; Ok = -not $unexpected; Detail = $unexpected -join "; " }
}
finally {
    # A virus scanner, or a program that has just ended, can hold a file for a moment.
    foreach ($try in 1..20) { try { [IO.Directory]::Delete($folder, $true); break } catch { [Threading.Thread]::Sleep(250) } }
}

$results | Format-Table -Property Name, Ok, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Output
$failed = @($results | Where-Object { -not $_.Ok }).Count
"$($results.Count - $failed) of $($results.Count) checks passed."
if ($failed) { exit 1 }
