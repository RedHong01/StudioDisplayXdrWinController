[CmdletBinding()]
param([string]$Name = "Dropline-Setup", [string]$OutputFolder, [string]$SourceFolder)

# Builds the program that people download: dist\<Name>-<version>.exe. It only needs what Windows brings along. SourceFolder
# holds the files that it installs; without it they are those of this folder.

$ErrorActionPreference = "Stop"

$here = $PSScriptRoot
if (-not $SourceFolder) { $SourceFolder = $here }
if (-not $OutputFolder) { $OutputFolder = Join-Path $here "dist" }
$version = [IO.File]::ReadAllText((Join-Path $SourceFolder "VERSION")).Trim()
if ($version -notmatch "^\d+\.\d+\.\d+$") { throw "VERSION has to be three numbers, such as 0.2.0." }
$compiler = Join-Path $env:SystemRoot "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $compiler)) { throw "The C# compiler of Windows is not there: $compiler" }

# What the installer copies stands in its own list, and it needs itself.
$list = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceFolder "Install-StudioDisplayManager.ps1"), [ref]$null, [ref]$null).Find({
        param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and "$($node.Left)" -eq '$installedFiles' }, $true)
$files = @(& ([scriptblock]::Create($list.Right.Extent.Text))) + "Install-StudioDisplayManager.ps1", "Install-StudioDisplayTools.ps1", "Remove-StudioDisplayLegacyTools.ps1", "LICENSE"

$work = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplayBuild-$([Guid]::NewGuid().ToString('N'))"
$payload = Join-Path $work "payload"
[void][IO.Directory]::CreateDirectory($payload)
[void][IO.Directory]::CreateDirectory($OutputFolder)
try {
    foreach ($file in $files) {
        $target = Join-Path $payload $file
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
        Copy-Item -LiteralPath (Join-Path $SourceFolder $file) -Destination $target
    }

    $manifest = Join-Path $work "app.manifest"
    [IO.File]::WriteAllText($manifest, @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"/></requestedPrivileges></security></trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application></compatibility>
  <application xmlns="urn:schemas-microsoft-com:asm.v3"><windowsSettings><dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true</dpiAware></windowsSettings></application>
</assembly>
'@)
    $about = Join-Path $work "About.cs"
    [IO.File]::WriteAllText($about, "using System.Reflection; [assembly: AssemblyTitle(`"Dropline Setup`")] [assembly: AssemblyProduct(`"Dropline`")] [assembly: AssemblyCompany(`"RedHong01`")] " +
        "[assembly: AssemblyDescription(`"Installs, updates and removes the controller for an external Studio Display.`")] [assembly: AssemblyCopyright(`"MIT License`")] [assembly: AssemblyVersion(`"$version.0`")] [assembly: AssemblyFileVersion(`"$version.0`")]")
    $common = "/nologo", "/target:winexe", "/platform:anycpu", "/optimize+", "/codepage:65001", "/win32icon:$(Join-Path $SourceFolder 'StudioDisplaySetup.ico')", "/win32manifest:$manifest",
        "/reference:System.dll", "/reference:System.Drawing.dll", "/reference:System.Windows.Forms.dll", "/reference:System.IO.Compression.dll", "/reference:System.IO.Compression.FileSystem.dll"
    $build = {
        param([string]$To, [string[]]$More)
        $said = & $compiler $common $More "/out:$To" (Join-Path $SourceFolder "StudioDisplaySetup.cs") $about 2>&1
        if ($LASTEXITCODE -ne 0) { throw "The compiler has failed: $said" }
    }
    & $build (Join-Path $payload "Uninstall.exe") @()

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $archive = Join-Path $work "payload.zip"
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $archive, "Optimal", $false)
    $setup = Join-Path $OutputFolder "$Name-$version.exe"
    & $build $setup @("/resource:$archive,payload.zip")
}
finally { [IO.Directory]::Delete($work, $true) }

$hash = (Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$setup.sha256", "$hash  $(Split-Path -Leaf $setup)`n")
Write-Host "Built: $setup ($([Math]::Round((Get-Item -LiteralPath $setup).Length / 1MB, 1)) MB)"
Write-Host "SHA-256: $hash"
