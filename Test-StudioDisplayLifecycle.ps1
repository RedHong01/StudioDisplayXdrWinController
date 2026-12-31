[CmdletBinding()]
param([string]$SourceRoot)

# Checks installing, starting and stopping in a temporary folder. The installed copy, its processes, the
# scheduled task and the real autostart entries are never touched. Exits with 1 when a check fails.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

$script:failed = 0
$script:passed = 0
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail = "")

    if ($Condition) { $script:passed++; Write-Host "[PASS] $Name" }
    else { $script:failed++; Write-Host "[FAIL] $Name $Detail" }
}

function Get-ScriptAst {
    param([string]$Name)
    [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot $Name), [ref]$null, [ref]$null)
}

function Get-ScriptFunction {
    param([string]$File, [string]$Name)
    (Get-ScriptAst $File).Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $Name }, $true).Extent.Text
}

function Get-ListedFiles {
    param([string]$File, [string]$Variable)
    $assignment = (Get-ScriptAst $File).Find({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq "`$$Variable" }, $true)
    @($assignment.Right.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
}

. (Join-Path $SourceRoot "StudioDisplayProcess.ps1")

function Wait-PidFileProcess {
    param([string]$Path)

    $deadline = (Get-Date).AddSeconds(20)
    while (-not ($process = Get-StudioDisplayPidFileProcess -Path $Path) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 50 }
    $process
}

# --- Source files ---------------------------------------------------------------------------------------------
$scripts = @(Get-ChildItem -LiteralPath $SourceRoot -Filter *.ps1)
$broken = @(foreach ($file in $scripts) {
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
    if ($parseErrors) { "$($file.Name): $($parseErrors[0].Message)" }
})
Assert-That "every script parses" ($broken.Count -eq 0) ($broken -join "; ")

$unmarked = @(foreach ($file in $scripts) {
    $bytes = [IO.File]::ReadAllBytes($file.FullName)
    $marked = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if (-not $marked -and ($bytes | Where-Object { $_ -gt 127 } | Select-Object -First 1)) { $file.Name }
})
Assert-That "scripts with non-ASCII text have a byte-order mark" ($unmarked.Count -eq 0) ($unmarked -join ", ")

$unquoted = @(foreach ($file in $scripts) {
    $starts = (Get-ScriptAst $file.Name).FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq "Start-Process" }, $true)
    foreach ($start in $starts) {
        foreach ($list in $start.FindAll({ param($node) $node -is [System.Management.Automation.Language.ArrayLiteralAst] }, $true)) {
            for ($i = 0; $i -lt $list.Elements.Count - 1; $i++) {
                if ($list.Elements[$i].Extent.Text -eq '"-File"' -and $list.Elements[$i + 1].Extent.Text -notlike '*`"*') { "$($file.Name):$($list.Elements[$i].Extent.StartLineNumber)" }
            }
        }
    }
})
Assert-That "every script path given to Start-Process is quoted" ($unquoted.Count -eq 0) ($unquoted -join ", ")

$installed = Get-ListedFiles "Install-StudioDisplayManager.ps1" "installedFiles"
$obsolete = Get-ListedFiles "Install-StudioDisplayManager.ps1" "obsoleteFiles"
$released = Get-ListedFiles "Build-Release.ps1" "scriptFiles"
$absent = @($installed + $released | Where-Object { -not (Test-Path -LiteralPath (Join-Path $SourceRoot $_)) })
Assert-That "every installed and released file exists" ($absent.Count -eq 0) ($absent -join ", ")
# Only scripts are found missing by the scripts that load them. The rest has to be named by somebody, or nobody needs it.
# The icon of the setup program is part of that program, and what a script has written beside itself is known to Git.
$known = $installed + "StudioDisplaySetup.ico" + @(Get-Content -LiteralPath (Join-Path $SourceRoot ".gitignore") -ErrorAction SilentlyContinue)
$loose = @(Get-ChildItem -LiteralPath $SourceRoot -File | Where-Object { $_.Extension -in ".xaml", ".json", ".ico" -and $_.Name -notin $known } | ForEach-Object { $_.Name })
Assert-That "words, windows and icons are installed, too" ($loose.Count -eq 0) ($loose -join ", ")
$notReleased = @($installed | Where-Object { $_ -notin $released })
Assert-That "every installed file is part of the release" ($notReleased.Count -eq 0) ($notReleased -join ", ")
$notInstalled = @(foreach ($name in $installed) {
    [regex]::Matches([IO.File]::ReadAllText((Join-Path $SourceRoot $name)), 'Join-Path\s+\$(?:PSScriptRoot|installRoot)\s+["''](?<name>[\w-]+\.ps1)["'']') |
        ForEach-Object { $_.Groups["name"].Value } | Where-Object { $_ -notin $installed + $obsolete } | ForEach-Object { "$name needs $_" }
}) | Sort-Object -Unique
Assert-That "installed scripts only use installed scripts" (@($notInstalled).Count -eq 0) ($notInstalled -join ", ")
$retired = @($obsolete | Where-Object { $_ -in $installed + $released })
Assert-That "retired files are neither installed nor released" ($retired.Count -eq 0) ($retired -join ", ")

