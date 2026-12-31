[CmdletBinding()]
param([string]$SourceRoot)

# Checks that the notifications of the laptop maker's program are switched off, and nothing else. The registry of the user is
# not touched: the entries are in a file of the test that Windows loads as a registry for this process alone.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
. (Join-Path $SourceRoot "StudioDisplayQuiet.ps1")

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class TestRegistry {
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)] static extern int RegLoadAppKey(string file, out SafeRegistryHandle key, uint rights, uint options, uint reserved);
    public static Microsoft.Win32.RegistryKey Load(string file) {
        SafeRegistryHandle key; int code = RegLoadAppKey(file, out key, 0xF003F, 0, 0);
        if (code != 0) throw new System.ComponentModel.Win32Exception(code);
        return Microsoft.Win32.RegistryKey.FromHandle(key);
    }
}
"@

$passed = $failed = 0
function Assert-Same {
    param([string]$Name, [string]$Expected, [string]$Actual)

    if ($Actual -ceq $Expected) { $script:passed++; Write-Host "ok   $Name" }
    else { $script:failed++; Write-Host "FAIL $Name`: '$Actual', expected '$Expected'" }
}

$folder = Join-Path ([IO.Path]::GetTempPath()) ("StudioDisplayQuietTest-" + [Guid]::NewGuid().ToString("N"))
[void][IO.Directory]::CreateDirectory($folder)
$user = $null
try {
    $user = [TestRegistry]::Load("$folder\user.dat")
    Assert-Same "Where Windows has no list yet, nothing happens" "" (Disable-StudioDisplayMakerNotice -User $user)

    $path = "Software\Microsoft\Windows\CurrentVersion\Notifications\Settings"
    $maker = "{6D809377-6AF0-444B-8957-A3773F02200E}/OEM/$([char]0x63A7)$([char]0x5236)/OSDTpDetect.exe"
    $others = "Windows.SystemToast.Compat", "{6D809377-6AF0-444B-8957-A3773F02200E}/OEM/OSDTpDetect.exe/Other.exe", "NotOSDTpDetect.exe"
    foreach ($name in $others) { $user.CreateSubKey("$path\$name").Dispose() }
    Assert-Same "Without that program nothing happens" "" (Disable-StudioDisplayMakerNotice -User $user)

    $entry = $user.CreateSubKey("$path\$maker")
    Assert-Same "Its notifications are switched off" "OSDTpDetect.exe 0" "$(Disable-StudioDisplayMakerNotice -User $user) $($entry.GetValue('Enabled'))"
    Assert-Same "It is told only once" " 0" "$(Disable-StudioDisplayMakerNotice -User $user) $($entry.GetValue('Enabled'))"
    $entry.SetValue("Enabled", 1, "DWord")
    Assert-Same "Switched on again by the user, they stay on" " 1" "$(Disable-StudioDisplayMakerNotice -User $user) $($entry.GetValue('Enabled'))"
    $entry.DeleteValue("Enabled")
    Assert-Same "Also where Windows takes the value away for that" " " "$(Disable-StudioDisplayMakerNotice -User $user) $($entry.GetValue('Enabled'))"
    $entry.DeleteValue("StudioDisplayTools")
    $entry.SetValue("Enabled", 0, "DWord")
    Assert-Same "What the user has switched off before is not told" " 0" "$(Disable-StudioDisplayMakerNotice -User $user) $($entry.GetValue('Enabled'))"

    # When the controller is removed. The text is what the entry says and what is left of the mark.
    $after = { Restore-StudioDisplayMakerNotice -User $user; "$($entry.GetValue('Enabled')) $($entry.GetValue('StudioDisplayTools'))" }
    Assert-Same "Removing the controller leaves off what was off before it came" "0 " (& $after)
    $entry.DeleteValue("Enabled")
    [void](Disable-StudioDisplayMakerNotice -User $user)
    Assert-Same "It switches on again what the controller has switched off" " " (& $after)
    [void](Disable-StudioDisplayMakerNotice -User $user)
    $entry.SetValue("Enabled", 1, "DWord")
    Assert-Same "It leaves on what the user has switched on since" "1 " (& $after)
    $entry.Dispose()
    $values = foreach ($name in $others) { $other = $user.OpenSubKey("$path\$name"); $other.ValueCount; $other.Dispose() }
    Assert-Same "Other programs are left alone" "0 0 0" ($values -join " ")
}
finally {
    if ($user) { $user.Dispose() }
    # Windows lets go of the file a moment after the last key is closed.
    foreach ($try in 1..20) { try { [IO.Directory]::Delete($folder, $true); break } catch { [GC]::Collect(); [GC]::WaitForPendingFinalizers(); Start-Sleep -Milliseconds 100 } }
}

Write-Host "$passed of $($passed + $failed) checks passed."
if ($failed) { exit 1 }
