# Process helpers shared by the tray, its start and stop scripts, the installer and the repair.

function Resolve-StudioDisplayPowerShellExe {
    $candidates = @(
        (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"),
        (Join-Path $PSHOME "powershell.exe")
    )

    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }

    $command = Get-Command powershell.exe -ErrorAction SilentlyContinue
    if ($command -and (Test-Path -LiteralPath $command.Source)) {
        return $command.Source
    }

    return "powershell.exe"
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Windows runs most scheduled tasks with a low processor, disk and memory priority, and everything that they start
# inherits it. On a busy PC a brightness key then waits for half a minute. This gives the caller, and what it starts
# from now on, ordinary priorities.
function Restore-StudioDisplayPriority {
    $self = [System.Diagnostics.Process]::GetCurrentProcess()
    if ($self.PriorityClass -notin "Idle", "BelowNormal") { return }

    $self.PriorityClass = "Normal"
    Add-Type -Namespace StudioDisplay -Name ProcessPriority -MemberDefinition @"
[DllImport("ntdll.dll")]
public static extern int NtSetInformationProcess(IntPtr process, int kind, ref int value, int size);
"@
    foreach ($setting in @(33, 2), @(39, 5)) { # ProcessIoPriority and ProcessPagePriority with their normal values
        $value = $setting[1]
        [void][StudioDisplay.ProcessPriority]::NtSetInformationProcess($self.Handle, $setting[0], [ref]$value, 4)
    }
}

# Starts one of the tool's scripts without a window and returns its process. Start-Process joins its arguments
# without quoting them, so a path must bring its own quotes or a space in the user name breaks it. It also takes
# square brackets in the working directory and in the path of a file for a pattern. -ErrorPath names a file, which must
# be there already, for what the script writes to its error output.
function Start-StudioDisplayScript {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [string[]]$Arguments = @(),
        [switch]$Sta,
        [switch]$Elevated,
        [string]$ErrorPath
    )

    $options = @{
        FilePath = Resolve-StudioDisplayPowerShellExe
        WorkingDirectory = [WildcardPattern]::Escape((Split-Path -Parent $Path))
        WindowStyle = "Hidden"
        PassThru = $true
        ArgumentList = @(
            if ($Sta) { "-Sta" }
            "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", "`"$Path`""
            $Arguments
        )
    }
    if ($Elevated) { $options.Verb = "RunAs" }
    if ($ErrorPath) { $options.RedirectStandardError = [WildcardPattern]::Escape($ErrorPath) }
    Start-Process @options
}

# Starts one of the tool's scripts with administrator rights. Windows asks the user first, and that can take minutes, so
# the tray calls this in a lane. Returns the Process, or the Error that Windows gives. Refused is true if the user did not
# allow it, which is no fault that anybody has to look for.
function Start-StudioDisplayElevatedProcess {
    param([Parameter(Mandatory = $true)][string]$Path, [string[]]$Arguments = @(), [switch]$Sta)

    $start = New-Object System.Diagnostics.ProcessStartInfo (Resolve-StudioDisplayPowerShellExe)
    $start.Arguments = @(
        if ($Sta) { "-Sta" }
        "-NoProfile", "-WindowStyle", "Hidden", "-ExecutionPolicy", "Bypass", "-File", "`"$Path`""
        $Arguments
    ) -join " "
    $start.WorkingDirectory = [IO.Path]::GetDirectoryName($Path)
    $start.WindowStyle = "Hidden"
    $start.UseShellExecute = $true
    if (-not (Test-IsAdministrator)) { $start.Verb = "runas" }

    $result = @{ Process = $null; Error = ""; Refused = $false }
    try { $result.Process = [System.Diagnostics.Process]::Start($start) }
    catch {
        $problem = $_.Exception
        while ($problem.InnerException) { $problem = $problem.InnerException } # PowerShell wraps the error of a method.
        $result.Error = $problem.Message
        $result.Refused = $problem -is [System.ComponentModel.Win32Exception] -and $problem.NativeErrorCode -eq 1223
    }
    $result
}

# Returns the live process that a pid file names. Pid files outlive sign-out and Windows reuses process ids, so
# the process counts only if it is a PowerShell that was already running when the file was written.
function Get-StudioDisplayPidFileProcess {
    param([Parameter(Mandatory = $true)][string]$Path)

    $file = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $file) { return }
    $id = [string](Get-Content -LiteralPath $Path -TotalCount 1 -ErrorAction SilentlyContinue)
    if ($id -notmatch '^\d{1,9}$') { return }

    $process = Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue
    if (-not $process -or $process.ProcessName -notin "powershell", "pwsh") { return }
    if ($process.StartTime -and $process.StartTime.ToUniversalTime() -gt $file.LastWriteTimeUtc.AddSeconds(5)) { return }
    $process
}