$mismatched = @(foreach ($worker in $StudioDisplayWorkers.Keys) {
    $text = [IO.File]::ReadAllText((Join-Path $SourceRoot "$worker.ps1"))
    if ($text -notmatch "(?m)^\`$mutexName = `"$($StudioDisplayWorkers[$worker].Mutex)`"\s*$" -or -not $text.Contains("`"$worker.pid`"")) { $worker }
})
Assert-That "every worker uses the mutex and pid file that the others look for" ($StudioDisplayWorkers.Count -eq 3 -and $mismatched.Count -eq 0) ($mismatched -join ", ")

# --- Processes ------------------------------------------------------------------------------------------------
$name = "Studio Display $([char]0x5F20)$([char]0x4E09) O'Neil $PID"
$folder = Join-Path ([IO.Path]::GetTempPath()) $name
New-Item -ItemType Directory -Force -Path $folder | Out-Null
$registryKey = "HKCU:\Software\StudioDisplayLifecycleTest$PID"
$started = New-Object System.Collections.Generic.List[object]
try {
    $sleeper = Join-Path $folder "Sleeper.ps1"
    [IO.File]::WriteAllText($sleeper, 'param([string]$Mutex) $held = New-Object System.Threading.Mutex($true, $Mutex); Set-Content -LiteralPath (Join-Path $PSScriptRoot "Sleeper.pid") -Value $PID; Start-Sleep -Seconds 60')
    $quitter = Join-Path $folder "Quitter.ps1"
    [IO.File]::WriteAllText($quitter, 'param([string]$Text) Set-Content -LiteralPath (Join-Path $PSScriptRoot "Quitter.txt") -Value $Text -Encoding UTF8; exit 7')

    $process = Start-StudioDisplayScript -Path $quitter -Arguments "-Text", '"two words"'
    $started.Add($process)
    $ended = $process.WaitForExit(20000)
    $said = Get-Content -LiteralPath (Join-Path $folder "Quitter.txt") -Encoding UTF8 -ErrorAction SilentlyContinue
    Assert-That "a script runs from a folder with spaces, an apostrophe and Chinese characters" ($ended -and $said -eq "two words") "ended=$ended text=$said"
    Assert-That "its exit code is available" ($process.ExitCode -eq 7) "code=$($process.ExitCode)"
    $brackets = Join-Path $folder "a [b] c"
    [IO.Directory]::CreateDirectory($brackets) | Out-Null
    Copy-Item -LiteralPath $quitter -Destination $brackets
    $process = Start-StudioDisplayScript -Path (Join-Path $brackets "Quitter.ps1")
    $started.Add($process)
    Assert-That "a script runs from a folder with square brackets" ($process.WaitForExit(20000) -and $process.ExitCode -eq 7) "code=$($process.ExitCode)"

    $mutexName = "StudioDisplayLifecycleTest$PID"
    $pidFile = Join-Path $folder "Sleeper.pid"
    $sleeping = Start-StudioDisplayScript -Path $sleeper -Arguments "-Mutex", $mutexName
    $started.Add($sleeping)
    Assert-That "a pid file names its running process" ((Wait-PidFileProcess -Path $pidFile).Id -eq $sleeping.Id)
    (Get-Item -LiteralPath $pidFile).LastWriteTimeUtc = $sleeping.StartTime.ToUniversalTime().AddMinutes(-1)
    Assert-That "a process that started after the pid file was written is another one" ($null -eq (Get-StudioDisplayPidFileProcess -Path $pidFile))
    $other = Start-Process -FilePath (Join-Path $env:SystemRoot "System32\ping.exe") -ArgumentList "-n", "60", "127.0.0.1" -WindowStyle Hidden -PassThru
    $started.Add($other)
    Set-Content -LiteralPath $pidFile -Value $other.Id
    Assert-That "another program is not a worker" ($null -eq (Get-StudioDisplayPidFileProcess -Path $pidFile))
    Set-Content -LiteralPath $pidFile -Value "none"
    Assert-That "a damaged pid file names nothing" ($null -eq (Get-StudioDisplayPidFileProcess -Path $pidFile))

    $mention = Start-Process -FilePath (Resolve-StudioDisplayPowerShellExe) -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile", "-Command", "Start-Sleep 60 # $sleeper"
    $started.Add($mention)
    Start-Sleep -Milliseconds 500
    $running = @(Get-StudioDisplayScriptProcess -Path $sleeper)
    Assert-That "only the process that runs a script is found" ($running.Count -eq 1 -and $running[0].Id -eq $sleeping.Id) "found=$($running.Id -join ',')"

    Assert-That "a mutex held by another process counts as held" (Test-StudioDisplayMutexHeld -Name $mutexName)
    Assert-That "stopping reports that the process is gone" ((Stop-StudioDisplayProcess -Process $sleeping) -and $null -eq (Get-Process -Id $sleeping.Id -ErrorAction SilentlyContinue))
    Assert-That "the mutex of an ended process is free" (-not (Test-StudioDisplayMutexHeld -Name $mutexName))

    # --- Workers ----------------------------------------------------------------------------------------------
    $worker = Join-Path $folder "TestWorker.ps1"
    [IO.File]::WriteAllText($worker, 'param([string]$Mutex, [switch]$Quit) if ($Quit) { exit 3 }; $held = New-Object System.Threading.Mutex($true, $Mutex); Set-Content -LiteralPath (Join-Path $PSScriptRoot "TestWorker.pid") -Value $PID; Start-Sleep -Seconds 60')
    $StudioDisplayWorkers["TestWorker"] = @{ Mutex = "$mutexName-worker"; Sta = $true; Arguments = @("-Mutex", "$mutexName-worker") }
    Assert-That "a worker that was never started does not run" (-not (Test-StudioDisplayWorker -Name TestWorker))
    Assert-That "starting waits until the worker runs" (Start-StudioDisplayWorker -Name TestWorker -Root $folder)
    $first = Wait-PidFileProcess -Path (Join-Path $folder "TestWorker.pid")
    $started.Add($first)
    $again = Start-StudioDisplayWorker -Name TestWorker -Root $folder
    Assert-That "a running worker is not started twice" ($again -and @(Get-StudioDisplayScriptProcess -Path $worker).Count -eq 1)
    Set-Content -LiteralPath (Join-Path $folder "TestWorker.pid") -Value 0
    Assert-That "a worker is stopped even when its pid file is wrong" ((Stop-StudioDisplayWorker -Name TestWorker -Root $folder) -and $first.WaitForExit(2000))
    Assert-That "stopping removes the pid file" (-not (Test-Path -LiteralPath (Join-Path $folder "TestWorker.pid")))
    $StudioDisplayWorkers["TestWorker"].Arguments = @("-Quit")
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    Assert-That "a worker that ends at once counts as not running" (-not (Start-StudioDisplayWorker -Name TestWorker -Root $folder) -and $watch.Elapsed.TotalSeconds -lt 8)
    $StudioDisplayWorkers.Remove("TestWorker")

    # --- Tools of the integrated repair -----------------------------------------------------------------------
    $powershellExe = Resolve-StudioDisplayPowerShellExe
    $repairLog = New-Object System.Collections.Generic.List[string]
    function Write-RepairLog { param([string]$Message) $repairLog.Add($Message) }

    function Add-RepairStageTiming { $script:capturePath = (Get-Variable -Name capturePath -Scope 1).Value }
    foreach ($name in "ConvertTo-ToolArgument", "Invoke-Tool") { . ([scriptblock]::Create((Get-ScriptFunction "Repair-StudioDisplayIntegrated.ps1" $name))) }

    $tool = Join-Path $folder "Tool.ps1"
    [IO.File]::WriteAllText($tool, 'param([string]$Text, [string]$Folder) "text=[$Text]"; "folder=[$Folder]"; exit 5')
    $result = Invoke-Tool -Label "echo" -Script $tool -Arguments "-Text", 'a "quoted" word', "-Folder", "C:\Some Folder\"
    Assert-That "a repair tool receives its arguments unchanged" (($result.Output -join "|") -eq 'text=[a "quoted" word]|folder=[C:\Some Folder\]') ($result.Output -join "|")
    Assert-That "a repair tool's exit code arrives" ($result.ExitCode -eq 5) "code=$($result.ExitCode)"

    $slow = Join-Path $folder "Slow.ps1"
    [IO.File]::WriteAllText($slow, 'Start-Process ping.exe -ArgumentList "-n", "60", "127.0.0.1" -NoNewWindow -PassThru | ForEach-Object { Set-Content -LiteralPath (Join-Path $PSScriptRoot "Slow.txt") -Value $_.Id }; Start-Sleep -Seconds 60')
    $result = Invoke-Tool -Label "slow" -Script $slow -TimeoutSeconds 4
    $grandchild = [int](Get-Content -LiteralPath (Join-Path $folder "Slow.txt") -ErrorAction SilentlyContinue)
    $survived = $grandchild -and (Get-Process -Id $grandchild -ErrorAction SilentlyContinue)
    if ($survived) { Stop-Process -Id $grandchild -Force }
    Assert-That "the output files of a tool are removed, also after a timeout" (-not (Test-Path -Path "$capturePath.*")) $capturePath
    Assert-That "a timeout ends the tool and everything it started" ($result.ExitCode -eq 124 -and $grandchild -and -not $survived -and $repairLog[$repairLog.Count - 1] -eq "slow exit code: 124 (timed out)") "$($result.ExitCode) $($repairLog[$repairLog.Count - 1])"

    # The real start script, with the priorities that Windows gives a scheduled task, starts a made-up tray that
    # writes its own priorities down.
    $priorityApi = 'Add-Type -Namespace Test -Name Priority -MemberDefinition ''[DllImport("ntdll.dll")] public static extern int NtSetInformationProcess(IntPtr process, int kind, ref int value, int size); ' +
        '[DllImport("ntdll.dll")] public static extern int NtQueryInformationProcess(IntPtr process, int kind, ref int value, int size, IntPtr needed);''; $self = [Diagnostics.Process]::GetCurrentProcess(); '
    $trayRoot = Join-Path $folder "StudioDisplayTools\StudioDisplayManager"
    New-Item -ItemType Directory -Force -Path $trayRoot | Out-Null
    [IO.File]::WriteAllText((Join-Path $trayRoot "StudioDisplayManager.ps1"), $priorityApi + '$disk = $memory = 0; ' +
        '[void][Test.Priority]::NtQueryInformationProcess($self.Handle, 33, [ref]$disk, 4, [IntPtr]::Zero); [void][Test.Priority]::NtQueryInformationProcess($self.Handle, 39, [ref]$memory, 4, [IntPtr]::Zero); ' +
        'Set-Content -LiteralPath (Join-Path $PSScriptRoot "tray.txt") -Value $PID, "$($self.PriorityClass) $disk $memory"; ' + "`$held = New-Object System.Threading.Mutex(`$true, '$mutexName-Tray'); Start-Sleep -Seconds 60")
    Copy-Item -LiteralPath (Join-Path $SourceRoot "StudioDisplayProcess.ps1") -Destination $folder
    $starter = [IO.File]::ReadAllText((Join-Path $SourceRoot "Start-StudioDisplayManager.ps1"))
    [IO.File]::WriteAllText((Join-Path $folder "Start-StudioDisplayManager.ps1"), $starter.Replace('"StudioDisplayManager"', "`"$mutexName-Tray`""))
    $taskLike = Join-Path $folder "TaskLike.ps1"
    [IO.File]::WriteAllText($taskLike, $priorityApi + '$env:LOCALAPPDATA = $PSScriptRoot; $self.PriorityClass = "BelowNormal"; ' +
        'foreach ($setting in @(33, 1), @(39, 2)) { $value = $setting[1]; [void][Test.Priority]::NtSetInformationProcess($self.Handle, $setting[0], [ref]$value, 4) }; & (Join-Path $PSScriptRoot "Start-StudioDisplayManager.ps1")')
    $process = Start-StudioDisplayScript -Path $taskLike
    $started.Add($process)
    $ended = $process.WaitForExit(60000)
    $note = @(Get-Content -LiteralPath (Join-Path $trayRoot "tray.txt") -ErrorAction SilentlyContinue)
    if ($note) { Get-Process -Id $note[0] -ErrorAction SilentlyContinue | ForEach-Object { $started.Add($_) } }
    Assert-That "a tray that a scheduled task starts has ordinary processor, disk and memory priority" ($ended -and $note[1] -eq "Normal 2 5") "ended=$ended priorities=$($note[1])"

    # --- Scheduled task and autostart -------------------------------------------------------------------------
    $target = "C:\Users\John Smith\Invoke-StudioDisplayAutoRepair.ps1"
    function New-FakeTask {
        param([string]$State = "Ready", [string]$RunLevel = "Highest", [string]$Script = $target, [string]$Limit = "PT15M", [int]$Priority = 4)
        [pscustomobject]@{
            State = $State; Principal = [pscustomobject]@{ RunLevel = $RunLevel }; Settings = [pscustomobject]@{ ExecutionTimeLimit = $Limit; Priority = $Priority }
            Actions = @([pscustomobject]@{ Arguments = "-NoProfile -File `"$Script`"" })
        }
    }
    Assert-That "a complete repair task is accepted" ((Test-StudioDisplayRepairTask -Task (New-FakeTask) -ScriptPath $target) -and (Test-StudioDisplayRepairTask -Task (New-FakeTask -Limit "") -ScriptPath $target))
    $accepted = @(
        $null, (New-FakeTask -State Disabled), (New-FakeTask -RunLevel Limited), (New-FakeTask -Script "C:\Other.ps1"), (New-FakeTask -Limit "PT5M"), (New-FakeTask -Priority 7) |
            Where-Object { Test-StudioDisplayRepairTask -Task $_ -ScriptPath $target }
    )
    Assert-That "a missing, disabled, limited, foreign, short or slow task is registered again" ($accepted.Count -eq 0)
    # What the registrar would register, made by Windows' own functions. Nothing is registered.
    $InstallRoot = "C:\Users\John Smith"
    $autoRepairPath = $target
    $registrar = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "Register-StudioDisplayAutoRepairTask.ps1"), [ref]$null, [ref]$null)
    $parts = @($registrar.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -in '$action', '$principal', '$settings' })
    . ([scriptblock]::Create($parts.Extent.Text -join "`n"))
    $own = [pscustomobject]@{ State = "Ready"; Principal = $principal; Settings = $settings; Actions = @($action) }
    Assert-That "the registered task passes the same check and has ordinary priority" ($parts.Count -eq 3 -and $settings.Priority -eq 4 -and (Test-StudioDisplayRepairTask -Task $own -ScriptPath $target)) "$($parts.Count) $($settings.Priority) $($settings.ExecutionTimeLimit)"

    . ([scriptblock]::Create((Get-ScriptFunction "Install-StudioDisplayManager.ps1" "Register-AutoStart")))
    $appName = "Studio Display XDR Win Controller"
    $starterPath = "C:\Users\John Smith\Start-StudioDisplayManager.ps1"
    New-Item -Path $registryKey | Out-Null
    foreach ($value in "Cloud", "Chat", "Studio Display Manager") { New-ItemProperty -LiteralPath $registryKey -Name $value -Value "x" | Out-Null }
    Register-AutoStart -RunKeyPath $registryKey
    $entries = @((Get-Item -LiteralPath $registryKey).GetValueNames() | Sort-Object)
    Assert-That "installing keeps the autostart entries of other programs" (($entries -join ",") -eq "Chat,Cloud,$appName") ($entries -join ",")
    Remove-Item -LiteralPath $registryKey
    Register-AutoStart -RunKeyPath $registryKey
    Assert-That "a missing Run key is created" ((Get-ItemProperty -LiteralPath $registryKey).$appName -like "*-File `"$starterPath`"")

    # --- Installer, with stand-ins for everything that it starts, stops or asks --------------------------------
    $source = Join-Path $folder "source"
    $profileRoot = Join-Path $folder "profile"
    $target = Join-Path $profileRoot "StudioDisplayTools\StudioDisplayManager"
    New-Item -ItemType Directory -Force -Path $source, $target | Out-Null
    foreach ($file in @($installed) + "Install-StudioDisplayManager.ps1") {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent (Join-Path $source $file)))
        Copy-Item -LiteralPath (Join-Path $SourceRoot $file) -Destination (Join-Path $source $file)
    }
    # The entries in the Start menu and in the menu of the desktop are the user's own.
    [IO.File]::AppendAllText((Join-Path $source "StudioDisplayShell.ps1"), "`r`nfunction Set-StudioDisplayStartMenuShortcut { param(`$Root) Add-Sign `"menu`" }`r`nfunction Set-StudioDisplayDesktopEntry { param(`$Root) Add-Sign `"desktop`" }`r`n")
    # The stand-ins write down what was asked of them. The files Tray and Repair say whether these two run.
    [IO.File]::AppendAllText((Join-Path $source "StudioDisplayProcess.ps1"), @'

$signs = $env:LOCALAPPDATA
function Add-Sign { param($Text) Add-Content -LiteralPath (Join-Path $signs "events.txt") -Value $Text }
function Test-StudioDisplayMutexHeld { param($Name) Test-Path -LiteralPath (Join-Path $signs $(if ($Name -eq "StudioDisplayManager") { "Tray" } else { "Repair" })) }
function Test-IsAdministrator { $true }
function Start-StudioDisplayScript {
    param($Path, $Arguments, [switch]$Elevated)
    Add-Sign "register"
    if ($env:FAKE_REFUSAL -eq "registration") { throw "The operation was canceled by the user." }
    [pscustomobject]@{ ExitCode = 0 } | Add-Member ScriptMethod WaitForExit { } -PassThru
}
'@)
    [IO.File]::WriteAllText((Join-Path $source "Stop-StudioDisplayManager.ps1"), @'
Add-Sign "stop"
if ($env:FAKE_REFUSAL -eq "stop") { exit 1 }
Remove-Item -LiteralPath (Join-Path $signs "Tray") -ErrorAction SilentlyContinue
if ($env:FAKE_REFUSAL -eq "stop of the workers" -or ($env:FAKE_REFUSAL -eq "second stop" -and -not $env:FAKE_REPAIR)) { exit 1 }
if ($env:FAKE_REPAIR) { $env:FAKE_REPAIR = ""; New-Item -Path (Join-Path $signs "Repair") -ItemType File | Out-Null }
exit 0
'@)
    $runner = Join-Path $folder "Run-Installer.ps1"
    [IO.File]::WriteAllText($runner, @'
param([string]$Source, [string]$ProfileRoot)
$env:LOCALAPPDATA = $ProfileRoot
$env:APPDATA = $ProfileRoot
function Get-ScheduledTask { param($TaskPath, $TaskName) if ($env:FAKE_TASK -and $TaskName -like "* Auto Repair") { [pscustomobject]@{ State = $env:FAKE_TASK } } }
if ($env:FAKE_LOCK) { $lock = [IO.File]::Create((Join-Path $ProfileRoot "StudioDisplayTools\StudioDisplayManager\SystemBrightnessMirror.ps1")) }
$waits = 0
function Start-Sleep {
    param([int]$Seconds, [int]$Milliseconds)
    Add-Sign "wait"
    Remove-Item -LiteralPath (Join-Path $signs "Repair") -ErrorAction SilentlyContinue
    if (++$script:waits -eq $env:FAKE_LOCK) { $lock.Dispose() }
}
& (Join-Path $Source "Install-StudioDisplayManager.ps1") -SkipAutoStart -SkipStartNow
'@)

    function Invoke-FakeInstall {
        # Refusal: what the user refuses. Lock: how many waits long a file stays in use.
        param([string]$Refusal, [string]$Task, [int]$Lock, [switch]$RepairRuns, [switch]$RepairBegins)

        $env:FAKE_REFUSAL = $Refusal
        $env:FAKE_TASK = $Task
        $env:FAKE_LOCK = if ($Lock) { $Lock }
        $env:FAKE_REPAIR = if ($RepairBegins) { 1 }
        Remove-Item -Path (Join-Path $target "*"), (Join-Path $profileRoot "events.txt"), (Join-Path $profileRoot "Repair") -Recurse -Force -ErrorAction SilentlyContinue
        Set-Content -LiteralPath (Join-Path $target "Repair-StudioDisplayHdrIdentityRollback.ps1") -Value "old"
        Set-Content -LiteralPath (Join-Path $target "Start-StudioDisplayManager.ps1") -Value 'Add-Sign "start"'
        foreach ($sign in "Tray", $(if ($RepairRuns) { "Repair" })) { if ($sign) { Set-Content -LiteralPath (Join-Path $profileRoot $sign) -Value 1 } }

        $ErrorActionPreference = "Continue"
        & (Resolve-StudioDisplayPowerShellExe) -NoProfile -ExecutionPolicy Bypass -File $runner -Source $source -ProfileRoot $profileRoot *> (Join-Path $folder "install.txt")
        $ErrorActionPreference = "Stop"
        $events = @(Get-Content -LiteralPath (Join-Path $profileRoot "events.txt") -ErrorAction SilentlyContinue) -join ","
        $new = @($installed | Where-Object { (Test-Path -LiteralPath (Join-Path $target $_)) -and (Get-FileHash -LiteralPath (Join-Path $target $_)).Hash -eq (Get-FileHash -LiteralPath (Join-Path $source $_) -ErrorAction SilentlyContinue).Hash }).Count
        $others = @(Get-ChildItem -LiteralPath $target -Recurse -File | Where-Object { $_.FullName.Substring($target.Length + 1) -notin $installed }).Count
        $output = ((Get-Content -LiteralPath (Join-Path $folder "install.txt") -ErrorAction SilentlyContinue) -join " ") -replace '\s+', ' '
        @{ Events = $events; New = $new; Complete = $new -eq $installed.Count -and $others -eq 0; Output = "$events | $new new, $others others | $output" }
    }

    $result = Invoke-FakeInstall
    Assert-That "a complete source installs exactly the listed files" ($result.Complete -and $result.Events -eq "stop,register,menu,desktop") $result.Output
    . ([scriptblock]::Create((Get-ScriptFunction "Test-StudioDisplayHotplugAutomation.ps1" "Get-OutdatedScript")))
    Set-Content -LiteralPath (Join-Path $target "Launch-MyGame.ps1") -Value "own"
    foreach ($end in "`n", "`r`n") { # One of the two is not the file's own.
        $file = Join-Path $target $(if ($end -eq "`n") { "SystemBrightnessMirror.ps1" } else { "StudioDisplayState.ps1" })
        [IO.File]::WriteAllText($file, ([IO.File]::ReadAllText($file) -replace "\r?\n", $end))
    }
    $outdated = @(Get-OutdatedScript -SourceRoot $source -InstallRoot $target)
    Remove-Item -LiteralPath (Join-Path $target "BrightnessKeyBridge.ps1")
    Add-Content -LiteralPath (Join-Path $target "HdrScreenshotGuard.ps1") -Value "# changed"
    $changed = @(Get-OutdatedScript -SourceRoot $source -InstallRoot $target) -join ","
    Assert-That "the check finds missing and changed scripts, but minds neither line ends nor the user's own" ($outdated.Count -eq 0 -and $changed -eq "BrightnessKeyBridge.ps1,HdrScreenshotGuard.ps1") "$outdated | $changed"
    $result = Invoke-FakeInstall -Refusal "stop"
    Assert-That "nothing is replaced while the old version still runs" ($result.Events -eq "stop" -and $result.New -eq 0) $result.Output
    $result = Invoke-FakeInstall -Refusal "stop of the workers"
    Assert-That "a refused approval does not leave the PC without a tray" ($result.Events -eq "stop,start" -and $result.New -eq 0) $result.Output
    $result = Invoke-FakeInstall -RepairRuns
    Assert-That "a running repair is left alone" ($result.Events -eq "" -and $result.New -eq 0) $result.Output
    $result = Invoke-FakeInstall -RepairBegins
    Assert-That "a repair that begins while Windows asks can finish first" ($result.Complete -and $result.Events -eq "stop,wait,stop,register,menu,desktop") $result.Output
    $result = Invoke-FakeInstall -RepairBegins -Refusal "second stop"
    Assert-That "nor does a refusal after such a repair leave the PC without a tray" ($result.Events -eq "stop,wait,stop,start" -and $result.New -eq 0) $result.Output
    $result = Invoke-FakeInstall -Lock 2
    Assert-That "a file that is in use for a moment is still replaced" ($result.Complete -and $result.Events -eq "stop,wait,wait,register,menu,desktop") $result.Output
    $result = Invoke-FakeInstall -Lock 99
    Assert-That "a file that stays in use is named" ($result.Events -notlike "*register*" -and $result.Output -like "*SystemBrightnessMirror.ps1 could not be replaced: *only partly updated*") $result.Output
    $result = Invoke-FakeInstall -Task Disabled
    Assert-That "a repair task that the user disabled stays disabled" ($result.Complete -and $result.Events -eq "stop,menu,desktop") $result.Output
    $result = Invoke-FakeInstall -Task Ready -Refusal "registration"
    Assert-That "refusing the question about a present task does not call it missing" ($result.Complete -and $result.Output -like "*was not brought up to date*" -and $result.Output -notlike "*could not be registered*") $result.Output
    $result = Invoke-FakeInstall -Refusal "registration"
    Assert-That "refusing the question about a missing task says what does not work" ($result.Complete -and $result.Output -like "*could not be registered*automatic USB4/HDR repair needs this task*") $result.Output
    [IO.File]::WriteAllText((Join-Path $source "SystemBrightnessMirror.ps1"), "if (")
    $result = Invoke-FakeInstall
    Assert-That "a damaged file stops the installer before anything changes" ($result.Events -eq "" -and $result.New -eq 0) $result.Output
    Remove-Item -LiteralPath (Join-Path $source "SystemBrightnessMirror.ps1")
    $result = Invoke-FakeInstall
    Assert-That "a missing file stops the installer before anything changes" ($result.Events -eq "" -and $result.New -eq 0) $result.Output

    # --- Batch files -----------------------------------------------------------------------------------------
    $batchFolder = Join-Path $folder "batch"
    New-Item -ItemType Directory -Force -Path $batchFolder | Out-Null
    $closed = foreach ($name in "Start", "Stop") {
        $batch = Join-Path $batchFolder "$name-StudioDisplayManager.bat"
        [IO.File]::WriteAllText($batch, [IO.File]::ReadAllText((Join-Path $SourceRoot "$name-StudioDisplayManager.bat")).Replace("pause", "echo STAYS OPEN"))
        foreach ($script in "", "exit 1", "exit 0") {
            if ($script) { [IO.File]::WriteAllText((Join-Path $batchFolder "$name-StudioDisplayManager.ps1"), $script) }
            $ErrorActionPreference = "Continue"
            $shown = @(& $env:ComSpec /d /c "`"$batch`"" 2>$null)
            $ErrorActionPreference = "Stop"
            if ($shown -notcontains "STAYS OPEN") { "$name $script" }
        }
    }
    Assert-That "a double click shows why starting or stopping failed, also when the script is missing" (($closed -join ",") -eq "Start exit 0,Stop exit 0") "closed: $($closed -join ',')"

    # --- Options of the outer installer -----------------------------------------------------------------------
    $outer = Join-Path $folder "outer"
    New-Item -ItemType Directory -Force -Path $outer | Out-Null
    Copy-Item -LiteralPath (Join-Path $SourceRoot "Install-StudioDisplayTools.ps1") -Destination $outer
    [IO.File]::WriteAllText((Join-Path $outer "Install-StudioDisplayManager.ps1"), 'param([switch]$SkipAutoStart, [switch]$SkipStartNow) "$SkipAutoStart $SkipStartNow"')
    $passedOn = @(
        & (Join-Path $outer "Install-StudioDisplayTools.ps1") 6>$null
        & (Join-Path $outer "Install-StudioDisplayTools.ps1") -SkipAutoStart 6>$null
        & (Join-Path $outer "Install-StudioDisplayTools.ps1") -SkipStartNow 6>$null
    ) -join ", "
    Assert-That "the outer installer passes its options on" ($passedOn -eq "False False, True False, False True") $passedOn

    # --- Stop script, with fake processes ---------------------------------------------------------------------
    $stopFolder = Join-Path $folder "stop"
    New-Item -ItemType Directory -Force -Path $stopFolder | Out-Null
    Copy-Item -LiteralPath (Join-Path $SourceRoot "Stop-StudioDisplayManager.ps1") -Destination $stopFolder
    [IO.File]::WriteAllText((Join-Path $stopFolder "StudioDisplayProcess.ps1"), @'
$log = Join-Path $env:LOCALAPPDATA "stop-calls.txt"
$alive = $env:FAKE_ALIVE # nobody, normal or elevated
$StudioDisplayWorkers = @{ FakeWorker = @{ Mutex = "FakeWorker" } }
function Test-StudioDisplayMutexHeld { param($Name) $script:alive -ne "nobody" }
function Test-IsAdministrator { $false }
function Get-StudioDisplayPidFileProcess { param($Path) if ($script:alive -ne "nobody" -and $Path -like "*\StudioDisplayManager\StudioDisplayManager.pid") { [pscustomobject]@{ Id = 1 } } }
function Get-StudioDisplayScriptProcess { param($Path) }
function Stop-StudioDisplayProcess { param($Process) Add-Content -LiteralPath $log -Value "stop"; if ($script:alive -eq "normal") { $script:alive = "nobody"; return $true }; $false }
function Start-StudioDisplayScript { param($Path, [switch]$Elevated) Add-Content -LiteralPath $log -Value "approval"; $fake = [pscustomobject]@{}; $fake | Add-Member ScriptMethod WaitForExit { } -PassThru }
'@)
    $stopRunner = Join-Path $folder "Run-Stop.ps1"
    [IO.File]::WriteAllText($stopRunner, 'param([string]$ProfileRoot, [string]$Alive) $env:LOCALAPPDATA = $ProfileRoot; $env:FAKE_ALIVE = $Alive; & (Join-Path $PSScriptRoot "stop\Stop-StudioDisplayManager.ps1"); exit $LASTEXITCODE')
    function Invoke-FakeStop {
        param([string]$Alive)
        $calls = Join-Path $profileRoot "stop-calls.txt"
        Remove-Item -LiteralPath $calls -Force -ErrorAction SilentlyContinue
        $output = & (Resolve-StudioDisplayPowerShellExe) -NoProfile -ExecutionPolicy Bypass -File $stopRunner -ProfileRoot $profileRoot -Alive $Alive
        "$LASTEXITCODE; $((Get-Content -LiteralPath $calls -ErrorAction SilentlyContinue) -join ','); $($output | Select-Object -Last 1)"
    }
    $seen = Invoke-FakeStop "nobody"
    Assert-That "stopping says when nothing is running" ($seen -like "0; ; *is not running.") $seen
    $seen = Invoke-FakeStop "normal"
    Assert-That "stopping ends a normal tray without asking for rights" ($seen -like "0; stop; *stopped.") $seen
    $seen = Invoke-FakeStop "elevated"
    Assert-That "stopping asks once and admits when the tray survives" ($seen -like "1; stop,approval; *still running*") $seen
}
finally {
    foreach ($process in $started) { if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } }
    if (Test-Path -LiteralPath $registryKey) { Remove-Item -LiteralPath $registryKey -Force }
    Start-Sleep -Milliseconds 200
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "$script:passed passed, $script:failed failed."
exit $(if ($script:failed) { 1 } else { 0 })
