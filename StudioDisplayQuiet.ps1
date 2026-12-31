# Some laptops come with a program of their maker that comments on the display. OSDTpDetect.exe recommends the colour correction
# of its maker whenever the brightness has been changed while HDR is off. So with this tool a notification follows the
# brightness keys that has nothing to do with the external display. Windows can switch off the notifications of a single
# program, and this is the same switch as in Settings > System > Notifications.

$studioDisplayMakerPrograms = @("OSDTpDetect.exe")

# Switches their notifications off and returns the programs for which it has just done that. The service of Windows that shows
# them knows only at the next sign-in. It is done only once for each program: who switches them on again in the settings of
# Windows, keeps them. Windows lists a program only after its first notification, so the tray asks for this again and again.
function Disable-StudioDisplayMakerNotice {
    param([Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)

    $list = $User.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", $true)
    if (-not $list) { return }
    try {
        foreach ($name in $list.GetSubKeyNames()) {
            # The name is the path of the program, with slashes in place of the backslashes.
            $program = $name.Split("/")[-1]
            if ($program -notin $studioDisplayMakerPrograms) { continue }
            $entry = $list.OpenSubKey($name, $true)
            try {
                if ($null -ne $entry.GetValue("StudioDisplayTools")) { continue }
                $on = $entry.GetValue("Enabled") -ne 0
                if ($on) {
                    $entry.SetValue("Enabled", 0, "DWord")
                    $program
                }
                $entry.SetValue("StudioDisplayTools", $(if ($on) { 1 } else { 2 }), "DWord") # 2: it was off before
            }
            finally { $entry.Dispose() }
        }
    }
    finally { $list.Dispose() }
}

# Puts back what the function above has done, when the controller is removed: notifications that the user has not touched since
# are on again.
function Restore-StudioDisplayMakerNotice {
    param([Microsoft.Win32.RegistryKey]$User = [Microsoft.Win32.Registry]::CurrentUser)

    $list = $User.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Notifications\Settings", $true)
    if (-not $list) { return }
    try {
        foreach ($name in $list.GetSubKeyNames()) {
            if ($name.Split("/")[-1] -notin $studioDisplayMakerPrograms) { continue }
            $entry = $list.OpenSubKey($name, $true)
            try {
                if ($entry.GetValue("StudioDisplayTools") -eq 1 -and $entry.GetValue("Enabled") -eq 0) { $entry.DeleteValue("Enabled", $false) }
                $entry.DeleteValue("StudioDisplayTools", $false)
            }
            finally { $entry.Dispose() }
        }
    }
    finally { $list.Dispose() }
}
