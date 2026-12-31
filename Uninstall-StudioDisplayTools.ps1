[CmdletBinding()]
param([switch]$RemoveDriver, [switch]$ElevatedPart, [string]$ReportPath)

# Removes the controller: it is stopped, and its files, settings, logs, tasks and entries in Windows are deleted. The monitor
# driver that a repair may have installed stays unless -RemoveDriver is given, because 5K60 can depend on it. Prints a line
# for every step; the window of StudioDisplaySetup.ps1 follows them. Exits with 1 when nothing was removed, and with 3 when
# something is left, which it then names.

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

$appName = "Studio Display XDR Win Controller"
$toolsRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools"
$installRoot = Join-Path $toolsRoot "StudioDisplayManager"
$runKeyPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$left = New-Object System.Collections.Generic.List[string]

# The files of a repair must not be deleted while it works. Its task runs for some seconds before the repair has its mutex.
function Test-RepairRunning {
    (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") -or @(Get-ToolTask | Where-Object { "$($_.State)" -eq "Running" }).Count -gt 0
}

function Stop-RunningVersion {
    & (Join-Path $PSScriptRoot "Stop-StudioDisplayManager.ps1")
    if ($LASTEXITCODE -eq 0) { return }
    Start-StoppedTray # After a refused approval only the parts with administrator rights still run.
    throw "The running version could not be stopped, so nothing was removed."
}

function Start-StoppedTray {
    $starterPath = Join-Path $installRoot "Start-StudioDisplayManager.ps1"
    if (-not $trayRan -or -not [IO.File]::Exists($starterPath) -or (Test-StudioDisplayMutexHeld -Name "StudioDisplayManager")) { return }
    try { & $starterPath }
    catch { Write-Warning $_.Exception.Message }
}

# --- what needs administrator rights: the tasks, the driver and its certificate

# The tasks of this tool and of earlier versions, and any other that starts a script of its folder.
function Get-ToolTask {
    $names = "$appName Auto Repair", "StudioDisplayHotPlugHdrRecovery"
    foreach ($task in Get-ScheduledTask -TaskPath '\' -ErrorAction SilentlyContinue) {
        if ($task.TaskName -in $names -or @($task.Actions | Where-Object { "$($_.Execute) $($_.Arguments)".IndexOf("$installRoot\", [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count) { $task }
    }
}

# The packages that Windows keeps of the driver, as oem12.inf. pnputil answers in the language of Windows, so only the names are
# looked at, not the words around them.
function Get-ToolDriver {
    $published = ""
    foreach ($line in & (Join-Path $env:SystemRoot "System32\pnputil.exe") /enum-drivers) {
        if ($line -match "(?i)\b(oem\d+\.inf)\b") { $published = $Matches[1] }
        elseif ($line -match "(?i)StudioDisplayXdrBootCampStyleMonitor\.inf" -and $published) { $published; $published = "" }
    }
}

function Remove-AdministratorParts {
    foreach ($task in Get-ToolTask) {
        try { $task | Unregister-ScheduledTask -Confirm:$false }
        catch { $left.Add("$($task.TaskName): $($_.Exception.Message)") }
    }
    # A certificate without its driver is of no use to anybody: Windows has refused the driver, or somebody has deleted it.
    if (-not $RemoveDriver -and @(Get-ToolDriver).Count) { return }
    foreach ($name in Get-ToolDriver) {
        & (Join-Path $env:SystemRoot "System32\pnputil.exe") /delete-driver $name /uninstall | Out-Null
        if ($LASTEXITCODE -notin 0, 3010) { $left.Add("$name ($LASTEXITCODE)") }
    }
    if (-not @(Get-ToolDriver).Count -and (Test-StudioDisplayDriverCertificate)) { & (Join-Path $PSScriptRoot "Remove-StudioDisplayLocalSigningCertificate.ps1") | Out-Null }
}

if ($ElevatedPart) {
    try { Remove-AdministratorParts }
    catch { $left.Add($_.Exception.Message) }
    if ($ReportPath) { [IO.File]::WriteAllLines($ReportPath, $left) }
    exit $(if ($left.Count) { 3 } else { 0 })
}

# --- the user's own parts

function Remove-UserEntries {
    . (Join-Path $PSScriptRoot "StudioDisplayState.ps1")
    . (Join-Path $PSScriptRoot "StudioDisplayShell.ps1")
    . (Join-Path $PSScriptRoot "StudioDisplayQuiet.ps1")
    foreach ($name in $appName, "Studio Display Manager", "Studio Display System Brightness Mirror") {
        Remove-ItemProperty -LiteralPath $runKeyPath -Name $name -ErrorAction SilentlyContinue
    }
    Remove-StudioDisplayStartMenuShortcut
    Remove-StudioDisplayDesktopEntry
    Remove-StudioDisplayUninstallEntry
    Restore-StudioDisplayMakerNotice
    # What Windows remembers of the notices of this program
    Remove-Item -LiteralPath "HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\$studioDisplayAppId" -Recurse -Force -ErrorAction SilentlyContinue
}

# A process that has just ended or a virus scanner can hold a file for a moment.
function Remove-ToolFolder {
    for ($try = 1; [IO.Directory]::Exists($toolsRoot); $try++) {
        try { Remove-Item -LiteralPath $toolsRoot -Recurse -Force -ErrorAction Stop; return }
        catch {
            if ($try -eq 20) {
                $left.Add($toolsRoot)
                return
            }
        }
        Start-Sleep -Milliseconds 500
    }
}

if (Test-RepairRunning) { throw "A display repair is running. Remove the controller when it has finished." }

$trayRan = Test-StudioDisplayMutexHeld -Name "StudioDisplayManager"
Stop-RunningVersion
if (Test-RepairRunning) {
    # It began meanwhile.
    Write-Host "A display repair has begun. The removal goes on when it has finished."
    while (Test-RepairRunning) { Start-Sleep -Seconds 1 }
    Stop-RunningVersion
}

# Asked only for what is there: this can be the second try, after a first one that has left something.
$hasDriver = @(Get-ToolDriver).Count -gt 0
if (@(Get-ToolTask).Count -or ($RemoveDriver -and $hasDriver) -or (-not $hasDriver -and (Test-StudioDisplayDriverCertificate))) {
    $report = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplayRemoval-$PID.txt"
    $problem = ""
    try {
        if (Test-IsAdministrator) { Remove-AdministratorParts }
        else {
            Write-Host "$appName needs one approval from Windows to delete its repair task."
            $arguments = @("-ElevatedPart", "-ReportPath", "`"$report`"") + @(if ($RemoveDriver) { "-RemoveDriver" })
            $helper = Start-StudioDisplayScript -Path $PSCommandPath -Arguments $arguments -Elevated
            $helper.WaitForExit()
            if ([IO.File]::Exists($report)) { foreach ($line in [IO.File]::ReadAllLines($report)) { $left.Add($line) } }
        }
    }
    catch { $problem = $_.Exception.Message }
    finally { [IO.File]::Delete($report) }
    if (@(Get-ToolTask).Count) {
        # The task would still run a script with the highest rights, from a folder that would then be empty and that every
        # program of the user can fill. So without the permission everything stays.
        Start-StoppedTray
        throw "The permission of Windows is missing, so nothing was removed. $problem $($left -join ', ')".TrimEnd()
    }
    if (-not $left.Count) {
        # The permission was refused for what is no danger to anybody, or that part has ended without a word.
        if ($problem) { Write-Warning $problem }
        if ($RemoveDriver) { foreach ($name in Get-ToolDriver) { $left.Add("StudioDisplayXdrBootCampStyleMonitor ($name)") } }
        if (-not @(Get-ToolDriver).Count -and (Test-StudioDisplayDriverCertificate)) { $left.Add("StudioDIsplayWithWindows Local Driver Signing") }
    }
    Write-Host "$appName repair task deleted."
}

Write-Host "$appName files are being deleted."
Remove-UserEntries
# Windows deletes no folder in which a program stands, and this script can have been started from there.
Set-Location -LiteralPath $env:SystemRoot
[Environment]::CurrentDirectory = $env:SystemRoot
Remove-ToolFolder
Write-Host "$appName files deleted."
if ($hasDriver -and -not $RemoveDriver) { Write-Host "The monitor driver that a repair has installed stays, and so does its certificate. -RemoveDriver removes both." }
if ($left.Count) {
    foreach ($name in $left) { Write-Host "Left: $name" }
    exit 3
}
Write-Host "$appName was removed."
exit 0
