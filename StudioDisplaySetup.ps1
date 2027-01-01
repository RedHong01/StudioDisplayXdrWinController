[CmdletBinding()]
param([switch]$Remove, [string]$Language, [string]$Desktop)

# The window of the installer: it installs, updates or removes the controller. It is the repair window of the program with
# other words. The work is done by Install-StudioDisplayTools.ps1 and Uninstall-StudioDisplayTools.ps1 in a process of their
# own; this one only reads what they say. StudioDisplaySetup.exe unpacks all files into a temporary folder and starts this
# script there, and Uninstall.exe starts it with -Remove.

$ErrorActionPreference = "Stop"

$root = $PSScriptRoot
$installRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"
$setupOpen = New-Object Threading.Mutex $false, "StudioDisplaySetupWindow" # While this window is there, the program starts no second one.
foreach ($module in "Process", "State", "Shell") { . (Join-Path $root "StudioDisplay$module.ps1") }
[void](Initialize-StudioDisplayShell)
foreach ($module in "PanelState", "Theme", "Panel", "RepairWindow") { . (Join-Path $root "StudioDisplay$module.ps1") }

# --- the words

$files = @(Join-Path $root "StudioDisplayPanel.strings.json") + @(Get-ChildItem -LiteralPath $root -Filter "StudioDisplayPanel.strings.*.json" -File | ForEach-Object { $_.FullName })
[void](Initialize-StudioDisplayPanelText -Path $files)
if (-not $Language) { $Language = Resolve-StudioDisplayPanelLanguage -Preferred (Get-StudioDisplayWindowsLanguage) }
$setupWords = ([IO.File]::ReadAllText((Join-Path $root "StudioDisplaySetup.strings.json"), [Text.Encoding]::UTF8) | ConvertFrom-Json).$Language
$version = if ([IO.File]::Exists("$root\VERSION")) { [IO.File]::ReadAllText("$root\VERSION").Trim() } else { "" }

$setup = @{
    Phase = "ask"           # ask, driver, run, done or failed
    Kind = "install"        # install, update, same or remove
    Old = ""
    Step = 0; Said = "check"; Times = @(); StepAt = $null
    Process = $null; Output = ""; Errors = ""
    TooOld = -not $Remove -and [Environment]::OSVersion.Version.Build -lt 26100 # Before Windows 11 24H2, nobody tells whether HDR is on.
    Asks = $true; StopAsks = $false; NoTask = $false; OtherAccount = $false; NotRunning = $false; Left = @()
    Waits = $null           # for how long the program has been asked for something, until it takes that
    Opens = $false          # the user has asked for its panel
    HasDriver = $false; Driver = $false # whether a repair has installed the monitor driver, and whether it goes, too
    Why = ""                # a key of fail, and for "other" what the script has said
    Reason = ""
    Exit = 1
}
if ($Remove) { $setup.Kind = "remove" }
elseif ([IO.File]::Exists("$installRoot\StudioDisplayManager.ps1")) {
    # The versions before 0.2.0 did not say which one they are.
    $setup.Old = if ([IO.File]::Exists("$installRoot\VERSION")) { [IO.File]::ReadAllText("$installRoot\VERSION").Trim() } else { "0.1.x" }
    $setup.Kind = if ($setup.Old -eq $version) { "same" } else { "update" }
}

# Windows asks for permission only when the task of the automatic repair has to be registered, changed or deleted.
function Test-SetupPermission {
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $task = $service.GetFolder("\").GetTask("Studio Display XDR Win Controller Auto Repair")
    }
    catch { $task = $null }
    if ($Remove) { return $task -or (-not $setup.HasDriver -and (Test-StudioDisplayDriverCertificate)) }
    if ("$($task.State)" -eq "1") { return $false } # The user has disabled it, and it stays that way.
    -not (Test-StudioDisplayRepairTask -Task $task -ScriptPath "$installRoot\Invoke-StudioDisplayAutoRepair.ps1")
}
if ($Remove) {
    # Windows keeps a copy of every driver, also of one that has stayed when the program was removed before.
    try { $setup.HasDriver = [IO.Directory]::GetDirectories("$env:SystemRoot\System32\DriverStore\FileRepository", "studiodisplayxdrbootcampstylemonitor.inf_*").Count -gt 0 }
    catch { Write-Verbose "The drivers could not be listed: $($_.Exception.Message)" }
}
$setup.Asks = Test-SetupPermission

