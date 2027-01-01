[CmdletBinding()]
param([switch]$ReloadWithoutDisplayRepair, [ValidateSet("", "drawing", "hang", "end")][string]$After = "", [int]$Times, [switch]$Slept, [switch]$ShowWindow)

# The tray: the icon, the panel, the menu and the repair window. It keeps the brightness services and the screenshot guard
# running. StudioDisplayAutomation.ps1 takes care of the display, StudioDisplayPanelState.ps1 decides what is shown; this
# script hands the facts to the one and the clicks to the other. -ReloadWithoutDisplayRepair starts it without checking the
# display first. The other four are for a tray that takes the place of one that got stuck, and goes on where that one was:
# After says how (its windows were no longer drawn, it did not answer, or it was gone), Times how often in a row, Slept that
# the PC has slept since, and ShowWindow opens the repair window again.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$appName = "Studio Display XDR Win Controller"
$installRoot = $PSScriptRoot
$logPath = Join-Path $installRoot "SystemBrightnessMirror.log"
$trayPidFile = Join-Path $installRoot "StudioDisplayManager.pid"
$brightnessWorkers = @("SystemBrightnessMirror", "BrightnessKeyBridge")

function Write-AppLog {
    param([string]$Message)

    # Named in full: a caller may have a LogPath of its own, and PowerShell would take that one.
    Add-StudioDisplayLogLine -Path $script:logPath -Line "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff') $Message"
}

# For what the panel cannot show. The words of the panel may be missing then, so these are here.
function Show-TrayProblem {
    param([string]$Text, [string]$Reason)

    [void][System.Windows.Forms.MessageBox]::Show("$Text`r`n`r`n$Reason", $appName, "OK", "Warning")
}
$viewText = "$appName 的窗口打不开。请重新启动 Windows；还是打不开，就重新运行安装程序。`r`n`r`nThe windows of $appName cannot be opened. Restart Windows. If that does not help, run the installer again."

