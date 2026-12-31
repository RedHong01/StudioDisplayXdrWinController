# What the user has chosen, and what has to be remembered about a trouble until it is over. The installer leaves this
# file alone. Needs StudioDisplayState.ps1.

# Returns the settings; what is missing gets its default. If the file is there but cannot be read, Unreadable is true:
# nobody knows then what the user has switched off, so nothing of that may start by itself.
function Get-StudioDisplaySettings {
    param([Parameter(Mandatory = $true)][string]$Root)

    $settings = [ordered]@{
        Language = ""                         # a key of StudioDisplayPanel.strings.json; empty: the language of Windows
        AutoRepair = $true
        LitDisplays = ""                      # One: only the XDR; Both; empty: the user has not been asked yet
        BrightnessKeys = $true
        KeyStep = 5                           # by how many percent one press of a brightness key changes the XDR
        ScreenshotGuard = $true
        HdrOffByUser = $false
        Accepted = ""                         # what the user puts up with for now: Hdr, Video, Lum, Fallback or Mode
        AcceptedAt = [DateTime]::MinValue
        TroubleSince = [DateTime]::MinValue   # when something was found missing for the first time
        TriedReplug = $false
        TriedReboot = $false
        FailedRepairs = 0
        FirstNoteSent = $false
        Unreadable = $false
    }
    $path = Join-Path $Root "StudioDisplaySettings.json"
    if ([IO.File]::Exists($path)) {
        # Another program can hold the file for a moment.
        for ($try = 1; -not $saved -and $try -le 5; $try++) {
            if ($try -gt 1) { Start-Sleep -Milliseconds 40 }
            $saved = Read-StudioDisplayStateFile -Path $path
        }
        if (-not $saved) { $settings.Unreadable = $true }
        foreach ($name in @($settings.Keys)) {
            $value = $saved.$name
            if ($settings[$name] -is [DateTime]) { $settings[$name] = Get-StudioDisplayStateTime -State $saved -Name $name }
            elseif ($settings[$name] -is [int]) { if ($value -is [int] -and $value -gt 0) { $settings[$name] = $value } }
            elseif ($null -ne $value -and $value.GetType() -eq $settings[$name].GetType() -and $name -ne "Unreadable") { $settings[$name] = $value }
        }
        if ($settings.KeyStep -gt 50) { $settings.KeyStep = 5 }
        if ($settings.LitDisplays -notin "One", "Both") { $settings.LitDisplays = "" }
        if ($settings.Accepted -notin "Hdr", "Video", "Lum", "Fallback", "Mode") { $settings.Accepted = "" }
    }
    [pscustomobject]$settings
}

# Changes some of the settings and returns them all. It reads the file again first, because other programs of this
# project change it too. A file that cannot be read is kept under another name.
function Set-StudioDisplaySettings {
    param([Parameter(Mandatory = $true)][string]$Root, [Parameter(Mandatory = $true)][hashtable]$Change)

    $path = Join-Path $Root "StudioDisplaySettings.json"
    $settings = Get-StudioDisplaySettings -Root $Root
    if ($settings.Unreadable) {
        $aside = Join-Path $Root "StudioDisplaySettings.unreadable.json"
        [IO.File]::Delete($aside)
        [IO.File]::Move($path, $aside)
        $settings.Unreadable = $false
    }
    foreach ($name in $Change.Keys) {
        if ($name -eq "Unreadable" -or -not $settings.PSObject.Properties[$name]) { throw "There is no setting $name." }
        $settings.$name = $Change[$name]
    }

    $state = [ordered]@{ Version = 1; UpdatedAt = (Get-Date).ToString("o") }
    foreach ($property in $settings.PSObject.Properties) {
        if ($property.Name -eq "Unreadable") { continue }
        $state[$property.Name] = if ($property.Value -isnot [DateTime]) { $property.Value }
        elseif ($property.Value -ne [DateTime]::MinValue) { $property.Value.ToString("o") }
        else { "" }
    }
    Write-StudioDisplayStateFile -Path $path -State $state
    $settings
}

# Returns KeyStep for the services of the brightness keys. They ask at every press, and a key cannot wait, so the file is only
# read again after it has been written.
$studioDisplayKeyStep = @{ WrittenAt = $null; Value = 5 }
function Get-StudioDisplayKeyStep {
    param([Parameter(Mandatory = $true)][string]$Root)

    $writtenAt = [IO.File]::GetLastWriteTimeUtc((Join-Path $Root "StudioDisplaySettings.json"))
    if ($studioDisplayKeyStep.WrittenAt -ne $writtenAt) {
        $studioDisplayKeyStep.Value = (Get-StudioDisplaySettings -Root $Root).KeyStep
        $studioDisplayKeyStep.WrittenAt = $writtenAt
    }
    $studioDisplayKeyStep.Value
}

# Returns what the user puts up with for now, or an empty string. The simple display mode is over when Windows was
# switched on or the display was connected again since then.
function Get-StudioDisplayAccepted {
    param([Parameter(Mandatory = $true)][string]$Root, [Parameter(Mandatory = $true)][object]$Settings)

    if ($Settings.Accepted -eq "Fallback" -and ($Settings.AcceptedAt -le (Get-StudioDisplayStartTime) -or
        $Settings.AcceptedAt -lt (Get-StudioDisplayReconnectTime -Root $Root))) { return "" }
    $Settings.Accepted
}