function Get-SetupText {
    param([string]$Text, [string]$Why)
    if ($setupWords.name -match "^\p{IsCJKUnifiedIdeographs}") { $Text = $Text -replace " ?\{name\} ?", "{name}" } # Chinese has no spaces.
    $Text.Replace("{name}", $setupWords.name).Replace("{new}", $version).Replace("{old}", $setup.Old).Replace("{why}", $Why)
}

# --- what the window shows

function Get-SetupModel {
    $s = $setup
    $removes = $s.Kind -eq "remove"
    $btn = $setupWords.btn
    $m = @{
        lang = $Language; steps = $setupWords.steps.$(if ($removes) { "remove" } else { "install" }); label = Get-SetupText $setupWords.label[[int]$removes]
        shut = (Get-PanelWords @{ lang = $Language }).win.close; aside = (Get-PanelWords @{ lang = $Language }).win.aside
        step = $s.Step; times = $s.Times; sums = @(); f = 0.0; pct = $null; meta = ""; next = $null; note = ""; links = @(); primary = $null; second = $null; act = 0; acts = $null; black = $false
        name = "$($s.Phase) $($s.Said)"
    }
    $log = @{ label = $btn.log; do = "log" }
    switch ($s.Phase) {
        "ask" {
            $m.kind = "running"; $m.tone = "run"; $m.step = 0; $m.asking = $true
            $m.word = $setupWords.word.$(if ($s.Kind -eq "same") { "install" } else { $s.Kind })
            $m.title, $m.desc = $setupWords.ask.($s.Kind)
            if ($s.Asks) { $m.next = $setupWords.uac }
            $m.primary = @{ label = $btn.($s.Kind); do = "setup:go" }
            $m.second = @{ label = $btn.cancel; do = "win:close" }
            if ($s.TooOld) {
                $m.tone = "act"; $m.asking = $false; $m.next = $null
                $m.title, $m.desc = $setupWords.ask.old
                $m.primary = @{ label = $btn.close; do = "win:close" }
                $m.second = $null
            }
        }
        "driver" {
            # The second button has the keyboard focus, so it is the one that changes less.
            $m.kind = "running"; $m.tone = "act"; $m.step = 0; $m.asking = $true; $m.word = $setupWords.word.remove
            $m.title, $m.desc = $setupWords.ask.driver
            $m.primary = @{ label = $btn.dropDriver; do = "driver:drop" }
            $m.second = @{ label = $btn.keepDriver; do = "driver:keep" }
        }
        "run" {
            $m.kind = "running"; $m.tone = "run"
            $m.word = $setupWords.word.$(if ($removes) { "removing" } elseif ($s.Kind -eq "update") { "updating" } else { "installing" })
            $m.title, $m.desc = $setupWords.run.($s.Said)
            if ($s.Said -like "*ermission" -or $s.StopAsks) { $m.next = $setupWords.uac }
            $passed = $s.StepAt.Elapsed.TotalSeconds
            $m.f = 0.92 * (1 - [Math]::Exp(-$passed / 6))
            $m.pct = [int](20 * $s.Step + 20 * $m.f)
            $m.bar = $m.word
            $m.meta = Get-PanelSpan (Get-PanelWords @{ lang = $Language }) $passed
        }
        "done" {
            $m.kind = "done"; $m.tone = "done"; $m.step = 5
            $m.word = $setupWords.word.$(if ($removes) { "removed" } elseif ($s.Kind -eq "update") { "updated" } else { "installed" })
            $m.title, $m.desc = $setupWords.done.$(
                if ($removes) { if ($s.Left.Count) { "left" } elseif ($s.HasDriver -and -not $s.Driver) { "kept" } else { "remove" } }
                elseif ($s.NotRunning) { "notRunning" } elseif ($s.OtherAccount) { "otherAccount" } elseif ($s.NoTask) { "noTask" } else { "install" })
            $m.act = [int]$s.NotRunning # Only what has another number is read out again.
            $m.second = @{ label = $btn.close; do = "win:close" }
            if (-not $removes) { $m.primary = @{ label = $btn.open; do = "setup:open"; wait = $s.Opens }; $m.links = @(, $log) }
            elseif ($s.Left.Count) { $m.primary = @{ label = $btn.again; do = "setup:go" } } # for a permission that was refused by mistake
            else { $m.primary = $m.second; $m.second = $null }
        }
        "failed" {
            $m.kind = "failed"; $m.tone = "fail"
            $m.word = $setupWords.word.$(if ($removes) { "kept" } else { "failed" })
            $m.title, $m.desc = $setupWords.fail.($s.Why)
            $m.primary = @{ label = $btn.again; do = "setup:go" }
            $m.second = @{ label = $btn.close; do = "win:close" }
            $m.links = @(, $log)
        }
    }
    $why = if ($s.Phase -eq "done") { $s.Left -join ", " } else { $s.Reason }
    $m.title = Get-SetupText $m.title $why
    $m.desc = Get-SetupText $m.desc $why
    $m.say = @($m.word, $m.title, $m.desc, "$($m.next)") -ne "" -join ". "
    $m
}

