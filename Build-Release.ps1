[CmdletBinding()]
param(
    [string]$ProjectName = "StudioDisplayXdrWinController"
)

# Builds what a release consists of, in dist\: the setup program with its checksum, and the ZIP with the scripts.

$ErrorActionPreference = "Stop"

$projectRoot = $PSScriptRoot
$version = [IO.File]::ReadAllText((Join-Path $projectRoot "VERSION")).Trim()
$distRoot = Join-Path $projectRoot "dist"
$stagingRoot = Join-Path $distRoot "$ProjectName-v$Version"
$zipPath = Join-Path $distRoot "$ProjectName-v$Version.zip"

$rootFiles = @(
    ".gitattributes",
    ".gitignore",
    "CHANGELOG.md",
    "README.md"
)

$directories = @(
    "docs"
)

$scriptFiles = @(
    "Apply-StudioDisplayEdidOverride.ps1",
    "BrightnessKeyBridge.ps1",
    "Build-Release.ps1",
    "Build-Setup.ps1",
    "Check-StudioDisplayGaming.ps1",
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
    "Install-StudioDisplayManager.ps1",
    "Install-StudioDisplayTools.ps1",
    "Invoke-StudioDisplayAutoRepair.ps1",
    "LICENSE",
    "Open-StudioDisplayColorTools.ps1",
    "Publish-GitHubRelease.ps1",
    "Refresh-StudioDisplayXdrLink.ps1",
    "Refresh-StudioDisplayXdrTarget.ps1",
    "Register-StudioDisplayAutoRepairTask.ps1",
    "Remove-StudioDisplayLegacyTools.ps1",
    "Remove-StudioDisplayLocalSigningCertificate.ps1",
    "Repair-StudioDisplayAppleUsbInterfaces.ps1",
    "Repair-StudioDisplayExternalMode.ps1",
    "Repair-StudioDisplayIntegrated.ps1",
    "Set-StudioDisplayHdrState.ps1",
    "Show-StudioDisplayRepairProgress.ps1",
    "Start-StudioDisplayManager.bat",
    "Start-StudioDisplayManager.ps1",
    "Stop-StudioDisplayManager.bat",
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
    "StudioDisplaySetup.cs",
    "StudioDisplaySetup.ico",
    "StudioDisplaySetup.ps1",
    "StudioDisplaySetup.strings.json",
    "StudioDisplayShell.ps1",
    "StudioDisplayState.ps1",
    "StudioDisplayTestPc.ps1",
    "StudioDisplayTestRepair.ps1",
    "StudioDisplayTheme.ps1",
    "StudioDisplayTheme.xaml",
    "StudioDisplayXdrFallbackMonitor.ps1",
    "StudioDisplayXdrLinkCycle.ps1",
    "StudioDisplayXdrNativeRecovery.ps1",
    "SystemBrightnessMirror.ps1",
    "Test-StudioDisplayAutomation.ps1",
    "Test-StudioDisplayBrightness.ps1",
    "Test-StudioDisplayDiagnostics.ps1",
    "Test-StudioDisplayHotplugAutomation.ps1",
    "Test-StudioDisplayLifecycle.ps1",
    "Test-StudioDisplayPanelData.ps1",
    "Test-StudioDisplayPanelState.ps1",
    "Test-StudioDisplayPanelView.ps1",
    "Test-StudioDisplayRepairFlow.ps1",
    "Test-StudioDisplayRepairGuard.ps1",
    "Test-StudioDisplayResolutionLadder.ps1",
    "Test-StudioDisplayScreenshotGuard.ps1",
    "Test-StudioDisplayQuiet.ps1",
    "Test-StudioDisplaySetup.ps1",
    "Test-StudioDisplayShell.ps1",
    "Test-StudioDisplayTray.ps1",
    "Trace-StudioDisplayBrightnessInput.ps1",
    "Uninstall-StudioDisplayTools.ps1",
    "VERSION",
    "Watch-StudioDisplayHotplugAutomation.ps1",
    "Watch-StudioDisplayRepair.ps1"
)

$excludedReleaseDocs = @(
    "Discord-StudioDisplay-Overwatch-Troubleshooting.md",
    "The-Alters-Studio-Display-XDR.md",
    "Zenless-Zone-Zero-Studio-Display-XDR.md"
)

# Stops the build when a listed file is missing.
function Copy-ReleaseFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,
        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $DestinationPath) | Out-Null
    Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force
}

if (Test-Path -LiteralPath $stagingRoot) {
    Remove-Item -LiteralPath $stagingRoot -Recurse -Force
}

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

New-Item -ItemType Directory -Force -Path $stagingRoot | Out-Null

foreach ($fileName in $rootFiles) {
    Copy-ReleaseFile -SourcePath (Join-Path $projectRoot $fileName) -DestinationPath (Join-Path $stagingRoot $fileName)
}

foreach ($directoryName in $directories) {
    $sourceDirectory = Join-Path $projectRoot $directoryName
    if (Test-Path -LiteralPath $sourceDirectory) {
        Get-ChildItem -LiteralPath $sourceDirectory -Recurse -File |
            Where-Object {
                if ($directoryName -eq "docs") {
                    $_.Name -notin $excludedReleaseDocs
                }
                else {
                    $true
                }
            } |
            ForEach-Object {
                $relativePath = $_.FullName.Substring($sourceDirectory.Length).TrimStart("\")
                Copy-ReleaseFile -SourcePath $_.FullName -DestinationPath (Join-Path (Join-Path $stagingRoot $directoryName) $relativePath)
            }
    }
}

foreach ($fileName in $scriptFiles) {
    Copy-ReleaseFile -SourcePath (Join-Path $projectRoot $fileName) -DestinationPath (Join-Path $stagingRoot $fileName)
}

Compress-Archive -LiteralPath $stagingRoot -DestinationPath $zipPath -Force

Write-Host "Release folder: $stagingRoot"
Write-Host "Release archive: $zipPath"

# Out of the folder that has just been packed, so that both hold the same files.
& (Join-Path $stagingRoot "Build-Setup.ps1") -OutputFolder $distRoot
