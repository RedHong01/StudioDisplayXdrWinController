[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$Subject = "CN=StudioDIsplayWithWindows Local Driver Signing",
    [string]$Thumbprint = "",
    [switch]$Elevate
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

if ($Elevate -and -not (Test-IsAdministrator)) {
    $arguments = @("-Subject", "`"$Subject`"")
    if ($Thumbprint) { $arguments += "-Thumbprint", "`"$Thumbprint`"" }
    if ($WhatIfPreference) { $arguments += "-WhatIf" }
    $process = Start-StudioDisplayScript -Path $PSCommandPath -Arguments $arguments -Elevated
    $process.WaitForExit()
    Write-Host "The removal with administrator rights has ended."
    exit 0
}

$stores = @("Cert:\CurrentUser\My")
if (Test-IsAdministrator) {
    $stores += @(
        "Cert:\LocalMachine\My",
        "Cert:\LocalMachine\Root",
        "Cert:\LocalMachine\TrustedPublisher"
    )
}

$found = 0
foreach ($store in $stores) {
    $certificates = Get-ChildItem -Path $store -ErrorAction SilentlyContinue |
        Where-Object {
            if (-not [string]::IsNullOrWhiteSpace($Thumbprint)) {
                $_.Thumbprint -eq $Thumbprint
            }
            else {
                $_.Subject -eq $Subject
            }
        }

    foreach ($certificate in $certificates) {
        $found++
        $target = Join-Path $store $certificate.Thumbprint
        if ($PSCmdlet.ShouldProcess($target, "Remove Studio Display local signing certificate")) {
            Remove-Item -LiteralPath $target -Force
            Write-Host "Removed certificate $($certificate.Thumbprint) from $store"
        }
    }
}

if ($found -eq 0) {
    Write-Host "No matching Studio Display local signing certificate was found."
}