function Update-SetupWindow { Update-StudioDisplayRepairWindow -Model (Get-SetupModel) }

function Set-SetupStep {
    param([int]$Step, [string]$Said)

    while ($setup.Times.Count -lt $Step) { $setup.Times += (Get-Date).ToString("HH:mm") }
    if ($setup.Step -ne $Step -or $setup.Said -ne $Said) { $setup.StepAt.Restart() }
    $setup.Step = $Step
    $setup.Said = $Said
}

# --- the work

function Start-Setup {
    $setup.Phase = "run"; $setup.Step = 0; $setup.Said = "check"; $setup.Times = @(); $setup.NoTask = $setup.NotRunning = $setup.OtherAccount = $setup.StopAsks = $setup.Opens = $false; $setup.Left = @(); $setup.Why = $setup.Reason = ""; $setup.Waits = $null
    $setup.StepAt = [Diagnostics.Stopwatch]::StartNew()
    $folder = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplaySetup-logs"
    [void][IO.Directory]::CreateDirectory($folder)
    $setup.Output = Join-Path $folder "$PID.txt"
    $setup.Errors = Join-Path $folder "$PID.errors.txt"
    foreach ($file in $setup.Output, $setup.Errors) { [IO.File]::WriteAllText($file, "") }
    # Windows shows its question in front only if the program in front has allowed that.
    Grant-StudioDisplayForeground -ProcessId -1
    $script = if ($setup.Kind -eq "remove") { "Uninstall-StudioDisplayTools.ps1" } else { "Install-StudioDisplayTools.ps1" }
    $arguments = "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", "`"$(Join-Path $root $script)`"" + @(if ($setup.Driver) { "-RemoveDriver" })
    try { $setup.Process = Start-Process -FilePath (Resolve-StudioDisplayPowerShellExe) -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput $setup.Output -RedirectStandardError $setup.Errors }
    catch {
        $setup.Phase = "failed"; $setup.Why = "other"; $setup.Reason = $_.Exception.Message
        return
    }
    $null = $setup.Process.Handle
    $clock.Start()
}

# Asks the program for its panel or for the guide to its icon. It takes that when its windows are built, some seconds after its
# start; until then this window stays and says that it is at work. Windows lets the panel come to the front because this window is there.
function Request-SetupShow {
    param([string]$Show)

    $sheet = $studioDisplayRepairView.Parts.Sheet
    $from = $sheet.PointToScreen([Windows.Point]::new(0, 0))
    $to = $sheet.PointToScreen([Windows.Point]::new($sheet.ActualWidth, $sheet.ActualHeight))
    Write-StudioDisplayPanelRequest -Root $installRoot -Show $Show -Beside $from.X, $from.Y, $to.X, $to.Y
    $setup.Opens = $Show -eq "panel"
    $setup.Waits = [Diagnostics.Stopwatch]::StartNew()
    # The second half of a double click would bring this window back before the panel, which closes then.
    if ($setup.Opens) { [StudioDisplayLook.Native]::Raises($studioDisplayRepairView.Window, $false) }
    $clock.Start()
}

function Step-SetupRequest {
    $taken = -not (Test-StudioDisplayPanelRequest -Root $installRoot)
    if ($taken -or $setup.Waits.Elapsed.TotalSeconds -ge 20) {
        $clock.Stop()
        $setup.Waits = $null
        if ($setup.Opens -and $taken) { Close-Setup; return }
        # It may have ended meanwhile, or this PC is slow.
        if (-not $taken) { $setup.NotRunning = -not (Test-StudioDisplayMutexHeld -Name "StudioDisplayManager") }
        if ($setup.Opens) { $setup.Opens = $false; [StudioDisplayLook.Native]::Raises($studioDisplayRepairView.Window, $true) }
        Complete-Setup
    }
    elseif ($setup.Opens) { Grant-StudioDisplayForeground -ProcessId -1 } # Every click takes that permission away again.
    Update-SetupWindow
}

function Complete-Setup {
    $setup.Phase = "done"
    while ($setup.Times.Count -lt 5) { $setup.Times += (Get-Date).ToString("HH:mm") }
}

# Each line that the script writes says what it has done, so the next step begins.
function Step-Setup {
    if ($setup.Waits) { Step-SetupRequest; return }
    $over = $setup.Process.HasExited
    if ($over) { $setup.Process.WaitForExit() } # Its files are open until it has quite ended.
    $text = Read-StudioDisplayConsoleText -Path $setup.Output
    # The step of the permission is shown only when Windows asks for one, which the scripts say just before.
    $steps = if ($setup.Kind -eq "remove") {
        @("needs one approval from Windows", 2, "removePermission"), @("files are being deleted\.", 3, "removeFiles"), @("files deleted\.", 4, "removeCheck")
    }
    else {
        # At the first installation there is no version that has to be stopped.
        @("files are complete\.", $(if ($setup.Kind -eq "install") { 2 } else { 1 }), $(if ($setup.Kind -eq "install") { "files" } else { "stop" })), @("(stopped|is not running)\.", 2, "files"), @("needs one approval from Windows", 3, "permission"),
        @("repair task (registered|is already registered|is disabled|was not brought|could not be)", 4, "open")
    }
    $at = if ($setup.Kind -eq "remove") { 1, "removeStop" } else { 0, "check" }
    foreach ($step in $steps) { if ($text -match $step[0]) { $at = $step[1], $step[2] } }
    # A repair that has begun meanwhile can take minutes.
    if ($text.LastIndexOf("A display repair has begun.") -gt [Math]::Max($text.LastIndexOf("stopped."), $text.LastIndexOf("is not running."))) { $at[1] = "repair" }
    Set-SetupStep $at[0] $at[1]
    $setup.StopAsks = $at[1] -in "stop", "removeStop" -and $text -match "Windows asks for approval to stop it" # an old version with administrator rights
    $setup.NoTask = $text -match "repair task (could not be registered|was not brought up to date|is disabled)"
    $setup.OtherAccount = $text -match "given by another\s+account" # PowerShell can break the line just there.
    $setup.NotRunning = $text -match "is installed but not running"
    if ($over) {
        $clock.Stop()
        $code = $setup.Process.ExitCode
        $setup.Left = @([regex]::Matches($text, "(?m)^Left: (.+)$") | ForEach-Object { $_.Groups[1].Value.Trim() })
        if ($code -eq 0 -or ($code -eq 3 -and $setup.Kind -eq "remove")) {
            $setup.Exit = 0
            # The last step is over when the program is ready and shows where its icon is.
            if ($setup.Kind -ne "remove" -and -not $setup.NotRunning) { try { Request-SetupShow "guide" } catch { Write-Verbose "The program cannot be asked: $($_.Exception.Message)" } }
            if (-not $setup.Waits) { Complete-Setup }
        }
        else {
            $problem = Read-StudioDisplayConsoleText -Path $setup.Errors
            $setup.Phase = "failed"
            $setup.Exit = 1
            $setup.Why = if ($problem -match "A display repair is running") { "repair" } elseif ($problem -match "permission of Windows is missing") { "task" } elseif ($problem -match "could not be stopped") { "stop" } elseif ($problem -match "is missing next to the installer|is damaged") { "damaged" } elseif ($problem -match "(\S+) could not be replaced") { "held" } else { "other" }
            # PowerShell breaks its messages after 120 characters, so of most of them there is only the beginning.
            $setup.Reason = if ($setup.Why -eq "held") { $Matches[1] } else { [string]@($problem -split "\r?\n" | Where-Object { $_ -match "\S" })[0] }
        }
        try {
            [IO.File]::AppendAllText($setup.Output, "`r`n$(if ([IO.File]::Exists($setup.Errors)) { [IO.File]::ReadAllText($setup.Errors) })exit code $code`r`n")
            [IO.File]::Delete($setup.Errors)
        }
        catch { Write-Verbose "The log is not complete: $($_.Exception.Message)" } # Another program can hold it.
    }
    Update-SetupWindow
}

function Invoke-Setup {
    param([string]$Do)

    switch ($Do) {
        "setup:go" {
            # Only a repair on some computers has installed the driver, so only there it is asked for.
            if ($setup.HasDriver -and $setup.Phase -eq "ask") { $setup.Phase = "driver" }
            else { Start-Setup }
        }
        "driver:keep" { $setup.Driver = $false; Start-Setup }
        "driver:drop" { $setup.Driver = $true; Start-Setup }
        "setup:open" {
            try {
                if (-not (Test-StudioDisplayMutexHeld -Name "StudioDisplayManager")) { [void](Start-StudioDisplayScript -Path (Join-Path $installRoot "Start-StudioDisplayManager.ps1")) }
                Request-SetupShow "panel"
            }
            catch { $setup.NotRunning = $true }
        }
        "log" { Start-Process -FilePath "notepad.exe" -ArgumentList "`"$($setup.Output)`""; return }
        { $_ -in "win:close", "esc" } {
            if ($setup.Phase -ne "run") { Close-Setup } # What has begun goes on to its end.
            return
        }
        default { return }
    }
    Update-SetupWindow
}