# Returns the PowerShell processes that run one of these scripts. This takes about 0.3 s, and Windows hides the
# command line of a process with higher rights.
function Get-StudioDisplayScriptProcess {
    param([Parameter(Mandatory = $true)][string[]]$Path)

    $names = ($Path | ForEach-Object { [regex]::Escape($_) }) -join "|"
    $pattern = "\s-File\s+(?:`"(?:$names)`"|(?:$names))(?:\s|$)"
    $query = "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name = 'powershell.exe' OR Name = 'pwsh.exe'"
    Get-CimInstance -Query $query -ErrorAction Stop |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match $pattern } |
        ForEach-Object { Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue }
}

# Ends a process and returns whether it is gone. A normal process cannot end one with higher rights.
function Stop-StudioDisplayProcess {
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.Process]$Process,
        [int]$TimeoutMilliseconds = 4000
    )

    $refused = $false
    try { Stop-Process -Id $Process.Id -Force -ErrorAction Stop }
    catch { $refused = $true }

    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)
    while (Get-Process -Id $Process.Id -ErrorAction SilentlyContinue) {
        if ($refused -or [DateTime]::UtcNow -ge $deadline) { return $false }
        Start-Sleep -Milliseconds 50
    }
    return $true
}

# The tray, its workers and every repair each hold a named mutex for as long as they run.
function Test-StudioDisplayMutexHeld {
    param([Parameter(Mandatory = $true)][string]$Name)

    try { $mutex = [System.Threading.Mutex]::OpenExisting($Name) }
    catch [System.Threading.WaitHandleCannotBeOpenedException] { return $false }
    catch [System.UnauthorizedAccessException] { return $true } # Its owner has higher rights.

    $free = $false
    try {
        try { $free = $mutex.WaitOne(0) }
        catch [System.Threading.AbandonedMutexException] { $free = $true }
        return -not $free
    }
    finally {
        if ($free) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

# The repair needs an enabled task that runs this script with administrator rights, leaves it 15 minutes and does not
# give it a low priority. This takes a task of Get-ScheduledTask as well as one of the COM object Schedule.Service, which
# answers in a few milliseconds instead of a second. The latter keeps its parts in a Definition and has numbers for names.
function Test-StudioDisplayRepairTask {
    param(
        [object]$Task,
        [Parameter(Mandatory = $true)][string]$ScriptPath
    )

    if (-not $Task) { return $false }
    $parts = if ($Task.Definition) { $Task.Definition } else { $Task }
    if ("$($Task.State)" -in "Disabled", "1" -or "$($parts.Principal.RunLevel)" -notin "Highest", "1") { return $false }
    if ($parts.Settings.Priority -gt 6) { return $false }
    $path = [regex]::Escape($ScriptPath)
    if (-not ($parts.Actions | Where-Object { $_.Arguments -match "(?:^|\s)-File\s+(?:`"$path`"|$path)(?:\s|$)" })) { return $false }

    $limit = [string]$parts.Settings.ExecutionTimeLimit
    if (-not $limit) { return $true } # The default of Task Scheduler is three days.
    $minutes = [Xml.XmlConvert]::ToTimeSpan($limit).TotalMinutes
    return ($minutes -eq 0 -or $minutes -ge 15)
}

