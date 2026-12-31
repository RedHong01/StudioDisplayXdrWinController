[CmdletBinding()]
param(
    [string]$ProjectName = "StudioDisplayXdrWinController",
    [string]$Repo = "RedHong01/StudioDisplayXdrWinController",
    [switch]$SkipBuild,
    [switch]$Draft
)

$ErrorActionPreference = "Stop"

$gh = @(
    "$env:ProgramFiles\GitHub CLI\gh.exe",
    "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $gh) {
    $command = Get-Command gh -ErrorAction SilentlyContinue
    if ($command) {
        $gh = $command.Source
    }
}

if (-not $gh) {
    throw "GitHub CLI (gh) was not found. Install with: winget install --id GitHub.cli -e"
}

Write-Host "==> Checking GitHub authentication"
& $gh auth status
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "Not logged in. Run this once, then rerun this script:"
    Write-Host "  & `"$gh`" auth login --hostname github.com --git-protocol https --web"
    throw "GitHub CLI authentication is required before publishing a release."
}

$projectRoot = $PSScriptRoot
$version = [IO.File]::ReadAllText((Join-Path $projectRoot "VERSION")).Trim()
$tag = "v$version"
$zipPath = Join-Path $projectRoot "dist\$ProjectName-v$version.zip"
$setupPath = Join-Path $projectRoot "dist\Dropline-Setup-$version.exe"
$assets = $setupPath, "$setupPath.sha256", $zipPath
$title = "Studio Display XDR Win Controller $tag"

if (-not (Select-String -LiteralPath (Join-Path $projectRoot "CHANGELOG.md") -Pattern "^## $([regex]::Escape($version)) - " -Quiet)) { throw "CHANGELOG.md has no entry for $version yet." }

# The archive holds the files of this folder, so the tag must point to the same state. It takes everything in docs,
# also files that Git ignores.
$changes = @(& git -C $projectRoot status --porcelain) + @(& git -C $projectRoot status --porcelain --ignored -- docs)
$commit = & git -C $projectRoot rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $changes) {
    throw "Commit and push the changes in $projectRoot before publishing a release:`n$($changes -join "`n")"
}

if (-not $SkipBuild) {
    Write-Host "==> Building release package $tag"
    & (Join-Path $projectRoot "Build-Release.ps1") -ProjectName $ProjectName
}
$committed = [DateTimeOffset]::Parse((& git -C $projectRoot log -1 --format=%cI)).LocalDateTime
foreach ($asset in $assets) {
    if (-not (Test-Path -LiteralPath $asset)) { throw "This part of the release was not found: $asset" }
    if ((Get-Item -LiteralPath $asset).LastWriteTime -lt $committed) { throw "$asset is older than the last commit. Publish without -SkipBuild." }
}

$notesFile = Join-Path $env:TEMP "StudioDisplayXdrWinController-$tag-notes.md"
@"
## Studio Display XDR Win Controller $tag

Open-source PowerShell utilities for Apple Studio Display XDR on Windows 11, version 24H2 or later. Dropline is the short
name. So far tested on one computer. Studio Display and Studio Display XDR are Apple products. This tool is not affiliated
with Apple.

### Install or update

Download ``Dropline-Setup-$version.exe`` and open it. Windows asks for permission for the automatic repair, and once more if
an old version runs with administrator rights; the program is then called ``Windows PowerShell``. The file is not signed, so Windows may say that it protected your PC: choose
``More info``, then ``Run anyway``. While Smart App Control is on, Windows makes no exception and the file cannot be opened.
To remove it, use ``Installed apps`` in the settings of Windows.

``$ProjectName-v$version.zip`` holds the scripts and the diagnostic tools, with ``README.md`` and ``CHANGELOG.md``.
"@ | Set-Content -LiteralPath $notesFile -Encoding UTF8

# gh reports an unknown tag as an error, and Windows PowerShell would end the script on that output.
& { $ErrorActionPreference = "Continue"; & $gh api "repos/$Repo/git/refs/tags/$tag" 2>$null | Out-Null }
if ($LASTEXITCODE -eq 0) { throw "The tag $tag already exists in $Repo. Publish under a new version." }

$releaseArgs = @("release", "create", $tag) + $assets + @(
    "--repo", $Repo,
    "--target", $commit,
    "--title", $title,
    "--notes-file", $notesFile
)

if ($Draft) {
    $releaseArgs += "--draft"
}

Write-Host "==> Creating GitHub release $tag"
Write-Host "Assets: $($assets -join ', ')"
& $gh @releaseArgs

if ($LASTEXITCODE -ne 0) {
    throw "gh release create failed with exit code $LASTEXITCODE"
}

Write-Host ""
Write-Host "Release published:"
& $gh release view $tag --repo $Repo --web