function Close-Setup {
    $clock.Stop()
    $setup.Waits = $null
    Close-StudioDisplayWindows
    [Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown()
}

# --- the window

Initialize-StudioDisplayTheme -Root $root -Dark (Test-StudioDisplayDarkApps) -HighContrast (Test-StudioDisplayHighContrast)
Initialize-StudioDisplayRepairWindow -Invoke { param($Do, $Value) Invoke-Setup $Do }
$clock = New-Object Windows.Threading.DispatcherTimer
$clock.Interval = [TimeSpan]::FromMilliseconds(250)
$clock.add_Tick({ Step-Setup })
Show-StudioDisplayRepairWindow -Model (Get-SetupModel)
$sign = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplaySetup-$PID.open" # The program that has started this one takes its note away.
[IO.File]::WriteAllText($sign, "")
[Windows.Threading.Dispatcher]::Run()
[IO.File]::Delete($sign)
if ($Remove -and $setup.Phase -eq "done" -and -not $setup.Left.Count) { try { [IO.Directory]::Delete((Split-Path -Parent $setup.Output), $true) } catch { Write-Verbose "The logs stay: $($_.Exception.Message)" } }
if ($Remove -and $root -like "*\StudioDisplaySetup-*") {
    # Nobody waits for this one, and its fonts are in use until it has ended. So another one deletes the folder.
    $command = "Wait-Process -Id $PID -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1; Remove-Item -LiteralPath '$($root.Replace("'", "''"))' -Recurse -Force"
    Start-Process -FilePath (Resolve-StudioDisplayPowerShellExe) -ArgumentList "-NoProfile", "-Command", "`"$command`"" -WindowStyle Hidden -WorkingDirectory ([IO.Path]::GetTempPath())
}
exit $setup.Exit