# Whether Windows trusts the certificate with which a repair on this PC has signed the monitor driver.
function Test-StudioDisplayDriverCertificate {
    @(Get-ChildItem -Path "Cert:\LocalMachine\Root", "Cert:\LocalMachine\TrustedPublisher" -ErrorAction SilentlyContinue |
        Where-Object { $_.Subject -eq "CN=StudioDIsplayWithWindows Local Driver Signing" }).Count -gt 0
}

# The tray's background workers. Each one holds its mutex for as long as it runs, so the mutex answers whether
# it is running. The pid file only helps to find the process again when it has to be stopped.
$StudioDisplayWorkers = @{
    SystemBrightnessMirror = @{ Mutex = "StudioDisplaySystemBrightnessMirror"; Sta = $false; Arguments = @("-EnableLogging") }
    BrightnessKeyBridge = @{ Mutex = "StudioDisplayBrightnessKeyBridge"; Sta = $true; Arguments = @("-EnableLogging") }
    HdrScreenshotGuard = @{ Mutex = "StudioDisplayHdrScreenshotGuard"; Sta = $true; Arguments = @() }
}

# Returns whether all of these workers run.
function Test-StudioDisplayWorker {
    param([Parameter(Mandatory = $true)][string[]]$Name)

    foreach ($worker in $Name) {
        if (-not (Test-StudioDisplayMutexHeld -Name $StudioDisplayWorkers[$worker].Mutex)) { return $false }
    }
    return $true
}

# The workers that this process has started, by name: Process, ErrorPath, Root, and the last Reason with its time.
$StudioDisplayWorkerStarts = @{}

# Starts one worker. Nobody sees its window, so its error output goes to a file next to its script. If Windows does not
# allow that, the worker starts without it.
function Start-StudioDisplayWorkerProcess {
    param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][string]$Root)

    $options = $StudioDisplayWorkers[$Name]
    $worker = @{ Path = Join-Path $Root "$Name.ps1"; Arguments = $options.Arguments; Sta = $options.Sta }
    $errorPath = Join-Path $Root "$Name.errors.tmp"
    $process = $null
    try {
        [IO.File]::WriteAllText($errorPath, "")
        $process = Start-StudioDisplayScript @worker -ErrorPath $errorPath
    }
    catch { $errorPath = "" }
    if (-not $process) { $process = Start-StudioDisplayScript @worker }
    $null = $process.Handle # Windows PowerShell reports an exit code only if the handle was opened in time.

    $start = $StudioDisplayWorkerStarts[$Name]
    if (-not $start) { $start = $StudioDisplayWorkerStarts[$Name] = @{ Reason = ""; ReasonAt = [DateTime]::MinValue } }
    $start.Process = $process
    $start.ErrorPath = $errorPath
    $start.Root = $Root
    $process
}

# Writes to the log why workers that this process has started are gone. It does not wait for one that runs, so the tray can
# call it all the time. One that was stopped has said nothing. The tray starts a missing worker again and again, so the same
# reason is written once an hour.
function Save-StudioDisplayWorkerError {
    foreach ($name in @($StudioDisplayWorkerStarts.Keys)) {
        $start = $StudioDisplayWorkerStarts[$name]
        if (-not $start.Process -or -not $start.Process.HasExited) { continue }
        [void]$start.Process.WaitForExit(1000) # It has its exit code some milliseconds before it lets go of its files.
        $code = $start.Process.ExitCode
        $start.Process.Dispose()
        $start.Process = $null
        $text = ""
        try {
            if ($start.ErrorPath) {
                $text = Read-StudioDisplayConsoleText -Path $start.ErrorPath
                [IO.File]::Delete($start.ErrorPath)
            }
        }
        catch { Write-Verbose "The error output of $name could not be read: $($_.Exception.Message)" }

        # 2 means that another one runs already, and -1 that somebody ended it.
        if (-not $text -and $code -in 0, 2, -1) { continue }
        $now = Get-Date
        if ($start.Reason -eq "$code $text" -and ($now - $start.ReasonAt).TotalMinutes -lt 60) { continue }
        $start.Reason = "$code $text"
        $start.ReasonAt = $now
        Write-StudioDisplayServiceLog -Root $start.Root -Message "$name has ended with exit code $code$(if ($text) { '. It said:' } else { ' and gave no reason.' })"
        foreach ($line in $text -split "\n" | Where-Object { $_ }) { Write-StudioDisplayServiceLog -Root $start.Root -Message "${name}: $line" }
    }
}