# Nobody sees the hidden console, so an error that ends the tray is logged and shown.
trap {
    $reason = $_.Exception.Message
    try { Stop-StudioDisplayWatch -Now } catch { }
    try { [IO.File]::AppendAllText($logPath, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff') $appName was ended by an error: $reason`r`n") } catch { }
    Show-TrayProblem -Text "$appName 出错，已经停止运行。请重新启动它；还是出错，就重新运行安装程序。`r`n`r`n$appName has stopped after an error. Start it again. If that does not help, run the installer again." -Reason $reason
    break
}

. (Join-Path $installRoot "StudioDisplayProcess.ps1")
. (Join-Path $installRoot "StudioDisplayAutomation.ps1")
. (Join-Path $installRoot "StudioDisplayShell.ps1")

function Read-TrayProcessId {
    $text = ""
    if ([IO.File]::Exists($trayPidFile)) { try { $text = [IO.File]::ReadAllText($trayPidFile) } catch { Write-Verbose $_.Exception.Message } }
    if ($text -match "\d+") { [int]$Matches[0] } else { 0 }
}

$createdNew = $false
$trayBefore = if ($After) { Read-TrayProcessId } else { 0 }
$mutex = New-Object System.Threading.Mutex($true, "StudioDisplayManager", [ref]$createdNew)
# The one before is just ending. A driver can hold it for minutes, and nobody else would start another then. So this one waits,
# unless a third one has taken the place, or the user has quit.
for ($second = 0; $After -and -not $createdNew -and $second -lt 600; $second++) {
    try { $createdNew = $mutex.WaitOne(1000) }
    catch [System.Threading.AbandonedMutexException] { $createdNew = $true }
    if (-not $createdNew -and (Read-TrayProcessId) -ne $trayBefore) { break }
}
if (-not $createdNew) {
    if ($After) { Write-AppLog "A tray that was to take the place of process $trayBefore has left: that one still runs, or another one is there."; exit 0 }
    # Whoever starts it a second time wants to see it. In the first minute it was Windows: an entry and a task of an earlier
    # version can both start it at sign-in.
    if ([IO.File]::Exists($trayPidFile) -and ((Get-Date) - [IO.File]::GetLastWriteTime($trayPidFile)).TotalSeconds -gt 60) { Write-StudioDisplayPanelRequest -Root $installRoot }
    exit 0
}
try { Set-Content -LiteralPath $trayPidFile -Value $PID -Encoding ascii }
catch { throw "$installRoot cannot be written: $($_.Exception.Message)" }
Start-StudioDisplayWatch -Path $PSCommandPath -LogPath $logPath -Times $Times
Step-StudioDisplayWatch -Doing "starting" -ShowWindow $ShowWindow

# Before anything of WPF is loaded and before the first window: the scaling of each display.
if (-not (Initialize-StudioDisplayShell)) { Write-AppLog "Windows stretches the windows of this process." }

. (Join-Path $installRoot "StudioDisplayPanelState.ps1")
. (Join-Path $installRoot "StudioDisplayPanelData.ps1")
. (Join-Path $installRoot "StudioDisplayTheme.ps1")
. (Join-Path $installRoot "StudioDisplayPanel.ps1")
. (Join-Path $installRoot "StudioDisplayRepairWindow.ps1")
. (Join-Path $installRoot "StudioDisplayQuiet.ps1")
try { . (Join-Path $installRoot "StudioDisplayHid.ps1") }
catch { Write-AppLog "Could not load the display controls: $($_.Exception.Message)" }

# --- the brightness services and the screenshot guard

function Test-BrightnessServicesRunning { return (Test-StudioDisplayWorker -Name $brightnessWorkers) }

# Starts missing services without waiting for them, except while a repair needs them paused or after the user stopped them.
function Restore-BrightnessServicesWhenSafe {
    if (Test-BrightnessServicesRunning) {
        if ($script:brightnessRestoreAttempts -gt 0) {
            Write-AppLog "Brightness services are running after $($script:brightnessRestoreAttempts) attempt(s)."
            $script:brightnessRestoreAttempts = 0
        }
        $script:keysAskedAt = [DateTime]::MinValue
        return
    }

    $now = $uptime.Elapsed.TotalSeconds
    if ($script:brightnessStoppedByUser -or $now -lt $script:nextBrightnessRestoreAt -or (Test-StudioDisplayRepairRunning)) { return }

    $script:nextBrightnessRestoreAt = $now + 20
    $script:brightnessRestoreAttempts++
    if ($script:brightnessRestoreAttempts -eq 1) { Write-AppLog "Starting the missing brightness services." }
    Start-StudioDisplayWorker -Name $brightnessWorkers -Root $installRoot -TimeoutMilliseconds 0 | Out-Null
}

# Three starts have failed, and the last one had ten seconds. Before that, a service that is just starting looks the same.
function Test-BrightnessServicesFailed {
    return $script:brightnessRestoreAttempts -ge 3 -and $uptime.Elapsed.TotalSeconds -ge $script:nextBrightnessRestoreAt - 10
}

# Starts a missing guard without waiting for it, except after the user stopped it.
function Restore-HdrScreenshotGuard {
    $now = $uptime.Elapsed.TotalSeconds
    if ($script:screenshotGuardStoppedByUser -or $now -lt $script:nextScreenshotGuardStartAt -or (Test-StudioDisplayWorker -Name HdrScreenshotGuard)) { return }
    $script:nextScreenshotGuardStartAt = $now + 30
    Start-StudioDisplayWorker -Name HdrScreenshotGuard -Root $installRoot -TimeoutMilliseconds 0 | Out-Null
}

# Switches something off in the lane Work. The panel shows it as off at once; if it does not stop, the switch goes back.
function Stop-TrayService {
    param([Parameter(Mandatory = $true)][ValidateSet("BrightnessKeys", "ScreenshotGuard")][string]$Name)

    $script:wanted[$Name] = $false
    $script:stopping.Add(@{ Name = $Name; Work = $null })
}

function Update-TrayStopping {
    $stop = $script:stopping[0]
    if (-not $stop) { return }
    if (-not $stop.Work) {
        if (-not (Test-StudioDisplayLaneFree -Name Work)) { return }
        $stop.Work = Start-StudioDisplayLaneWork -Name Work -Parameter @{ Root = $installRoot } -Script $(
            if ($stop.Name -eq "BrightnessKeys") { { param($Root) Stop-StudioDisplayBrightnessControl -Root $Root } }
            else { { param($Root) Stop-StudioDisplayScreenshotGuard -Root $Root } }
        )
        return
    }
    $answer = Receive-StudioDisplayLaneWork -Work $stop.Work
    if (-not $answer) { return }
    $script:stopping.RemoveAt(0)
    $stopped = [bool]$answer.Value -and -not $answer.Error
    # Meanwhile the user may have switched it on again.
    if ($script:wanted.ContainsKey($stop.Name)) {
        if ($stopped) { Set-StudioDisplayAutomationSetting -ByUser -Change @{ $stop.Name = $false } }
        else {
            Write-AppLog "$($stop.Name) stays on, because it could not be stopped. $($answer.Error)"
            if ($stop.Name -eq "BrightnessKeys") { $script:brightnessStoppedByUser = $false } else { $script:screenshotGuardStoppedByUser = $false }
        }
        $script:wanted.Remove($stop.Name)
    }
}

function Switch-BrightnessKeys {
    param([bool]$On)

    if (-not $On) {
        $script:brightnessStoppedByUser = $true # at once, or the timer starts them again
        $script:keysAskedAt = [DateTime]::MinValue
        Stop-TrayService -Name BrightnessKeys
        return
    }
    $script:wanted.Remove("BrightnessKeys")
    $script:brightnessStoppedByUser = $false
    $script:nextBrightnessRestoreAt = 0
    if (-not $automation.Settings.BrightnessKeys) { $script:brightnessRestoreAttempts = 0 }
    Set-StudioDisplayAutomationSetting -ByUser -Change @{ BrightnessKeys = $true }
    $script:keysAskedAt = Get-Date
    Restore-BrightnessServicesWhenSafe
}

function Switch-ScreenshotGuard {
    param([bool]$On)

    if (-not $On) {
        $script:screenshotGuardStoppedByUser = $true
        Stop-TrayService -Name ScreenshotGuard
        return
    }
    $script:wanted.Remove("ScreenshotGuard")
    $script:screenshotGuardStoppedByUser = $false
    $script:nextScreenshotGuardStartAt = 0
    Set-StudioDisplayAutomationSetting -ByUser -Change @{ ScreenshotGuard = $true }
    Restore-HdrScreenshotGuard
}

# --- from the facts to the screen

# What the automation knows, and what only the tray knows.
function Get-TrayFacts {
    $facts = Get-StudioDisplayAutomationFacts
    $levels = Get-StudioDisplayPanelLevels
    $facts.Services = Test-BrightnessServicesRunning
    $facts.ServicesFailed = Test-BrightnessServicesFailed
    $facts.KeysAskedAt = $script:keysAskedAt
    $facts.GuardRunning = Test-StudioDisplayWorker -Name HdrScreenshotGuard
    $facts.Admin = $trayIsAdministrator
    $facts.LidPresent = $lidPresent
    $facts.InternalExists = $levels.Internal.Exists
    $facts.InternalHeld = [bool]$levels.Internal.Held
    $facts.InternalUnread = [bool]$levels.Internal.Unread
    if ($script:wanted.Count) {
        $settings = $facts.Settings.PSObject.Copy()
        foreach ($name in $script:wanted.Keys) { $settings.$name = $script:wanted[$name] }
        $facts.Settings = $settings
    }
    $facts
}

# Works out what is to be seen and shows it.
function Update-TrayInterface {
    $facts = Get-TrayFacts
    $before = $script:state
    $state = Get-StudioDisplayPanelState -Facts $facts -Ui $ui
    $script:state = $state
    $script:facts = $facts
    $live = $null
    if ($facts.Repair -and $state.run -and -not $state.other) {
        # The automation does not look at the display while a repair runs. Whether it is dark is worth knowing here.
        $black = ($ui.panel -or $ui.win) -and -not (Get-StudioDisplayConnectionSnapshot).StudioActive
        $live = Get-StudioDisplayRepairLive -State $state -Progress $facts.Repair.Progress -Run $facts.Repair.Run -Now $facts.Now -Black $black
    }
    Update-TrayLeaving -Before $before -State $state
    Send-TrayNotices -State $state
    Update-TraySound -Facts $facts -State $state

    # The icon of a repair fills up in four steps.
    $key = Get-StudioDisplayPanelIconKey $state
    $dark = Test-StudioDisplayDarkTaskbar
    $size = Get-StudioDisplayTrayIconSize
    $percent = if ($key -eq "run" -and $live) { [int]$live.pct } else { 0 }
    $shown = "$key $dark $size $([Math]::Floor($percent / 25))"
    if ($shown -ne $script:iconShown) {
        $icon = New-StudioDisplayTrayIcon -Key $key -Dark:$dark -Size $size -Percent $percent
        $old = $notifyIcon.Icon
        $notifyIcon.Icon = $icon
        if ($old) { $old.Dispose() }
        $script:iconShown = $shown
    }
    $tooltip = Get-StudioDisplayPanelTooltip -State $state
    if ($notifyIcon.Text -ne $tooltip) { $notifyIcon.Text = $tooltip }

    # --- the panel, the menu and the window: open, draw again or close, as the interface's memory says
    if (-not $script:viewsReady) { return }
    if ((Test-StudioDisplayHintShown) -and ($ui.panel -or $ui.uac -or $state.run -or $state.busy -eq "restart" -or $state.cable -ne "in" -or $state.keys -eq "off")) { Hide-StudioDisplayHint -Now }
    if ($levelTimer.Enabled -ne [bool]$ui.panel) {
        # The sliders want to know at once that the panel is open, not only at the next step of the timer.
        $levelTimer.Enabled = [bool]$ui.panel
        Update-TrayLevels
    }
    if ($ui.panel) {
        $levels = Get-StudioDisplayPanelLevels
        $model = Get-StudioDisplayPanelModel -State $state -Live $live -Levels $levels
        # The slider already sets something else than the panel says, so HDR has changed since the last look.
        if ($levels.External.Source -and $levels.External.Source -ne $model.bright.src -and -not $state.run) { $automation.NextLookAt = [DateTime]::MinValue }
        # Or the backlight can be read again, while the panel still says that it cannot.
        if ($levels.External.Source -eq "back" -and $null -ne $levels.External.Percent -and -not $state.lum -and -not $state.run) { $automation.NextLookAt = [DateTime]::MinValue }
        if (Test-StudioDisplayPanelShown) { Update-StudioDisplayPanel -Model $model } else {
            Hide-StudioDisplayToast # The panel says the same, and what is true now.
            Show-StudioDisplayPanel -Model $model -Near (Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon) -ByKeyboard:$script:byKeyboard
        }
    }
    elseif (Test-StudioDisplayPanelShown) { Hide-StudioDisplayPanel }
    if ($ui.menu) {
        $model = Get-StudioDisplayPanelMenuModel -State $state
        if (Test-StudioDisplayMenuShown) { Update-StudioDisplayMenu -Model $model -Language $state.lang } else { Show-StudioDisplayMenu -Model $model -Language $state.lang -Near (Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon) -ByKeyboard:$script:byKeyboard }
    }
    elseif (Test-StudioDisplayMenuShown) { Hide-StudioDisplayMenu }
    if ($ui.win) {
        $last = if ($state.run) { $null } else { Get-StudioDisplayRepairLast -State $state -Progress $facts.Result.Progress -Run $facts.Result.Run -Ticks $ui.Ticks }
        $model = Get-StudioDisplayRepairWindowModel -State $state -Live $live -Last $last
        # The user may have put it aside with the taskbar. It comes back when it is asked for, and when a repair of theirs begins.
        $begins = $state.run -and -not $before.run -and $facts.Repair.Launched -and $facts.Repair.ByUser
        if ((Test-StudioDisplayRepairWindowShown) -and -not $script:windowAsked -and -not $begins) { Update-StudioDisplayRepairWindow -Model $model } else { Show-StudioDisplayRepairWindow -Model $model }
    }
    elseif (Test-StudioDisplayRepairWindowShown) { Hide-StudioDisplayRepairWindow }
    $script:windowAsked = $false
    Update-TrayGuide -State $state
}

# Shows once where the icon is: after an installation, and when this account starts the tray for the first time. The windows that the
# user has opened, a question of Windows and a repair come first. If one of them takes the guide away before anybody can have read
# it, it comes back afterwards, also after the panel that the user has opened in the setup window.
function Update-TrayGuide {
    param([hashtable]$State)

    $busy = $ui.panel -or $ui.menu -or ($ui.win -and -not (Test-StudioDisplayRepairWindowAside)) -or $ui.uac -or $State.run -or $State.busy -eq "restart"
    if (Test-StudioDisplayGuideShown) {
        $script:guideWanted = $false # At a first start, the setup program asks for it once more.
        if (-not $busy) { Update-StudioDisplayGuide -Icon (Get-StudioDisplayPanelIconKey $State); return }
        Hide-StudioDisplayGuide -Now
        $script:guideWanted = (Get-StudioDisplayGuideTime) -lt 5
    }
    elseif ($script:guideWanted -and -not $busy -and -not $script:facts.Covered) {
        # The setup window must keep its buttons. On a small screen the guide waits until that window has gone.
        if ($script:guideBeside -and (Test-StudioDisplaySetupOpen) -and -not (Test-StudioDisplayGuideRoom -Near (Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon) -Beside $script:guideBeside)) { return }
        Complete-TrayGuide
        $out = Test-StudioDisplayTrayIconOut -NotifyIcon $notifyIcon
        $shown = Show-StudioDisplayGuide -Model (Get-StudioDisplayPanelGuideModel -State $State -Out $out) -Near { Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon } -Look { [void](Receive-TrayRequest) }
        # The taskbar is not below, so there is nothing to point at. Whoever has dragged the icon out knows where it is, and the notice
        # of a repair is worth more: another one would take its place.
        if (-not $shown -and -not $out -and -not $script:noticeSent) { Send-TrayNotice -Key "first" -State $State }
    }
}

# The guide has been shown, or the user has found the icon without it.
function Complete-TrayGuide {
    $script:guideWanted = $false
    if (-not $automation.Settings.FirstNoteSent) { Set-StudioDisplayAutomationSetting -Change @{ FirstNoteSent = $true } }
}

# Another start of the program asks for the panel, and the setup program for the guide. Returns whether the panel has opened.
function Receive-TrayRequest {
    if (-not $script:viewsReady) { return $false }
    $asked, $edges = (Read-StudioDisplayPanelRequest -Root $installRoot) -split " "
    if ($asked -eq "guide") {
        $script:guideWanted = $true
        $script:guideBeside = if ($edges.Count -eq 4) { [System.Drawing.Rectangle]::FromLTRB($edges[0], $edges[1], $edges[2], $edges[3]) }
        Update-TrayInterface
    }
    if ($asked -ne "panel") { return $false }
    Invoke-TrayAction -Do "start"
    $true
}

# Hands on what the tray knows to whoever reads and sets the levels.
function Update-TrayLevels {
    # Only a repair that is at work counts. In the pause between two, the automation waits for the backlight to be read, and it
    # would wait for ever.
    $repairing = [bool]($automation.Launch -or $automation.RepairSeen)
    Update-StudioDisplayPanelData -Connection $automation.Connection -Display $automation.Display -PanelShown ([bool]$ui.panel) -Repairing $repairing
}

# The user wants to leave when the repair is over. If it has not helped, the tray stays and says what to do.
function Update-TrayLeaving {
    param([hashtable]$Before, [hashtable]$State)

    if (-not $ui.leave -or $State.run -or $State.busy -in "check", "boot") { return }
    $kind = Get-StudioDisplayPanelKind $State
    if ($State.last -eq "halt" -or $State.calm -or $kind -in "ok", "stopped", "both") { $script:leaveNow = $true }
    else { $ui.leave = $State.leave = $false }
}

# Tells what has happened while neither the panel nor the window was open to show it.
function Send-TrayNotices {
    param([hashtable]$State)

    $keys = @(
        $notice = $automation.Notice
        $automation.Notice = ""
        if ($notice) {
            # Right after a repair or a change nobody knows yet how things are. What came of it waits until the display was read.
            if ($notice -ne "AutoStart" -and (Get-StudioDisplayPanelKind $State) -in "boot", "run") { $automation.Notice = $notice }
            else { Get-StudioDisplayPanelNotice -Happened $(if ($notice -in "AutoStart", "Ended", "Back", "Soft", "SoftBad") { $notice } else { "Result" }) -State $State }
        }
        if ($State.stuck -and -not $script:stuckTold) { "stuck" }
        # The tray has taken the place of one that got stuck or was gone. If that goes on, the user has heard it often enough.
        if ($script:After -and $script:viewsReady) {
            if ($Times -le 2) { if ($script:After -eq "end") { "restarted" } else { "hung" } }
            $script:After = ""
        }
    )
    if (-not $automation.Settings.FirstNoteSent -and $script:viewsReady) { $script:guideWanted = $true }
    $script:stuckTold = $State.stuck
    $script:noticeSent = $false
    foreach ($key in $keys) {
        # Switching to the simple display mode closes the window, so only the panel can show its end.
        # One that is minimised shows nothing either.
        if (-not $key -or $ui.panel -or ($ui.win -and $key -ne "soft" -and -not (Test-StudioDisplayRepairWindowAside)) -or $script:leaveNow) { continue }
        Send-TrayNotice -Key $key -State $State
    }
}

function Send-TrayNotice {
    param([string]$Key, [hashtable]$State)

    $text = Get-StudioDisplayPanelNoticeText -Key $Key -State $State
    $plain = Get-StudioDisplayPanelNoticeText -Key $Key -State $State -Click $false
    $ui.note = $Key
    $script:noticeSent = $true
    $null = Show-StudioDisplayToast -NotifyIcon $notifyIcon -Title $text.Title -Text $text.Text -PlainText $plain.Text -Key $Key -Invoke { param($Do, $Value) Invoke-TrayAction -Do $Do -Value $Value }
}

# A repair that the user has started can be heard, because the screen is dark for a part of it.
function Update-TraySound {
    param([hashtable]$Facts, [hashtable]$State)

    $byUser = $State.run -and -not $State.other -and $Facts.Repair.ByUser
    $now = $uptime.Elapsed.TotalSeconds
    if ($byUser) {
        if (-not $script:sounding -or ($now -ge $script:nextBeepAt -and -not $State.ending)) {
            $script:nextBeepAt = $now + 12
            [System.Media.SystemSounds]::Beep.Play()
        }
        if ($State.ending -eq "soft" -and $script:sounding -ne "soft") { [System.Media.SystemSounds]::Exclamation.Play() }
        $script:sounding = if ($State.ending) { $State.ending } else { "run" }
    }
    elseif ($script:sounding -and $State.busy -notin "check", "boot") {
        $kind = Get-StudioDisplayPanelKind $State
        $good = if ($script:sounding -eq "soft") { $State.pic -eq "soft" } else { $kind -in "ok", "stopped", "both" -or $State.last -eq "halt" }
        # A notice has a sound of its own.
        if ($script:noticeSent) { Write-Verbose "The notice can be heard." }
        elseif ($good) { [System.Media.SystemSounds]::Asterisk.Play() }
        else { [System.Media.SystemSounds]::Hand.Play() }
        $script:sounding = ""
    }
}

# --- what the user does

# Everything that can be clicked, pressed or dragged ends up here.
function Invoke-TrayAction {
    param([Parameter(Mandatory = $true)][string]$Do, $Value)

    Step-TrayWatch "the action $Do"
    try {
        if ($Do -match '^bright:(external|internal)(?::(end|cancel))?$') {
            # The two displays never share a level. Which kind of brightness the slider of the XDR sets is what the panel shows.
            # The end of a movement brings no level, and none is set then: it would be 0.
            $external = $Matches[1] -eq "external"
            $over = [bool]$Matches[2]
            if ($null -eq $Value) { if ($external) { Complete-StudioDisplayExternalSlide } }
            elseif ($external) { Set-StudioDisplayExternalLevel -Percent $Value -Source $(if ($script:state.hdr -eq "on") { "sdr" } else { "back" }) -End:$over }
            else { Set-StudioDisplayInternalLevel -Percent $Value }
            return
        }
        if ($Do -eq "away") {
            # While Windows asks for the permission, everything loses the focus. That is no click beside the panel.
            if ($ui.uac) { return }
            if ($ui.panel -or $ui.menu) {
                $script:awayAt = $uptime.Elapsed.TotalSeconds
                $script:awayFrom = if ($ui.panel) { "Left" } else { "Right" }
            }
        }
        if ($Do -eq "note:open" -and $Value) { $ui.note = $script:state.note = [string]$Value }
        # Two seconds of the space bar do what the window offers at that moment, without a question: the screen may be dark.
        if ($Do -eq "hold") {
            if (-not $script:state.run -or $script:state.other -or $script:state.ending) { return }
            $Do = if ($script:state.ask -eq "quit" -and $script:state.stuck) { "quit:stop" } elseif ($script:state.was -eq "low") { "soft:go" } else { "stop:go" }
        }
        $state = $script:state
        $wasOpen = $ui.panel -or $ui.menu
        $own = Step-StudioDisplayPanelUi -State $state -Do $Do
        foreach ($pair in $own.GetEnumerator()) { $ui[$pair.Key] = $pair.Value }
        if ($Do -in "win:open", "note:open" -and $ui.win -and -not $ui.panel) { $script:windowAsked = $true }
        Invoke-TrayRequest -Do $Do -State $state
        # Whoever closes the panel with the keyboard goes on from the icon.
        if ($Do -eq "esc" -and $wasOpen -and -not ($ui.panel -or $ui.menu)) { $null = Set-StudioDisplayTrayIconFocus -NotifyIcon $notifyIcon }
    }
    catch { Write-AppLog "The action '$Do' has failed: $($_.Exception.Message) $($_.ScriptStackTrace)" }
    if ($script:leaveNow) { Exit-Tray } else { Update-TrayInterface }
    Step-TrayWatch
}

# A press on the icon takes the focus away from the panel or the menu and closes it. The click that comes with the release must
# not open the same one again, however long the button was held.
function Start-TrayIconClick {
    $script:pressedAt = $uptime.Elapsed.TotalSeconds
}

# The second half of a double click is no click of its own. It has closed what the first half has opened.
function Complete-TrayIconDouble {
    param([System.Windows.Forms.MouseButtons]$Button)

    if (-not $script:doubled) { return }
    $script:doubled = $false
    if (-not $ui.panel -and -not $ui.menu -and -not $script:viewProblem) { Invoke-TrayAction -Do $(if ($Button -eq "Left") { "icon" } else { "icon:menu" }) }
}

function Invoke-TrayIconClick {
    param([System.Windows.Forms.MouseButtons]$Button)

    # Where Windows has told nothing of the press, it was just before.
    $closed = $script:awayAt -ge [Math]::Min($script:pressedAt, $uptime.Elapsed.TotalSeconds) - 0.25
    $script:pressedAt = [double]::MaxValue
    $script:awayAt = -1.0 # for the next click it does not count any more
    if ($closed -and "$Button" -eq $script:awayFrom) { return }
    if ($script:undrawnAt -and $uptime.Elapsed.TotalSeconds - $script:undrawnAt -lt 30) { return } # It is just being started again.
    if (Test-StudioDisplayGuideShown) { Hide-StudioDisplayGuide -Now }
    Complete-TrayGuide # The user has found the icon.
    if ($script:viewProblem) { Show-TrayProblem -Text $viewText -Reason $script:viewProblem; return }
    $place = Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon
    # Windows sends the keys as clicks. Then the pointer is somewhere else.
    $script:byKeyboard = [bool]($place -and -not $place.Contains([System.Windows.Forms.Cursor]::Position))
    # Until the windows are ready, a second click only shows that the user waits.
    if ($script:viewsReady -or -not ($ui.panel -or $ui.menu)) { Invoke-TrayAction -Do $(if ($Button -eq "Left") { "icon" } else { "icon:menu" }) }
    $script:byKeyboard = $false
}

# A brightness key has changed the XDR. The panel shows it on its slider; without the panel, a hint appears on the XDR.
function Show-TrayKeyStep {
    param([int]$To, [int]$Control)

    $percent = Receive-StudioDisplayKeyNotice -To $To -Control $Control
    $connection = $automation.Connection
    if (-not $connection.StudioActive -or -not $script:viewsReady) { return }
    if ($ui.panel) { Update-TrayInterface; return }
    $model = Get-StudioDisplayPanelHintModel -State $script:state -To $percent -Source $(if ($Control -eq 1) { "sdr" } elseif ($Control -eq 2) { "back" })
    if (Test-StudioDisplayHintShown) { Update-StudioDisplayHint -Model $model; return }
    $screen = [System.Windows.Forms.Screen]::AllScreens | Where-Object { $_.DeviceName -eq $connection.StudioSourceName } | Select-Object -First 1
    if ($screen) { Show-StudioDisplayHint -Model $model -Work $screen.WorkingArea }
}

function Invoke-TrayRequest {
    param([string]$Do, [hashtable]$State)

    $settings = $automation.Settings
    switch -Regex ($Do) {
        '^repair:go$' { $null = Request-StudioDisplayRepair }
        '^(ask|win):repair$' { if ($State.alone) { $null = Request-StudioDisplayLook } }
        '^auto:allow$' { $null = Request-StudioDisplayPermission }
        '^auto$' { Set-StudioDisplayAutomationSetting -ByUser -Change @{ AutoRepair = -not $settings.AutoRepair } }
        '^guard$' { Switch-ScreenshotGuard -On (-not $State.guard) }
        '^keys$' { Switch-BrightnessKeys -On ($State.keys -eq "off" -or (Test-PanelKeysDead $State)) } # as the panel shows it
        '^step:(\d+)$' { Set-StudioDisplayAutomationSetting -ByUser -Change @{ KeyStep = [int]$Matches[1] } }
        '^keys:start$' { Switch-BrightnessKeys -On $true }
        '^keys:off$' { Switch-BrightnessKeys -On $false }
        '^hdr$' { $null = Request-StudioDisplayHdr -On ($State.hdr -ne "on") }
        '^lum:again$' { $automation.Requests.Lum = Request-StudioDisplayLum } # The panel data go on with it.
        '^look$' { $null = Request-StudioDisplayLook }
        '^find$' { $null = Request-StudioDisplayScan }
        '^only:go$' { $null = Request-StudioDisplayLayout -Lit One }
        '^only:both$' { $null = Request-StudioDisplayLayout -Lit Both }
        '^only$' { $null = Request-StudioDisplayLayout -Lit $(if ($settings.LitDisplays -eq "One") { "Both" } else { "One" }) }
        '^accept$' {
            Set-StudioDisplayAccepted -Reason $(if ($State.pic -ne "ok" -or $State.miss -eq "nopic") { "Video" } elseif ($State.hdr -eq "lost") { "Hdr" } else { "Lum" })
        }
        '^(stop:go|quit:stop)$' { $null = Request-StudioDisplayRepairStop }
        '^soft:go$' { $null = Request-StudioDisplayRepairStop -Then Fallback }
        '^reboot:go$' {
            $script:restart = Restart-StudioDisplayWindows
            $automation.Restarting = $true
            $script:restartUntil = $uptime.Elapsed.TotalSeconds + 60 # A program with unsaved files can hold it up.
        }
        '^settings$' { Start-Process "ms-settings:display" }
        '^log$' {
            $log = [string]$(if ($State.run) { $script:facts.Repair.LogPath } else { $script:facts.Result.LogPath })
            if ($State.keys -eq "dead" -or -not $log -or -not [IO.File]::Exists($log)) { $log = $logPath }
            Start-Process -FilePath "notepad.exe" -ArgumentList "`"$log`""
        }
        '^folder$' { Start-Process -FilePath "explorer.exe" -ArgumentList "`"$installRoot`"" }
        '^lang:(.+)$' {
            $ui.lang = $Matches[1]
            Set-StudioDisplayAutomationSetting -ByUser -Change @{ Language = $Matches[1] }
        }
        '^quit:go$' { $script:leaveNow = $true }
    }
    Save-StudioDisplayMemory # If the tray gets stuck now, the next one still knows what the user wants.
}

function Exit-Tray {
    Stop-StudioDisplayWatch
    $timer.Stop()
    $levelTimer.Stop()
    $viewTimer.Stop()
    $notifyIcon.Visible = $false
    $context.ExitThread()
}

# The language that the user has chosen, else that of Windows.
function Get-TrayLanguage {
    Resolve-StudioDisplayPanelLanguage -Setting $automation.Settings.Language -Preferred @(Get-StudioDisplayWindowsLanguage)
}

# The first look at the display comes first, unless the user waits: for a tray that was stuck, or for one that has just been installed.
function Get-TrayViewDelay { if ($script:After -or (Test-StudioDisplayPanelRequest -Root $installRoot)) { 300 } else { 2000 } }

# The windows take two seconds to build, most of it to draw them for the first time. So that nobody waits for it, it happens
# once, before anybody opens them, and one part at a time: the tray goes on with its work in between.
function Step-TrayViews {
    $viewTimer.Stop()
    $viewTimer.Interval = 40
    $invoke = { param($Do, $Value) Invoke-TrayAction -Do $Do -Value $Value }
    $near = { Get-StudioDisplayTrayIconRect -NotifyIcon $notifyIcon }
    $state = $script:state.Clone()
    $state.menu = 2
    try {
        switch ($script:viewStep) {
            0 { Initialize-StudioDisplayTheme -Root $installRoot -Dark (Test-StudioDisplayDarkApps) -HighContrast (Test-StudioDisplayHighContrast) }
            1 { Initialize-StudioDisplayPanel -Invoke $invoke -Near $near }
            2 { Update-StudioDisplayPanel -Model (Get-StudioDisplayPanelModel -State $state -Levels (Get-StudioDisplayPanelLevels)) }
            3 { Initialize-StudioDisplayMenu -Invoke $invoke -Near $near; Update-StudioDisplayMenu -Model (Get-StudioDisplayPanelMenuModel -State $state) -Language $state.lang }
            4 { Initialize-StudioDisplayHint -Invoke $invoke }
            5 { Initialize-StudioDisplayRepairWindow -Invoke $invoke }
            6 { Update-StudioDisplayRepairWindow -Model (Get-StudioDisplayRepairWindowModel -State $state -Last (Get-StudioDisplayRepairLast -State $state)) }
        }
        $script:viewStep++
        $script:viewProblem = ""
    }
    catch {
        # Tried again later: Windows may not be ready for it right after its start.
        if ($_.Exception.Message -ne $script:viewProblem) { Write-AppLog "The windows could not be built, part $($script:viewStep): $($_.Exception.Message) $($_.ScriptStackTrace)" }
        $script:viewProblem = $_.Exception.Message
        $viewTimer.Interval = 30000
    }
    if ($script:viewStep -le 6) { $viewTimer.Start(); return }
    $script:viewsReady = $true
    if (-not (Receive-TrayRequest)) { Update-TrayInterface } # The icon may have been clicked already, or the setup program waits.
}

# Some time after the last window has closed, Windows gets the memory back that they have used, two thirds of all that the
# tray has. It takes no longer to open them again.
function Update-TrayMemory {
    $now = $uptime.Elapsed.TotalSeconds
    $open = $ui.panel -or $ui.menu -or ($ui.win -and -not (Test-StudioDisplayRepairWindowAside)) -or (Test-StudioDisplayHintShown) -or (Test-StudioDisplayGuideShown)
    if ($open -or $script:state.run) { $script:nextMemoryAt = $now + 20 }
    elseif ($now -ge $script:nextMemoryAt) {
        $script:nextMemoryAt = [double]::MaxValue
        Clear-StudioDisplayMemory
    }
}

# --- a tray that gets stuck

# If the tray no longer answers, the watch in StudioDisplayShell.ps1 ends it and starts it again. If only its windows are no
# longer drawn, it can do that itself, and choose the moment. If it is gone, the service of the brightness keys starts it.

# Tells the watch that the tray is there, and what it does next.
function Step-TrayWatch {
    param([string]$Doing = "between two steps")
    Step-StudioDisplayWatch -Doing $Doing -ShowWindow ($ui.win -and [bool]$script:state.run)
}

function Update-TrayDrawing {
    $reason = Get-StudioDisplayDrawingError
    if (-not $reason) { return }
    $now = $uptime.Elapsed.TotalSeconds
    if (-not $script:undrawnAt) {
        $script:undrawnAt = $now
        $script:viewsReady = $false
        $script:viewProblem = $reason
        $viewTimer.Stop()
        Clear-StudioDisplayWindows
    }
    # Windows may be asking the user for a permission. A switch that is just at work gets 15 seconds, and so does what a lane is
    # doing: a service that is being switched off counts as off only when it is gone.
    $free = (Test-StudioDisplayLaneFree -Name Start) -and (Test-StudioDisplayLaneFree -Name Work) -and -not $script:stopping.Count -and -not $automation.Child
    if ($ui.uac -or (-not $free -and $now - $script:undrawnAt -lt 15)) { return }
    Restart-StudioDisplayTray -Reason "The windows of the tray are no longer drawn: $($reason.TrimEnd('.', '。', ' '))."
}

# --- start

# An error in an event is logged. Without this, .NET offers to end the tray.
[System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
[System.Windows.Forms.Application]::add_ThreadException({
    param($source, $eventArgs)
    Write-AppLog "Unexpected error: $($eventArgs.Exception.Message)"
})

Write-AppLog "$appName tray started with PID $PID."

$context = $notifyIcon = $timer = $levelTimer = $viewTimer = $keyWindow = $powerModeHandler = $null
$uptime = [Diagnostics.Stopwatch]::StartNew() # The times below are its seconds, because the clock can be set back.
$nextServiceCheckAt = $nextBrightnessRestoreAt = $nextScreenshotGuardStartAt = 0
$brightnessRestoreAttempts = 0
$keysAskedAt = [DateTime]::MinValue
$wanted = @{}                       # switches that take a moment, as the user wants them
$stopping = New-Object Collections.Generic.List[object]
$state = $null                      # what is shown now, and the facts that it comes from
$facts = $null
$viewsReady = $windowAsked = $leaveNow = $stuckTold = $byKeyboard = $noticeSent = $false
$guideWanted = $false               # the guide to the icon has still to be shown
$guideBeside = $null                # where the setup window is that has asked for it
$iconShown = $sounding = $lastAutomationError = $levelsShown = ""
$viewStep = 0
$viewProblem = ""
$nextQuietAt = 30
$undrawnAt = 0                      # since when it is known that the windows are no longer drawn
$nextMemoryAt = 60
$awayAt = -1.0                      # when a click elsewhere has closed the panel or the menu, and which button opens that one
$awayFrom = ""
$pressedAt = [double]::MaxValue     # when a button went down on the icon
$doubled = $false
$nextBeepAt = 0
$restart = $null
$restartUntil = 0
$trayIsAdministrator = Test-IsAdministrator
$lidPresent = $false

try {
    Step-StudioDisplayWatch -Doing "starting: how the display was" -ShowWindow $ShowWindow
    New-StudioDisplayAutomation -Root $installRoot -TaskName "$appName Auto Repair" -SkipStartup:$ReloadWithoutDisplayRepair -TrayBefore $trayBefore -Slept:$Slept
    Step-StudioDisplayWatch -Doing "starting: the words, the lanes and the icon" -ShowWindow $ShowWindow
    Initialize-StudioDisplayScreenWatch
    $brightnessStoppedByUser = -not $automation.Settings.BrightnessKeys
    $screenshotGuardStoppedByUser = -not $automation.Settings.ScreenshotGuard
    $lidPresent = Test-StudioDisplayLidPresent

    $words = @(Join-Path $installRoot "StudioDisplayPanel.strings.json") + @(Get-ChildItem -LiteralPath $installRoot -Filter "StudioDisplayPanel.strings.*.json" -File | ForEach-Object { $_.FullName })
    $gaps = @(Initialize-StudioDisplayPanelText -Path $words)
    if ($gaps) { Write-AppLog "These words are missing and are shown in another language: $($gaps -join ', ')" }
    $ui = New-StudioDisplayPanelUi
    $ui.lang = Get-TrayLanguage

    Initialize-StudioDisplayLane -Name Start -Load (Join-Path $installRoot "StudioDisplayProcess.ps1")
    Initialize-StudioDisplayLane -Name Work -Load (Join-Path $installRoot "StudioDisplayProcess.ps1"), (Join-Path $installRoot "StudioDisplayState.ps1"), (Join-Path $installRoot "StudioDisplayHid.ps1")
    Initialize-StudioDisplayPanelData -Root $installRoot

    $context = New-Object System.Windows.Forms.ApplicationContext
    $notifyIcon = New-Object System.Windows.Forms.NotifyIcon
    $levelTimer = New-Object System.Windows.Forms.Timer
    $levelTimer.Interval = 250
    Update-TrayInterface
    $notifyIcon.Visible = $true
    $notifyIcon.add_MouseDown({ Start-TrayIconClick })
    $notifyIcon.add_MouseClick({ param($source, $eventArgs) Invoke-TrayIconClick -Button $eventArgs.Button })
    $notifyIcon.add_MouseDoubleClick({ $script:doubled = $true })
    $notifyIcon.add_MouseUp({ param($source, $eventArgs) Complete-TrayIconDouble -Button $eventArgs.Button })

    $keyWindow = New-StudioDisplayKeyWindow -Arrived { param($To, $Control) Show-TrayKeyStep -To $To -Control $Control } -Changed {
        $script:iconShown = ""
        if ($script:viewStep) { Set-StudioDisplayTheme -Dark (Test-StudioDisplayDarkApps) -HighContrast (Test-StudioDisplayHighContrast) }
        Update-TrayInterface
    }

    # Windows sends this after classic sleep and hibernation. After Modern Standby it does not, so the automation also
    # notices that the timer stood still.
    $powerModeHandler = [Microsoft.Win32.PowerModeChangedEventHandler]{
        param($source, $eventArgs)
        if ($eventArgs.Mode -eq [Microsoft.Win32.PowerModes]::Resume) { $script:automation.Slept = $true }
    }
    [Microsoft.Win32.SystemEvents]::add_PowerModeChanged($powerModeHandler)

    # --- the timers
    $levelTimer.add_Tick({
        # Only while the panel is open: what the sliders show.
        if (-not $ui.uac -and (Test-StudioDisplayPanelLeft)) { Invoke-TrayAction -Do "away"; return }
        Update-TrayLevels
        $levels = Get-StudioDisplayPanelLevels
        $shown = "$($levels.External.Values) $($levels.Internal.Values)"
        if ($shown -ne $script:levelsShown) {
            $script:levelsShown = $shown
            Update-TrayInterface
        }
    })
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 1000
    $timer.add_Tick({
        Step-TrayWatch "looking at the display"
        try {
            $stuck = Receive-StudioDisplayStuckTime
            if ($stuck) { $automation.LastStepAt = $automation.LastStepAt.AddSeconds($stuck) } # It would count as sleep.
            Invoke-StudioDisplayAutomation
            $script:lastAutomationError = ""
        }
        catch {
            # The same error every second would only fill the log.
            $message = $_.Exception.Message
            if ($message -ne $script:lastAutomationError) { Write-AppLog "Watching the display failed: $message $($_.ScriptStackTrace)" }
            $script:lastAutomationError = $message
        }
        Step-TrayWatch "the services and the windows"
        Update-TrayDrawing
        $now = $uptime.Elapsed.TotalSeconds
        if ($script:viewsReady) { Update-TrayMemory }
        Update-TrayStopping
        if (-not $ui.panel) { Update-TrayLevels }
        if ($script:restartUntil) {
            $refused = $script:restart -and $script:restart.HasExited -and $script:restart.ExitCode -ne 0
            if ($refused) { Write-AppLog "Windows did not agree to restart: code $($script:restart.ExitCode)." }
            if ($refused -or $now -ge $script:restartUntil) { $automation.Restarting = $false; $script:restartUntil = 0 }
        }

        $due = $now -ge $script:nextServiceCheckAt
        if ($due) {
            $script:nextServiceCheckAt = $now + 3
            if (Restore-StudioDisplayTrayIcon -NotifyIcon $notifyIcon) { Write-AppLog "The taskbar had lost the icon. It is there again." }
            Save-StudioDisplayWorkerError # why a service has ended
            Restore-HdrScreenshotGuard
            Restore-BrightnessServicesWhenSafe
        }
        if ($now -ge $script:nextQuietAt) {
            $script:nextQuietAt = $now + 300
            foreach ($program in Disable-StudioDisplayMakerNotice) { Write-AppLog "The notifications of $program are switched off. They comment on the brightness after every brightness key." }
        }
        if (Receive-TrayRequest) { return }
        # With nothing open and nothing going on, the icon is brought up to date every three seconds.
        if ($due -or $ui.panel -or $ui.menu -or $ui.win -or $ui.uac -or $script:state.run -or $script:state.busy -or $automation.Notice) { Update-TrayInterface }
        if ($script:ShowWindow -and $script:viewsReady -and ($automation.Connection -or $automation.RepairSeen)) {
            $script:ShowWindow = $false
            if ($script:state.run) { Invoke-TrayAction -Do "win:open" }
        }
        if ($script:leaveNow) { Exit-Tray }
        Step-TrayWatch
    })
    $viewTimer = New-Object System.Windows.Forms.Timer
    $viewTimer.Interval = Get-TrayViewDelay
    $viewTimer.add_Tick({ Step-TrayViews })
    $viewTimer.Start()
    $timer.Start()
    Set-StudioDisplayWatchIcon -NotifyIcon $notifyIcon
    [System.Windows.Forms.Application]::Run($context)
}
finally {
    Stop-StudioDisplayWatch
    foreach ($clock in $timer, $levelTimer, $viewTimer) { if ($clock) { $clock.Dispose() } }
    if ($viewsReady) { Close-StudioDisplayWindows }
    Hide-StudioDisplayToast
    if ($notifyIcon) {
        $notifyIcon.Visible = $false
        $icon = $notifyIcon.Icon
        $notifyIcon.Dispose()
        if ($icon) { $icon.Dispose() }
    }
    if ($keyWindow) { $keyWindow.Dispose() }
    if ($powerModeHandler) { [Microsoft.Win32.SystemEvents]::remove_PowerModeChanged($powerModeHandler) }
    $hangs = -not (Test-StudioDisplayLaneFree -Name External) -or -not (Test-StudioDisplayLaneFree -Name Internal)
    Close-StudioDisplayPanelData

    # Leaving is the only time when the tray waits for the services.
    $null = Stop-StudioDisplayBrightnessControl -Root $installRoot
    $null = Stop-StudioDisplayScreenshotGuard -Root $installRoot
    Remove-Item -LiteralPath $trayPidFile -Force -ErrorAction SilentlyContinue
    Write-AppLog "$appName tray stopped."
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
# A display that does not answer over USB would keep this process alive, without an icon, for as long as it is silent.
if ($hangs) { [Environment]::Exit(0) }
