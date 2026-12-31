[CmdletBinding()]
param(
    [switch]$SkipAutoStart,
    [switch]$SkipStartNow
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

$sourceRoot = $PSScriptRoot
$appName = "Studio Display XDR Win Controller"
$installRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"
$starterPath = Join-Path $installRoot "Start-StudioDisplayManager.ps1"
$registrarPath = Join-Path $installRoot "Register-StudioDisplayAutoRepairTask.ps1"
$repairLauncherPath = Join-Path $installRoot "Invoke-StudioDisplayAutoRepair.ps1"
$repairTaskName = "$appName Auto Repair"
$legacyRepairTaskName = "StudioDisplayHotPlugHdrRecovery"

$installedFiles = @(
    "Apply-StudioDisplayEdidOverride.ps1",
    "BrightnessKeyBridge.ps1",
    "Find-StudioDisplayXdr.ps1",
    "fonts\CourierPrime-Regular.ttf",
    "fonts\EBGaramond-Regular.ttf",
    "fonts\EBGaramond-SemiBold.ttf",
    "fonts\NotoSerifKR-Regular.ttf",
    "fonts\NotoSerifKR-SemiBold.ttf",
    "fonts\OFL.txt",
    "Get-StudioDisplayAdvancedColorState.ps1",
    "HdrScreenshotGuard.ps1",
    "Install-StudioDisplayBootCampStyleMonitorDriver.ps1",
    "Invoke-StudioDisplayAutoRepair.ps1",
    "LICENSE",
    "Refresh-StudioDisplayXdrLink.ps1",
    "Refresh-StudioDisplayXdrTarget.ps1",
    "Register-StudioDisplayAutoRepairTask.ps1",
    "Remove-StudioDisplayLocalSigningCertificate.ps1",
    "Repair-StudioDisplayAppleUsbInterfaces.ps1",
    "Repair-StudioDisplayExternalMode.ps1",
    "Repair-StudioDisplayIntegrated.ps1",
    "Set-StudioDisplayHdrState.ps1",
    "Show-StudioDisplayRepairProgress.ps1",
    "Start-StudioDisplayManager.ps1",
    "Stop-StudioDisplayManager.ps1",
    "StudioDisplay.ico",
    "StudioDisplayAutomation.ps1",
    "StudioDisplayBackground.ps1",
    "StudioDisplayHid.ps1",
    "StudioDisplayManager.ps1",
    "StudioDisplayPanel.ps1",
    "StudioDisplayPanel.strings.de.json",
    "StudioDisplayPanel.strings.es.json",
    "StudioDisplayPanel.strings.fr.json",
    "StudioDisplayPanel.strings.ja.json",
    "StudioDisplayPanel.strings.json",
    "StudioDisplayPanel.strings.ko.json",
    "StudioDisplayPanel.strings.zh-Hant.json",
    "StudioDisplayPanel.xaml",
    "StudioDisplayPanelData.ps1",
    "StudioDisplayPanelState.ps1",
    "StudioDisplayProcess.ps1",
    "StudioDisplayRepairStatus.ps1",
    "StudioDisplayQuiet.ps1",
    "StudioDisplayRepairWindow.ps1",
    "StudioDisplayRepairWindow.xaml",
    "StudioDisplaySettings.ps1",
    "StudioDisplaySetup.ps1",
    "StudioDisplaySetup.strings.json",
    "StudioDisplayShell.ps1",
    "StudioDisplayState.ps1",
    "StudioDisplayTheme.ps1",
    "StudioDisplayTheme.xaml",
    "StudioDisplayXdrFallbackMonitor.ps1",
    "StudioDisplayXdrLinkCycle.ps1",
    "StudioDisplayXdrNativeRecovery.ps1",
    "SystemBrightnessMirror.ps1",
    "Test-StudioDisplayHotplugAutomation.ps1",
    "Test-StudioDisplayResolutionLadder.ps1",
    "Trace-StudioDisplayBrightnessInput.ps1",
    "Uninstall-StudioDisplayTools.ps1",
    "VERSION",
    "Watch-StudioDisplayHotplugAutomation.ps1",
    "Watch-StudioDisplayRepair.ps1"
)

# Files of earlier versions that must not stay behind.
$obsoleteFiles = @(
    "BrightnessKeyBridge.log",
    "Repair-DiscordStudioDisplayMic.ps1",
    "Repair-StudioDisplayHdrIdentityRollback.ps1",
    "Test-StudioDisplayOfflineMaintenanceGuards.ps1",
    "StudioDisplayAutomationMaintenanceState.json",
    "StudioDisplayHdrGateBlockState.json",
    "StudioDisplayResolutionModeTableBlockState.json"
)

# Runs before anything is stopped or replaced, so that an incomplete download changes nothing.
function Assert-CompleteSource {
    foreach ($name in $installedFiles) {
        $path = Join-Path $sourceRoot $name
        if (-not (Test-Path -LiteralPath $path)) {
            throw "$name is missing next to the installer. Extract the whole archive and install again."
        }

        $problem = $null
        try {
            switch ([IO.Path]::GetExtension($name)) {
                ".ps1" {
                    $parseErrors = $null
                    [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$parseErrors)
                    if ($parseErrors) { $problem = $parseErrors[0].Message }
                }
                ".json" { [void]([IO.File]::ReadAllText($path) | ConvertFrom-Json) }
                ".xaml" { [void][xml][IO.File]::ReadAllText($path) }
                default { if (-not (Get-Item -LiteralPath $path).Length) { $problem = "It is empty." } }
            }
        }
        catch { $problem = $_.Exception.Message }
        if ($problem) { throw "$name is damaged ($problem). Extract the archive again." }
    }
}

# Earlier versions had no mutex for a repair, and the present one has it some seconds after its task has begun.
function Test-RepairRunning {
    return (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") -or
        "$((Get-ScheduledTask -TaskPath '\' -TaskName $repairTaskName -ErrorAction SilentlyContinue).State)" -eq "Running"
}

function Stop-RunningVersion {
    & (Join-Path $sourceRoot "Stop-StudioDisplayManager.ps1")
    if ($LASTEXITCODE -eq 0) { return }

    # After a refused approval only the parts with administrator rights still run.
    if ($trayRan -and -not (Test-StudioDisplayMutexHeld -Name "StudioDisplayManager")) {
        try { & $starterPath }
        catch { Write-Warning $_.Exception.Message }
    }
    throw "The running version could not be stopped, so nothing was installed."
}

# A virus scanner can hold a file for a moment.
function Copy-InstalledFile {
    param([string]$Name)

    $target = Join-Path $installRoot $Name
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
    for ($try = 1; $true; $try++) {
        try {
            Copy-Item -LiteralPath (Join-Path $sourceRoot $Name) -Destination $target -Force
            return
        }
        catch {
            if ($try -eq 10) {
                throw "$Name could not be replaced: $($_.Exception.Message) The controller is stopped and only partly updated. Close the program that uses this file and install again."
            }
        }
        Start-Sleep -Milliseconds 500
    }
}

function Register-RepairTask {
    $task = Get-ScheduledTask -TaskPath '\' -TaskName $repairTaskName -ErrorAction SilentlyContinue
    if ("$($task.State)" -eq "Disabled") {
        Write-Host "$appName repair task is disabled and stays that way."
        return
    }

    $legacyTask = Get-ScheduledTask -TaskPath '\' -TaskName $legacyRepairTaskName -ErrorAction SilentlyContinue
    if ((Test-StudioDisplayRepairTask -Task $task -ScriptPath $repairLauncherPath) -and -not $legacyTask) {
        Write-Host "$appName repair task is already registered."
        return
    }

    try {
        $elevated = -not (Test-IsAdministrator)
        if ($elevated) { Write-Host "$appName needs one approval from Windows to register its repair task." }
        $registrar = Start-StudioDisplayScript -Path $registrarPath -Elevated:$elevated -Arguments @(
            "-TaskName", "`"$repairTaskName`"", "-AppName", "`"$appName`"", "-InstallRoot", "`"$installRoot`"",
            "-UserSid", [Security.Principal.WindowsIdentity]::GetCurrent().User.Value, "-Quiet"
        )
        $registrar.WaitForExit()
        if ($registrar.ExitCode -eq 6) { throw "the permission was given by another account. Automatic repair needs an account that is an administrator itself." }
        if ($registrar.ExitCode -ne 0) { throw "the registration ended with code $($registrar.ExitCode)." }
        Write-Host "$appName repair task registered."
    }
    catch {
        if ($task) {
            Write-Warning "$appName repair task was not brought up to date: $($_.Exception.Message) The present one is not used any more. Approve the change in the panel, or run this installer again."
            return
        }
        Write-Warning "$appName repair task could not be registered: $($_.Exception.Message)"
        Write-Warning "Hot-plug monitoring still runs, but automatic USB4/HDR repair needs this task. Approve it later in the panel, where the first row then says that the permission is missing, or run this installer again."
    }
}

function Register-AutoStart {
    param([string]$RunKeyPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run")

    # New-Item -Force empties a key that exists, and with it every other program's autostart entry.
    if (-not (Test-Path -LiteralPath $RunKeyPath)) { New-Item -Path $RunKeyPath -Force | Out-Null }

    $command = "`"$(Resolve-StudioDisplayPowerShellExe)`" -Sta -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$starterPath`""
    Set-ItemProperty -LiteralPath $RunKeyPath -Name $appName -Value $command
    foreach ($legacyName in "Studio Display Manager", "Studio Display System Brightness Mirror") {
        Remove-ItemProperty -LiteralPath $RunKeyPath -Name $legacyName -ErrorAction SilentlyContinue
    }
}

# Earlier versions also started the tray from the Startup folder.
function Remove-StartupShortcuts {
    param([string]$StartupRoot = (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"))

    foreach ($name in $appName, "Studio Display Manager", "Studio Display System Brightness Mirror") {
        Remove-Item -LiteralPath (Join-Path $StartupRoot "$name.lnk") -Force -ErrorAction SilentlyContinue
    }
}

# The entry in the Start menu opens the panel, and Windows names the notices of the tray after it. A right click on the desktop
# offers it as well.
function Register-StartMenuEntry {
    try {
        . (Join-Path $installRoot "StudioDisplayShell.ps1")
        Set-StudioDisplayStartMenuShortcut -Root $installRoot
        Write-Host "$appName is in the Start menu."
    }
    catch { Write-Warning "The entry in the Start menu could not be made: $($_.Exception.Message)" }
    try {
        Set-StudioDisplayDesktopEntry -Root $installRoot
        Write-Host "$appName is in the menu of the desktop (right click)."
    }
    catch { Write-Warning "The entry in the menu of the desktop could not be made: $($_.Exception.Message)" }
}

# Only the setup program brings Uninstall.exe along. Without it, Windows would have no way to remove the controller. An update
# from the scripts keeps the one that is there and only changes the version in the list.
function Register-UninstallEntry {
    try {
        if (Test-Path -LiteralPath (Join-Path $sourceRoot "Uninstall.exe")) { Copy-InstalledFile -Name "Uninstall.exe" }
        elseif (-not (Test-Path -LiteralPath (Join-Path $installRoot "Uninstall.exe"))) { return }
        . (Join-Path $installRoot "StudioDisplayShell.ps1")
        . (Join-Path $installRoot "StudioDisplayPanelState.ps1")
        $names = [IO.File]::ReadAllText((Join-Path $installRoot "StudioDisplaySetup.strings.json"), [Text.Encoding]::UTF8) | ConvertFrom-Json
        $studioDisplayPanelWords = @{}
        foreach ($language in $names.PSObject.Properties) { $studioDisplayPanelWords[$language.Name] = @{} }
        $name = $names.(Resolve-StudioDisplayPanelLanguage -Preferred (Get-StudioDisplayWindowsLanguage)).name
        Set-StudioDisplayUninstallEntry -Root $installRoot -Name $name -Version ([IO.File]::ReadAllText((Join-Path $installRoot "VERSION")).Trim())
        Write-Host "$appName is in the list of installed apps."
    }
    catch { Write-Warning "The entry in the list of installed apps could not be made: $($_.Exception.Message)" }
}

Assert-CompleteSource
Write-Host "$appName files are complete."
if (Test-RepairRunning) { throw "A display repair is running. Install again when it has finished." }

$trayRan = Test-StudioDisplayMutexHeld -Name "StudioDisplayManager" # Before the first of up to two stops.
Stop-RunningVersion
if (Test-RepairRunning) {
    # It began while Windows asked for approval. It still needs the installed files and can start workers at its end.
    Write-Host "A display repair has begun. The installation goes on when it has finished."
    while (Test-RepairRunning) { Start-Sleep -Seconds 1 }
    Stop-RunningVersion
}

New-Item -ItemType Directory -Force -Path $installRoot | Out-Null
foreach ($name in $obsoleteFiles) {
    Remove-Item -LiteralPath (Join-Path $installRoot $name) -Force -ErrorAction SilentlyContinue
}
Get-ChildItem -LiteralPath (Join-Path $installRoot "reports") -Filter "StudioDisplayNativeHdrReconnect-*.claimed" -File -ErrorAction SilentlyContinue |
    Remove-Item -Force -ErrorAction SilentlyContinue
foreach ($name in $installedFiles) { Copy-InstalledFile -Name $name }
Write-Host "$appName files installed in $installRoot."

Register-RepairTask
Register-StartMenuEntry
Register-UninstallEntry

if ($SkipAutoStart) {
    Write-Host "Auto-start stays as it is."
}
else {
    Register-AutoStart
    Remove-StartupShortcuts
    Write-Host "$appName starts at sign-in."
}

if (-not $SkipStartNow) {
    try { & $starterPath }
    catch { Write-Warning "$appName is installed but not running: $($_.Exception.Message)" }
}