# Adds a line to the log that the tray opens for the user.
function Write-StudioDisplayServiceLog {
    param([Parameter(Mandatory = $true)][string]$Root, [Parameter(Mandatory = $true)][string]$Message)

    if (-not (Get-Command Add-StudioDisplayLogLine -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot "StudioDisplayState.ps1") }
    Add-StudioDisplayLogLine -Path (Join-Path $Root "SystemBrightnessMirror.log") -Line "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff') $Message"
}

# Returns the lines that a hidden console program has written to a file. It writes them in the code page of the console.
function Read-StudioDisplayConsoleText {
    param([Parameter(Mandatory = $true)][string]$Path)

    $stream = [IO.File]::Open($Path, "Open", "Read", "ReadWrite, Delete")
    try {
        $codePage = [int][Microsoft.Win32.Registry]::GetValue("HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Nls\CodePage", "OEMCP", 0)
        $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::GetEncoding($codePage))).ReadToEnd()
    }
    finally { $stream.Dispose() }
    @($text -split "\r?\n" | Where-Object { $_.Trim() } | Select-Object -First 20 | ForEach-Object { $_.TrimEnd() }) -join "`n"
}

# Starts the missing ones of these workers together and returns whether all of them run in the end. A timeout of
# 0 does not wait for them, which suits a caller that checks again later. Such a caller also calls
# Save-StudioDisplayWorkerError, because the reason for a failure is only known once the worker has ended.
function Start-StudioDisplayWorker {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Name,
        [Parameter(Mandatory = $true)]
        [string]$Root,
        [int]$TimeoutMilliseconds = 10000
    )

    Save-StudioDisplayWorkerError
    $starting = @(foreach ($worker in $Name) {
        if (-not (Test-StudioDisplayWorker -Name $worker)) { Start-StudioDisplayWorkerProcess -Name $worker -Root $Root }
    })

    $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMilliseconds)
    while ([DateTime]::UtcNow -lt $deadline -and -not (Test-StudioDisplayWorker -Name $Name) -and
        -not ($starting | Where-Object { $_.HasExited })) {
        Start-Sleep -Milliseconds 50
    }
    $running = Test-StudioDisplayWorker -Name $Name
    Save-StudioDisplayWorkerError
    return $running
}

# Stops these workers and returns whether all of them are gone.
function Stop-StudioDisplayWorker {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Name,
        [Parameter(Mandatory = $true)]
        [string]$Root
    )

    foreach ($worker in $Name) {
        $process = Get-StudioDisplayPidFileProcess -Path (Join-Path $Root "$worker.pid")
        if ($process) { Stop-StudioDisplayProcess -Process $process | Out-Null }
    }

    $left = @($Name | Where-Object { Test-StudioDisplayWorker -Name $_ })
    if ($left) {
        Get-StudioDisplayScriptProcess -Path @($left | ForEach-Object { Join-Path $Root "$_.ps1" }) |
            ForEach-Object { Stop-StudioDisplayProcess -Process $_ | Out-Null }
    }

    $gone = @($Name | Where-Object { -not (Test-StudioDisplayWorker -Name $_) })
    foreach ($worker in $gone) {
        Remove-Item -LiteralPath (Join-Path $Root "$worker.pid"), (Join-Path $Root "$worker.errors.tmp") -Force -ErrorAction SilentlyContinue
    }
    return ($gone.Count -eq $Name.Count)
}

# The next two end services for good, because the user has switched them off or leaves the tool. They return whether the
# services are gone. This can take half a minute, so the tray calls them in a lane, which has to load StudioDisplayHid.ps1
# and StudioDisplayState.ps1 as well.

# The mirror may have left the dark built-in panel a little off its own level, and nobody else would put it back. A mirror
# that still runs would take that change for a key press, so nothing is put back then.
function Stop-StudioDisplayBrightnessControl {
    param([Parameter(Mandatory = $true)][string]$Root)

    if (-not (Stop-StudioDisplayWorker -Name SystemBrightnessMirror, BrightnessKeyBridge -Root $Root)) {
        Write-StudioDisplayServiceLog -Root $Root -Message "A brightness service could not be stopped. It probably runs with higher rights than the tray."
        return $false
    }
    try { Restore-InternalPanelBrightness | Out-Null }
    catch { Write-StudioDisplayServiceLog -Root $Root -Message "Could not put the built-in panel back to its own brightness: $($_.Exception.Message)" }
    return $true
}

# During a capture, the guard has lowered SDR content and will put it back by itself. It gets this many seconds for that.
# If it is ended in between, the XDR gets its level back here.
function Stop-StudioDisplayScreenshotGuard {
    param([Parameter(Mandatory = $true)][string]$Root, [int]$WaitSeconds = 20)

    $deadline = [DateTime]::UtcNow.AddSeconds($WaitSeconds)
    while ([IO.File]::Exists((Get-StudioDisplayScreenshotHoldPath)) -and (Test-StudioDisplayWorker -Name HdrScreenshotGuard) -and [DateTime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 100
    }
    if (-not (Stop-StudioDisplayWorker -Name HdrScreenshotGuard -Root $Root)) {
        Write-StudioDisplayServiceLog -Root $Root -Message "The HDR screenshot guard could not be stopped. It probably runs with higher rights than the tray."
        return $false
    }
    try {
        $level = Restore-StudioDisplayScreenshotLevel
        if ($null -ne $level) { Write-StudioDisplayServiceLog -Root $Root -Message "The HDR screenshot guard was stopped during a capture. SDR content is back at $level%." }
    }
    catch { Write-StudioDisplayServiceLog -Root $Root -Message "Could not put SDR content back after a capture: $($_.Exception.Message)" }
    return $true
}

# Starts the tray again when it is gone without having left, because an error or somebody has ended it. Its pid file is still
# there then: the tray takes the file with it when it leaves, and so does everything that stops it. The services that go on
# without the tray call this every few seconds and keep the table Seen for it. If two of them start one, the second leaves.
# Returns whether the tray was started.
function Restore-StudioDisplayTray {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][hashtable]$Seen,
        [string]$MutexName = "StudioDisplayManager"
    )

    if (-not [IO.File]::Exists((Join-Path $Root "StudioDisplayManager.pid")) -or (Test-StudioDisplayMutexHeld -Name $MutexName)) {
        $Seen.Remove("GoneSince")
        return $false
    }
    # One that is just being stopped or started gets ten seconds, and one that is gone again ten minutes. The clock could be set
    # back, so the time is that of the processor, in seconds.
    $now = [Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency
    if (-not $Seen.GoneSince) { $Seen.GoneSince = $now }
    if ($now - $Seen.GoneSince -lt 10 -or ($Seen.StartedAt -and $now - $Seen.StartedAt -lt 600)) { return $false }
    $Seen.StartedAt = $now
    # It goes on where the last one was, unless the PC has slept in between: then it checks the display, as after every sleep.
    $arguments = @(if ($now - $Seen.GoneSince -lt 60) { "-After", "end", "-Times", "1" })
    $null = Start-StudioDisplayScript -Path (Join-Path $Root "StudioDisplayManager.ps1") -Arguments $arguments -Sta
    $true
}

# Ends a process together with everything it started and returns whether it is gone. Ending only the process
# itself would leave a tool it runs, such as pnputil, working on the display.
function Stop-StudioDisplayProcessTree {
    param([Parameter(Mandatory = $true)][System.Diagnostics.Process]$Process)

    $ErrorActionPreference = "Continue"
    & (Join-Path $env:SystemRoot "System32\taskkill.exe") /PID $Process.Id /T /F 2>$null | Out-Null
    return $Process.WaitForExit(5000)
}
