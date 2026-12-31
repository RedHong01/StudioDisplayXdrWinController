[CmdletBinding()]
param([string]$SourceRoot)

# Checks what the panel, the repair window, the menu, the icon and the notices show in every situation, and that a click
# always leads somewhere and back again. The two tables below come from the prototype of the interface.

$ErrorActionPreference = "Stop"
[Threading.Thread]::CurrentThread.CurrentCulture = "tr-TR" # Its upper-case i is not I, and its decimal point is a comma.
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
. (Join-Path $SourceRoot "StudioDisplayPanelState.ps1")

$results = New-Object Collections.Generic.List[object]
function Assert-Value {
    param([string]$Name, $Expected, $Actual)

    $ok = "$Actual" -ceq "$Expected"
    $results.Add([pscustomobject]@{ Name = $Name; Ok = $ok; Detail = if ($ok) { "" } else { "'$Actual', expected '$Expected'" } })
}

# A state is written as its differences from the usual one: "hdr=lost res=replug tried=repair,replug why=yes".
function New-State {
    param([string]$Changes, [string]$Language = "zh-CN")

    $state = @{
        app = "on"; cable = "in"; gone = $false; fresh = $false; both = $false; pair = $false; only = ""; pic = "ok"; hdr = "on"
        noHdr = $false; keys = "on"; lum = $true; guard = $true; auto = $true; perm = $true; blind = $false; run = ""; other = $false
        stuck = $false; step = 1; was = "lost"; ending = ""; res = ""; last = ""; tried = @(); calm = $false; busy = ""; miss = ""
        leave = $false; panel = $true; row = ""; ask = ""; at = "panel"; why = $false; menu = 0; win = $false; uac = ""; note = ""
        ext = ""; start = $false; unlisted = $false; lid = $false; keyStep = 5; lang = $Language
    }
    foreach ($change in $Changes.Split([char[]]" ", [StringSplitOptions]::RemoveEmptyEntries)) {
        $key, $value = $change.Split([char[]]"=", 2)
        if (-not $state.ContainsKey($key)) { throw "There is no $key in a state." }
        $state[$key] = if ($key -eq "tried") { @($value.Split(",")) } elseif ($state[$key] -is [bool]) { $value -eq "yes" } elseif ($state[$key] -is [int]) { [int]$value } else { $value }
    }
    $state
}

# --- the words

# Finds the key of a text, so that the tables stay right when a wording changes. Title, text and what to do must all begin
# like the words under the key; the longest such text wins, because some differ only in what they add.
function Find-TextKey {
    param([string]$Title, [string]$Text, [string]$Go, [string[]]$Groups = @("need", "body"))

    $words = Get-PanelWords @{ lang = "zh-CN" }
    $best = ""
    $most = -1
    foreach ($group in $Groups) {
        foreach ($pair in $words[$group].GetEnumerator() | Sort-Object { $_.Key }) {
            $value = $pair.Value
            if ($value -is [array]) { $head, $middle, $end = $value } else { $head = ""; $middle = $value; $end = "" }
            $end = @($end)[0]
            if ($head -cne $Title -or -not $Text.StartsWith($middle, [StringComparison]::Ordinal)) { continue }
            if ($Go -and $end -and -not $Go.StartsWith($end, [StringComparison]::Ordinal)) { continue }
            if ($middle.Length -gt $most) { $best = "$group.$($pair.Key)"; $most = $middle.Length }
        }
    }
    if ($best) { $best } else { "'$Title$Text'" }
}

function Get-OpenText {
    param($Parts)

    if (-not $Parts.Count) { return "" }
    $title = if ($Parts[0].kind -eq "title") { $Parts[0].text }
    $text = @($Parts | Where-Object { $_.kind -eq "text" })[0].text
    $go = @($Parts | Where-Object { $_.kind -eq "go" })[0].text
    Find-TextKey "$title" "$text" "$go"
}

# What a panel shows in one line: the word, its colour, the icon, where the line is broken, the open row, its text, what
# can be clicked in it (* the main button, ~ an action that is under way, +/- a switch, = the value that is chosen), and both
# brightness controls.
function Get-PanelSignature {
    param([hashtable]$State, [hashtable]$Live)

    $model = Get-StudioDisplayPanelModel -State $State -Live $Live
    $open = @($model.rows | Where-Object { $_.parts.Count })[0]
    $acts = foreach ($part in $open.parts) {
        if ($part.kind -eq "switch") { "$(if ($part.on) { '+' } else { '-' })$($part.do)$(if ($part.wait) { '~' })" }
        if ($part.kind -eq "pick") { "=$(($part.picks | Where-Object { $_.on }).do)" }
        if ($part.kind -eq "acts") { foreach ($item in $part.items) { if (-not $item.end) { "$(if ($item.kind -eq 'button') { '*' })$($item.do)$(if ($item.wait) { '~' })" } } }
    }
    if ($model.ask) { $open = @{ id = "ask" }; $acts = "*$($model.ask.yes.do)", $model.ask.no.do }
    $lines = foreach ($row in $model.rows) { if ($row.st -in "cut", "now") { "$($row.id)$(if ($row.st -eq 'now') { '>' } elseif ($row.cut) { ":$($row.cut)" })" } }
    @(
        (Get-StudioDisplayPanelWordKey $State), $model.tone, (Get-StudioDisplayPanelIconKey $State), ($lines -join ","), $open.id
        $(if ($model.ask) { Find-TextKey $model.ask.title $model.ask.text $model.ask.yes.label "ask" } else { Get-OpenText $open.parts })
        ($acts -join " ")
        "$(if ($model.bright.on) { '+' } else { '-' })$((Find-TextKey '' $model.bright.note '' 'bright') -replace '^bright\.')$(if ($model.bright.act) { ' ' + $model.bright.act.do })"
        "$(if ($model.inner.on) { '+' } else { '-' })$(if ($model.inner.note) { (Find-TextKey '' $model.inner.note '' 'bright') -replace '^bright\.' })"
    ) -join " | "
}

# The same for the repair window: the word, its colour, the step, the text, whose turn it is, what stands on the right, the
# buttons from left to right and the links.
function Get-WindowSignature {
    param([hashtable]$State, [hashtable]$Live, [hashtable]$Last)

    $model = Get-StudioDisplayRepairWindowModel -State $State -Live $Live -Last $Last
    $words = Get-PanelWords $State
    $text = if ($model.asking) { Find-TextKey $model.title $model.desc $model.primary.label "ask" } else { Find-TextKey $model.title $model.desc "$(if ($model.next) { $model.next[1] })" "need", "stage" }
    $who = if ($model.next) { @($words.who.GetEnumerator() | Where-Object { $_.Value -eq $model.next[0] })[0].Key } elseif ($model.acts) { "list" }
    # Several results share a word; the first of their keys stands for all.
    $word = @($words.word.GetEnumerator() | Where-Object { $_.Value -eq $model.word } | Sort-Object Key)[0].Key
    $meta = foreach ($pair in $words.meta.GetEnumerator() | Sort-Object Key) { if ($pair.Value -is [array]) { $index = [array]::IndexOf($pair.Value, $model.meta); if ($index -ge 0) { "$($pair.Key)$index"; break } } elseif ($pair.Value -eq $model.meta) { $pair.Key; break } }
    @(
        $word, $model.tone, $model.step, "$text", "$who", $(if ($meta) { $meta } else { $model.meta })
        "$(if ($model.second) { $model.second.do })$(if ($model.primary) { " $(if (-not $model.primary.plain) { '*' })$($model.primary.do)" })".Trim()
        (@($model.links | ForEach-Object { $_.do }) -join " ")
    ) -join " | "
}

function Test-Words {
    $main = Join-Path $SourceRoot "StudioDisplayPanel.strings.json"
    $gaps = @(Initialize-StudioDisplayPanelText -Path (@($main) + @(Get-ChildItem -LiteralPath $SourceRoot -Filter "StudioDisplayPanel.strings.*.json" -File | ForEach-Object { $_.FullName })))
    $script:languages = @(Get-StudioDisplayPanelLanguages | ForEach-Object { $_.Tag })
    Assert-Value "Every language has every word" "" ($gaps -join ", ")
    Assert-Value "The languages, in the order of the menu" "de Deutsch, en English, es Español, fr Français, ko 한국어, ja 日本語, zh-CN 简体中文, zh-Hant 繁體中文" (@(Get-StudioDisplayPanelLanguages | ForEach-Object { "$($_.Tag) $($_.Name)" }) -join ", ")

    # A number that a sentence expects must be there in both languages, or -f fails or drops it.
    $marks = foreach ($tag in $languages) {
        $found = New-Object Collections.Generic.List[string]
        function Find-Mark { param($Value, [string]$Name)
            if ($Value -is [hashtable]) { foreach ($pair in $Value.GetEnumerator()) { Find-Mark $pair.Value "$Name.$($pair.Key)" } }
            elseif ($Value -is [array]) { for ($i = 0; $i -lt $Value.Count; $i++) { Find-Mark $Value[$i] "$Name[$i]" } }
            elseif ($Value -is [string]) { $all = @([regex]::Matches($Value, "\{\w+\}") | ForEach-Object { $_.Value } | Sort-Object -Unique) -join ""; if ($all) { $found.Add("$Name$all") } }
        }
        Find-Mark $studioDisplayPanelWords[$tag] ""
        @($found | Sort-Object) -join "`n"
    }
    $different = foreach ($index in 1..($languages.Count - 1)) { Compare-Object ($marks[0] -split "`n") ($marks[$index] -split "`n") | ForEach-Object { "$($languages[$index]) $($_.InputObject)" } }
    Assert-Value "All languages fill in the same numbers" "" ($different -join ", ")

    foreach ($case in @(
        @("", "zh-CN", "zh-CN"), @("", "zh-Hans-SG", "zh-CN"), @("", "zh-TW", "zh-Hant"), @("", "zh-HK", "zh-Hant"), @("", "en-GB", "en"), @("", "sv-SE de-AT", "de"), @("", "pt-BR", "en"), @("", "fr-CA", "fr"), @("", "ja-JP zh-CN", "ja"), @("", "sv-SE zh-Hans-CN", "zh-CN"), @("en", "zh-CN", "en"), @("xx", "zh-CN", "zh-CN")
    )) { Assert-Value "Windows in $($case[1]), chosen '$($case[0])'" $case[2] (Resolve-StudioDisplayPanelLanguage -Setting $case[0] -Preferred $case[1].Split(" ")) }

    $state = New-State "pic=low hdr=lost"
    $state.hz = "120"
    $state.picture = "3840 × 2160"
    $model = Get-StudioDisplayPanelModel -State $state
    Assert-Value "The real resolution stands in the row and in the text" "3840 × 2160 现在是 3840 × 2160。" "$($model.rows[2].v) $($model.rows[2].parts[1].text)"
    $state = New-State "" "en"
    $state.hz = "120"
    Assert-Value "So does the real refresh rate" "5K120, HDR on" (Get-StudioDisplayPanelModel -State $state).line
}

function Test-Tables {
    foreach ($table in @{ Name = "panel"; Lines = $panelTable }, @{ Name = "window"; Lines = $windowTable }) {
        foreach ($line in $table.Lines.Split([char[]]"`r`n", [StringSplitOptions]::RemoveEmptyEntries)) {
            $name, $changes, $expected = $line.Split([char[]]"|", 3)
            $state = New-State $changes
            $actual = if ($table.Name -eq "panel") { Get-PanelSignature -State $state } else { Get-WindowSignature -State $state -Last @{ used = "5 分 47 秒"; rounds = if ($name.Trim() -in "failed", "ask") { 2 } else { 0 } } }
            Assert-Value "$($table.Name) $($name.Trim())" $expected.Trim() $actual
        }
    }
}

# --- a repair as it goes on

function New-Progress {
    param([object[]]$Stages, [double]$Until = 9999)

    $history = foreach ($stage in $Stages) { if ($stage[0] -gt $Until) { break }; [pscustomobject]@{ UpdatedAt = $noon.AddSeconds($stage[0]).ToString("o"); StageId = $stage[1]; Round = [int]$stage[2] } }
    [pscustomobject]@{ StartedAt = $noon.ToString("o"); LimitSeconds = 30; History = @($history) }
}

$noon = [DateTime]"2026-12-30T12:00:00"
$oneRound = @(0, "check"), @(5, "target"), @(8, "backup"), @(29, "link", 1), @(76, "wait", 1), @(90, "apply", 1), @(102, "verify", 1)
$twoRounds = @(0, "check"), @(8, "target"), @(12, "backup"), @(32, "link", 1), @(83, "wait", 1), @(113, "again", 2), @(163, "wait2", 2), @(193, "undo", 2), @(216, "keys", 2), @(217, "verify", 2)
$videoOnly = @(0, "check"), @(4, "target"), @(8, "link"), @(62, "driver"), @(82, "link"), @(130, "applyOff"), @(131, "verify")
$usbLast = @(0, "check"), @(10, "link"), @(56, "keys"), @(61, "usb"), @(186, "verify")

function Test-Live {
    $run = @{ BackupWritten = $true }
    foreach ($case in @(
        # at which second, of which course: step, name, right side, sums so far, what the rows above say
        @(3, $oneRound, "", "0 check | 3 秒 |  | pic= hdr="), @(20, $oneRound, "", "0 backup | 12 秒 |  | pic= hdr="),
        @(40, $oneRound, "", "1 link | 第 1 轮 · 11 秒 | 显示设置已备份 | pic= hdr="), @(80, $oneRound, "", "2 wait | 第 1 轮 · 4 / 30 秒 | 显示设置已备份/第 1 轮，用了 47 秒 | pic=pic hdr="),
        @(95, $oneRound, "", "3 apply | 5 秒 | 显示设置已备份/第 1 轮，用了 47 秒/第 1 轮就认出来了 | pic=pic hdr="), @(105, $oneRound, "", "4 verify | 3 秒 | 显示设置已备份/第 1 轮，用了 47 秒/第 1 轮就认出来了 | pic=pic hdr="),
        @(120, $twoRounds, "", "2 again | 第 2 轮 · 7 秒 | 显示设置已备份/第 1 轮，用了 51 秒 | pic=pic hdr="), @(170, $twoRounds, "", "2 wait2 | 第 2 轮 · 7 / 30 秒 | 显示设置已备份/第 1 轮，用了 51 秒 | pic=pic hdr="),
        @(200, $twoRounds, "", "3 undo | 7 秒 | 显示设置已备份/第 1 轮，用了 51 秒 | pic=pic hdr=lost"),
        # Windows installs the display's driver in the middle: that goes back to no earlier step
        @(70, $videoOnly, "was=low noHdr=yes hdr=off", "1 driver | 8 秒 | 不到 5K60 | pic= hdr=off"), @(130.5, $videoOnly, "was=low noHdr=yes hdr=off", "3 applyOff | 0 秒 | 不到 5K60 | pic= hdr=off"), # nothing after it says that 5K60 is back
        @(70, $usbLast, "keys=off", "3 usb | 9 秒 | HDR 不可用/用了 46 秒，5K60 正常 | pic=pic hdr=lost")
    )) {
        $state = New-State "run=one $($case[2])"
        $live = Get-StudioDisplayRepairLive -State $state -Progress (New-Progress $case[1] $case[0]) -Now $noon.AddSeconds($case[0]) -Run $(if ($case[2]) { @{} } else { $run })
        $actual = "$($live.step) $($live.name) | $($live.meta) | $(@($live.sums | Where-Object { $_ }) -join '/') | pic=$($live.past.pic) hdr=$($live.past.hdr)"
        # With HDR lost from the beginning, the row of the picture is right from the beginning.
        Assert-Value "Second $($case[0]) of a repair, $($case[1].Count) stages" $(if ($case[2] -notlike "*was=low*") { $case[3] -replace "pic= ", "pic=pic " } else { $case[3] }) $actual
    }

    foreach ($course in $oneRound, $twoRounds, $videoOnly, $usbLast) {
        $percent = $far = -1.0
        $step = 0
        $back = ""
        $most = @(0.0, 0.0)
        for ($second = 0.0; $second -le $course[-1][0] + 20; $second += 0.5) {
            $live = Get-StudioDisplayRepairLive -State (New-State "run=one") -Progress (New-Progress $course $second) -Now $noon.AddSeconds($second)
            if ($live.step -ne $step) { $step = $live.step; $far = -1.0 }
            if ($live.pct -lt $percent -or $live.f -lt $far - 0.0001) { $back = "$back $second" }
            $percent = $live.pct
            $far = $live.f
            $most = [Math]::Max($most[0], $percent), [Math]::Max($most[1], $far)
        }
        Assert-Value "Neither the percentage nor the square goes back, with $($course.Count) stages" " True True" "$back $($most[0] -lt 100) $($most[1] -lt 0.97)"
    }

    $texts = foreach ($case in @("run=one", 20, $oneRound), @("run=one was=low", 40, $oneRound), @("run=one", 95, $oneRound)) {
        $live = Get-StudioDisplayRepairLive -State (New-State $case[0]) -Progress (New-Progress $case[2] $case[1]) -Now $noon.AddSeconds($case[1])
        "$($live.desc.Contains('修复会停下。')) $($live.desc.Contains('换成兼容画面。')) $(@($live.links | ForEach-Object { $_.do }) -join ' ')"
    }
    Assert-Value "Before the screen goes black, it says how to stop; without 5K60, that is the simple display mode" "True False log win:stop, False True log win:soft, False False log win:stop" ($texts -join ", ")
    Assert-Value "A repair that has not reported yet begins with the check" "0 check 2 秒" (& { $live = Get-StudioDisplayRepairLive -State (New-State "run=one") -Progress $null -Now $noon; $live = Get-StudioDisplayRepairLive -State (New-State "run=one") -Progress ([pscustomobject]@{ StartedAt = $noon.ToString("o") }) -Now $noon.AddSeconds(2); "$($live.step) $($live.name) $($live.meta)" })

    $last = Get-StudioDisplayRepairLast -State (New-State "hdr=lost last=halt") -Progress (New-Progress $twoRounds) -Run @{ BackupWritten = $true; Rounds = 2; ExitCode = 8; Reason = "Cancelled"; UpdatedAt = $noon.AddSeconds(220).ToString("o") }
    Assert-Value "What a repair does to tidy up is not where it stopped" "2 2 3 分 40 秒 12:00/12:00/12:01/12:03/12:03" "$($last.step) $($last.rounds) $($last.used) $($last.times -join '/')"
    $last = Get-StudioDisplayRepairLast -State (New-State "") -Progress (New-Progress $oneRound) -Run @{ BackupWritten = $true; Rounds = 1; ExitCode = 0; Reason = "Ready"; UpdatedAt = $noon.AddSeconds(108).ToString("o") }
    Assert-Value "A repair that worked says so in every step" "显示设置已备份/第 1 轮，用了 47 秒/第 1 轮就认出来了/HDR 已打开/全部通过" ($last.sums -join "/")
    $state = New-State "hdr=lost res=turnon"
    $state.shut = $true
    $last = Get-StudioDisplayRepairLast -State $state -Progress (New-Progress $oneRound) -Run @{ Rounds = 1; ExitCode = 3; Reason = "Hdr" }
    Assert-Value "HDR that did not switch on is not called switched on" "HDR 不可用/第 1 轮，用了 47 秒/第 1 轮就认出来了/HDR 没能打开/" ($last.sums -join "/")
}

# --- from the facts to a state

$never = [DateTime]::MinValue
$settingsNow = @{
    LitDisplays = "One"; AutoRepair = $true; BrightnessKeys = $true; ScreenshotGuard = $true; HdrOffByUser = $false; Unreadable = $false
    TroubleSince = $never; TriedReplug = $false; TriedReboot = $false; FailedRepairs = 0
}

# Facts are written as their differences from a display that works, was connected 10 minutes ago and is lit alone. c. stands
# for the connection, d. for the reading, s. for the settings, r. for the running repair and x. for the last result; a number
# with a minus sign in front of it is so many seconds ago.
function New-Facts {
    param([string]$Changes)

    $facts = @{
        Now = $noon; Samples = 2; DisplayAt = $noon.AddSeconds(-5); RoundStartedAt = $noon.AddSeconds(-600); RepairEndedAt = $never
        UnreadSince = $never; OutSince = $never; OnlyAsked = $never; KeysAskedAt = $never; SoftFailedAt = $never; Stage = "Healthy"; Action = "Complete"
        VideoWorked = $true; Accepted = ""; Permission = $true; Services = $true; ServicesFailed = $false; LidPresent = $true; Scanning = $false
        PairBefore = $false; TriesSpent = $false; Interrupted = $null; Admin = $false; Mode = @{ Width = 5120; Height = 2880; RefreshRate = 60 }; Requests = @{}; Restarting = $false
        Connection = @{ Known = $true; StudioAvailable = $true; StudioActive = $true; InternalActive = $false; ExternalOnly = $true; CanSwitch = $true; UsbPresent = $true; AvailableInternalTargetCount = 1; Signature = "one" }
        Display = @{ ModeKnown = $true; HdrKnown = $true; Current5K = $true; FiveK60Enumerated = $true; HdrSupported = $true; HdrActive = $true; HdrUnsupported = $false; BrightnessOk = $true }
        Settings = $settingsNow.Clone(); Repair = $null; Result = $null
    }
    foreach ($change in $Changes.Split([char[]]" ", [StringSplitOptions]::RemoveEmptyEntries)) {
        $key, $text = $change.Split([char[]]"=", 2)
        $value = switch -Regex ($text) {
            '^yes$' { $true; break } '^no$' { $false; break } '^null$' { $null; break } '^-\d+$' { $noon.AddSeconds([int]$text); break }
            '^\d+$' { [int]$text; break } default { $text }
        }
        switch -Regex ($key) {
            '^both$' { Set-PanelKeys $facts.Connection @{ InternalActive = $true; ExternalOnly = $false; Signature = "two" }; break }
            '^(dark|half|out)$' {
                Set-PanelKeys $facts.Connection @{ StudioActive = $false; InternalActive = $true; ExternalOnly = $false; StudioAvailable = $key -eq "dark"; UsbPresent = $key -ne "out"; Signature = $key }
                $facts.Display = $null; $facts.Stage = "NotConnected"; $facts.Action = "None"
                break
            }
            '^lost$' { Set-PanelKeys $facts.Display @{ HdrSupported = $false; HdrActive = $false; HdrUnsupported = $true }; $facts.Settings.TroubleSince = $noon.AddSeconds(-300); break }
            '^low$' { Set-PanelKeys $facts.Display @{ Current5K = $false; FiveK60Enumerated = $false; HdrSupported = $false; HdrActive = $false; HdrUnsupported = $true }; $facts.VideoWorked = $false; $facts.Settings.TroubleSince = $noon.AddSeconds(-300); break }
            '^shut$' { Set-PanelKeys $facts.Display @{ HdrActive = $false }; $facts.Settings.TroubleSince = $noon.AddSeconds(-300); break }
            '^c\.' { $facts.Connection[$key.Substring(2)] = $value; break }
            '^d\.' { $facts.Display[$key.Substring(2)] = $value; break }
            '^s\.' { $facts.Settings[$key.Substring(2)] = $value; break }
            '^m\.' { $facts.Mode[$key.Substring(2)] = $value; break }
            '^r\.' { if (-not $facts.Repair) { $facts.Repair = @{ Running = $true; Foreign = $false; Starting = $false; Launched = $false; ByUser = $false; Missing = "Hdr"; Series = $false; Ending = ""; Stuck = $false; SettlingSince = $never } }; $facts.Repair[$key.Substring(2)] = $value; break }
            '^x\.' {
                if (-not $facts.Result) { $facts.Result = @{ Reason = ""; ExitCode = 3; ByUser = $true; EndedByUser = $false; Rounds = 2; NoPanel = $false; LogPath = "a.log"; StartedAt = $noon.AddSeconds(-200); UpdatedAt = $noon.AddSeconds(-60); Step = 1 } }
                $facts.Result[$key.Substring(2)] = $value
                break
            }
            '^ask\.' { $name, $state = $text.Split(":"); $facts.Requests[$key.Substring(4)] = @{ Id = [int]$name; State = $state; Goal = ""; Reason = "" }; break }
            '^(none)$' { $facts.Connection = $facts.Display = $null; break }
            default { if (-not $facts.ContainsKey($key)) { throw "There is no $key in the facts." }; $facts[$key] = $value }
        }
    }
    $facts
}

# What is shown for some facts: the state, the key of the open text, and what is under way or has just failed.
function Get-Shown {
    param([string]$Facts, [hashtable]$Ui = (New-StudioDisplayPanelUi))

    $state = Get-StudioDisplayPanelState -Facts (New-Facts $Facts) -Ui $Ui
    $kind = Get-StudioDisplayPanelKind $state
    $need = if ($kind -in $studioDisplayPanelResults) { ":$(Get-StudioDisplayPanelNeedKey $state)" }
    "$kind$need$(if ($state.calm) { ' calm' })$(if ($state.busy) { " $($state.busy)..." })$(if ($state.miss) { " !$($state.miss)" })"
}

function Test-Facts {
    foreach ($case in @(
        # what is shown; the facts
        @("ok", ""), @("boot boot...", "none"), @("boot check...", "RoundStartedAt=-3 DisplayAt=-20"), @("ok", "RoundStartedAt=-20 DisplayAt=-5"),
        # 1. a repair
        @("run", "r.Running=yes"), @("run", "r.Running=no r.Starting=yes"), @("run", "lost r.Running=no r.Series=yes x.Reason=Hdr"), @("run", "Display=null r.Running=no r.SettlingSince=-4"), @("plain", "lost r.Running=no r.SettlingSince=-12"),
        @("multi:multi", "lost c.CanSwitch=no r.Running=no r.Series=yes"), @("unread", "lost UnreadSince=-12 r.Running=no r.Series=yes"), @("nodisplay", "out r.Running=no r.Series=yes"), @("run", "out r.Running=no r.Ending=Fallback"), @("ok find...", "Scanning=yes"), @("nodisplay find...", "out Scanning=yes"),
        # 2. still at work by itself
        @("boot check...", "lost RoundStartedAt=-20 Stage=Settling Action=Wait"), @("plain", "lost RoundStartedAt=-50 Stage=Settling Action=Wait"), @("boot check...", "shut RoundStartedAt=-100 Stage=SwitchingHdrOn Action=Act"),
        @("boot check...", "both RoundStartedAt=-10 Stage=SwitchingLayout Action=Act"), @("both only...", "both RoundStartedAt=-10 Stage=SwitchingLayout Action=Act OnlyAsked=-3"), @("dark only...", "dark OnlyAsked=-3 RoundStartedAt=-3 Stage=SwitchingLayout"),
        @("boot check...", "both low c.CanSwitch=no RoundStartedAt=-20 Stage=SeveralDisplays Action=Wait"), @("multi:multi", "both low c.CanSwitch=no RoundStartedAt=-31 Stage=SeveralDisplays Action=Wait"), @("ok", "both c.CanSwitch=no RoundStartedAt=-20 Stage=SeveralDisplays Action=Wait"),
        @("plain", "lost RoundStartedAt=-40 RepairEndedAt=-20 Stage=Checking Action=Check"), @("unread", "RoundStartedAt=-20 UnreadSince=-11 Stage=Checking d.ModeKnown=no"),
        # 3. not lit
        @("dark", "dark"), @("nopic", "half"), @("nodisplay", "out"), @("dark !only", "dark Stage=LayoutSwitchFailed Action=Stop"), @("unread", "half c.UsbPresent=null UnreadSince=-15"),
        @("nopic !nopic", "half s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8"), @("nopic", "half s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8 x.ByUser=no"), @("dark", "dark s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8"), @("nodisplay", "out s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8"), @("nopic !soft", "half SoftFailedAt=-5"),
        # 4. no answer
        @("unread", "UnreadSince=-10 d.HdrKnown=no"), @("boot boot...", "UnreadSince=-9 d.HdrKnown=no"), @("unread", "c.Known=no UnreadSince=-30"),
        # 5. another display is in the way
        @("multi:multi", "lost c.CanSwitch=no"), @("low", "low c.CanSwitch=no"), @("turnon:turnon", "shut both c.CanSwitch=no"), @("ok", "c.CanSwitch=no"), @("plain calm", "lost c.CanSwitch=no Accepted=Hdr"), @("multi:multi", "lost c.CanSwitch=no x.Reason=Hdr"),
        # 6 and 7. something is missing
        @("low", "low"), @("plain", "lost"), @("turnon:turnon", "shut Stage=HdrSwitchFailed Action=Stop"), @("turnon:turnon", "shut s.AutoRepair=no Stage=RepairOff Action=None"),
        # 8. the services
        @("stopped", "Services=no ServicesFailed=yes"), @("ok", "Services=no"), @("ok", "both s.LitDisplays=Both Services=no ServicesFailed=yes"), @("stopped keys...", "Services=no KeysAskedAt=-4"), @("stopped !keys", "Services=no KeysAskedAt=-11"), @("ok", "s.BrightnessKeys=no Services=no ServicesFailed=yes"),
        # 9. both lit
        @("both", "both s.LitDisplays="), @("ok", "both s.LitDisplays=Both"), @("ok", "both"), @("both !only", "both Stage=LayoutSwitchFailed Action=Stop"), @("ok", "both s.LitDisplays= s.BrightnessKeys=no"), @("ok", "both s.LitDisplays= c.CanSwitch=no"),
        # 10. the user puts up with it
        @("plain calm", "lost Accepted=Hdr"), @("low calm", "low Accepted=Video"), @("low calm", "low Accepted=Fallback"), @("low calm", "d.Current5K=no Accepted=Mode"), @("low", "d.Current5K=no"), @("ok calm", "Accepted=Hdr"),
        # 11. no backlight
        @("nolum", "shut s.HdrOffByUser=yes d.BrightnessOk=no"), @("ok", "d.BrightnessOk=no"), @("ok", "shut s.HdrOffByUser=yes"), @("ok", "shut s.HdrOffByUser=yes d.BrightnessOk=null")
    )) { Assert-Value "Facts: $(if ($case[1]) { $case[1] } else { 'all is well' })" $case[0] (Get-Shown $case[1]) }

    # The results of a repair, before and after what has been tried.
    foreach ($case in @(
        @("failed:failed", "lost x.Reason=Hdr"), @("replug:replug", "lost x.Reason=Hdr x.Rounds=0"), @("failed:failed", "lost x.Reason=Hdr x.NoPanel=yes c.AvailableInternalTargetCount=0"), @("plain", "lost x.Reason=Hdr x.NoPanel=yes"), @("failed:failed", "lost x.Reason=Hdr x.NoPanel=yes LidPresent=no"),
        @("turnon:turnon", "shut x.Reason=Hdr"), @("no5k:no5k", "low x.Reason=Video x.ExitCode=2"), @("broken:broken", "lost x.Reason=Error x.ExitCode=1"), @("broken:broken", "lost x.Reason=Stopped x.ExitCode=1"), @("broken:broken", "lost x.Reason=RestoreIncomplete x.ExitCode=8 x.EndedByUser=yes"),
        @("plain", "lost x.Reason=Cancelled x.ExitCode=8 x.EndedByUser=yes"), @("plain", "lost x.Reason=Hdr x.EndedByUser=yes"), @("plain", "lost x.Reason=ProbeUnreadable x.ExitCode=8"), @("plain", "lost x.Reason=Hdr x.UpdatedAt=-400"),
        @("bothAgain:bothAgain", "both lost s.LitDisplays=Both x.Reason=LayoutChanged x.ExitCode=4"), @("plain", "both lost x.Reason=LayoutChanged x.ExitCode=8 x.ByUser=no"), @("broken:broken", "lost x.Reason=LayoutChanged x.ExitCode=8"),
        @("replug:replugUsb", "lost d.BrightnessOk=no x.Reason=RestartRequired"), @("reboot:reboot", "lost d.BrightnessOk=no x.Reason=RestartRequired s.TriedReplug=yes"), @("replug:replug", "lost x.Reason=Hdr x.Rounds=0 s.TriedReboot=yes"), @("reboot:reboot2", "lost x.Reason=Hdr x.Rounds=0 s.TriedReplug=yes"),
        @("failed:failed2", "lost x.Reason=Hdr x.Rounds=0 s.TriedReplug=yes s.TriedReboot=yes"), @("ok", "d.BrightnessOk=no x.Reason=RestartRequired x.ExitCode=5 s.TroubleSince=-300"), @("nolum", "shut s.HdrOffByUser=yes d.BrightnessOk=no x.Reason=Brightness x.ExitCode=5"),
        @("failed:failed", "lost x.Reason=Hdr s.FailedRepairs=1"), @("replug:replug3", "lost x.Reason=Hdr s.FailedRepairs=2"), @("reboot:reboot2", "lost x.Reason=Hdr s.FailedRepairs=2 s.TriedReplug=yes"), @("failed:failed2", "lost x.Reason=Hdr s.FailedRepairs=2 s.TriedReplug=yes s.TriedReboot=yes"),
        @("replug:replug3", "low x.Reason=Video x.ExitCode=2 s.FailedRepairs=3"), @("failed:failed3", "low x.Reason=Video x.ExitCode=2 s.FailedRepairs=3 s.TriedReplug=yes s.TriedReboot=yes"), @("failed:failedLum", "shut s.HdrOffByUser=yes d.BrightnessOk=no x.Reason=RestartRequired s.TriedReplug=yes s.TriedReboot=yes"),
        @("limit:limit", "lost Stage=RepairLimit Action=Stop"), @("broken:brokenBoot !boot", "lost Stage=InterruptedRepair Action=Stop Interrupted=-100"), @("plain calm", "lost Accepted=Hdr x.Reason=Hdr"),
        @("nodisplay", "out x.Reason=Unplugged x.ExitCode=8 s.TroubleSince=-300")
    )) { Assert-Value "Result: $($case[1])" $case[0] (Get-Shown $case[1]) }

    $texts = foreach ($facts in "out x.Reason=Unplugged x.ExitCode=8 s.TroubleSince=-300", "out x.Reason=Unplugged x.ExitCode=8 s.TroubleSince=-300 PairBefore=yes s.LitDisplays=Both", "out x.Reason=Unplugged x.ExitCode=8 s.TroubleSince=-300 TriesSpent=yes") {
        Get-StudioDisplayPanelNeedKey (Get-StudioDisplayPanelState -Facts (New-Facts $facts) -Ui (New-StudioDisplayPanelUi))
    }
    Assert-Value "Unplugged during a repair: it goes on by itself only where that is true" "cut cut2 cut2" ($texts -join " ")

    # A repair with the lid closed has left out one way. Nobody is asked to open it, it is only mentioned, and only there.
    $tips = foreach ($tag in "zh-CN", "en") {
        $tip = (Get-PanelWords @{ lang = $tag }).body.lidTip
        foreach ($facts in "lost x.Reason=Hdr x.NoPanel=yes c.AvailableInternalTargetCount=0", "lost x.Reason=Hdr", "lost x.Reason=Hdr x.NoPanel=yes c.AvailableInternalTargetCount=0 s.FailedRepairs=2", "lost x.Reason=Hdr x.NoPanel=yes c.AvailableInternalTargetCount=0 LidPresent=no") {
            $state = Get-StudioDisplayPanelState -Facts (New-Facts $facts) -Ui (New-StudioDisplayPanelUi)
            $state.lang = $tag
            "$((Get-StudioDisplayPanelModel -State $state).say.Contains($tip))/$((Get-StudioDisplayRepairWindowModel -State $state).say.Contains($tip))"
        }
    }
    Assert-Value "The lid is only mentioned after a repair that has missed it" "True/True False/False False/False False/False True/True False/False False/False False/False" ($tips -join " ")

    # 5K at a lower rate is not told as "5K60 is gone, this is 5120 × 2880", which would contradict itself.
    $pictures = foreach ($mode in "m.RefreshRate=30", "m.Width=2560 m.Height=1440", "m.RefreshRate=60") {
        (Get-StudioDisplayPanelModel -State (Get-StudioDisplayPanelState -Facts (New-Facts "low d.Current5K=yes $mode") -Ui (New-StudioDisplayPanelUi))).rows[2].v
    }
    Assert-Value "A picture in 5K that is too slow is told with its refresh rate" "5120 × 2880 · 30 Hz, 2560 × 1440, 5120 × 2880" ($pictures -join ", ")

    # The usual fault: Windows still shows the desktop in 5K, but offers no 5K60. Nothing may say "5K60 is gone, the picture
    # is 5120 × 2880".
    $texts = @{ word = "需要修复"; title = "Windows 里选不到 5K60"; text = "桌面看着还是 5K，但游戏只能选低分辨率。" }
    $told = foreach ($facts in "low d.Current5K=yes", "low d.Current5K=yes s.HdrOffByUser=yes", "low d.Current5K=yes x.Reason=Video x.ExitCode=2", "low d.Current5K=yes Accepted=Video", "low", "low d.Current5K=yes m.RefreshRate=30") {
        $state = Get-StudioDisplayPanelState -Facts (New-Facts $facts) -Ui (New-StudioDisplayPanelUi)
        $said = (Get-StudioDisplayPanelModel -State $state).say
        $window = (Get-StudioDisplayRepairWindowModel -State $state).say
        "$(@(foreach ($name in 'word', 'title', 'text') { if ($said.Contains($texts[$name])) { $name } }) -join '+') $($said.Contains('现在是 5120')) $($window.Contains($texts.text)) $((Get-StudioDisplayPanelNoticeText -Key no5k -State $state).Text.Contains($texts.text))"
    }
    Assert-Value "5K without 5K60 to choose is told as that" "word+title+text False True True, word+title+text False True True, text False True True,  False True True,  True False False,  True False False" ($told -join ", ")

    # With 5K60 gone as well, nothing may say that 5K60 works.
    $said = foreach ($facts in "low x.Reason=Hdr", "low x.Reason=Hdr x.Rounds=0", "low shut x.Reason=Hdr d.HdrSupported=yes") {
        $facts = New-Facts $facts
        $facts.Display.Current5K = $facts.Display.FiveK60Enumerated = $false
        $model = Get-StudioDisplayPanelModel -State (Get-StudioDisplayPanelState -Facts $facts -Ui (New-StudioDisplayPanelUi))
        "$($model.say.Contains('5K60 照常')) $($model.rows[2].parts.Count -gt 0)"
    }
    Assert-Value "A result without 5K60 belongs to the picture and does not say that 5K60 works" "False True, False True, False True" ($said -join ", ")

    # How the steps are told depends on what was missing when the repair began, also when it is over.
    $told = foreach ($case in @("low x.Reason=Video x.ExitCode=2 x.Missing=Video", $videoOnly), @("low x.Reason=Video x.ExitCode=2", $videoOnly), @("x.Reason=Ready x.ExitCode=0 x.Missing=Video x.HadHdr=yes", $videoOnly), @("lost x.Reason=Hdr", $oneRound)) {
        $facts = New-Facts $case[0]
        $facts.Result.Progress = New-Progress $case[1]
        $last = Get-StudioDisplayRepairLast -State (Get-StudioDisplayPanelState -Facts $facts -Ui (New-StudioDisplayPanelUi)) -Progress $facts.Result.Progress -Run @{ ExitCode = $facts.Result.ExitCode; Reason = $facts.Result.Reason }
        "$($last.sums[0]) / $($last.sums[1])"
    }
    Assert-Value "After a repair of 5K60 the steps do not say that 5K60 was fine all the time" "5K60 和 HDR 都没有 / ; 5K60 和 HDR 都没有 / ; 不到 5K60 / 用了 2 分 2 秒，5K60 已恢复; HDR 不可用 / 第 1 轮，用了 47 秒" ($told -join "; ")
}

# What the interface remembers while the facts change.
function Test-Memory {
    # Every step is either facts or, with a colon in front, a click.
    function Invoke-Course {
        param([string[]]$Steps, [string]$Also)

        $ui = New-StudioDisplayPanelUi
        $facts = $state = $null
        foreach ($step in $Steps) {
            if ($step -and $step[0] -eq ":") { Set-PanelKeys $ui (Step-StudioDisplayPanelUi -State $state -Do $step.Substring(1)) } else { $facts = New-Facts $step }
            $state = Get-StudioDisplayPanelState -Facts $facts -Ui $ui
        }
        $kind = Get-StudioDisplayPanelKind $state
        $need = if ($kind -in $studioDisplayPanelResults) { ":$(Get-StudioDisplayPanelNeedKey $state)" }
        $more = foreach ($key in $Also.Split(" ")) { if ($key) { "$key=$(if ($state[$key] -is [bool]) { if ($state[$key]) { 'yes' } else { 'no' } } else { $state[$key] })" } }
        (@("$kind$need", $state.busy, $state.miss) + $more | Where-Object { $_ }) -join " "
    }
    $replug = "lost x.Reason=Hdr x.Rounds=0"
    foreach ($case in @(
        @("Nothing flickers while Windows reports a change piece by piece", "ok", @("", "lost Samples=1")),
        @("Nor when it does not answer for a few seconds", "plain", @("lost", "UnreadSince=-5 d.ModeKnown=no")),
        @("Nor before the backlight has been read", "nolum", @("shut s.HdrOffByUser=yes d.BrightnessOk=no", "shut s.HdrOffByUser=yes d.BrightnessOk=null")),
        @("A repair that has ended is not over before something is read", "boot check", @("r.Running=yes", "Display=null")),
        @("Pulled out as asked: first wait, then plug in", "nodisplay gone=no res=replug", @($replug, "out OutSince=-1"), "gone res"),
        @("After three seconds", "nodisplay gone=yes res=replug", @($replug, "out OutSince=-1", "out OutSince=-4"), "gone res"),
        @("Back too soon", "replug:quick quick", @($replug, "out OutSince=-1", $replug)),
        @("Back in time", "reboot:reboot2", @($replug, "out OutSince=-4", "$replug s.TriedReplug=yes")),
        @("The question about a repair goes when the cable comes out", "nodisplay ask= at=panel", @("lost", ":ask:repair", "out"), "ask at"),
        @("The one about leaving stays", "nodisplay ask=quit", @("lost", ":ask:quit", "out"), "ask"),
        @("The one about stopping goes with the repair", "plain ask=", @("lost r.Running=yes", ":win:stop", "lost"), "ask"),
        @("The one about restarting goes when a restart no longer helps", "ok ask=", @("$replug s.TriedReplug=yes", ":ask:reboot", ""), "ask"),
        @("A repair by the user opens the window", "run win=yes panel=no", @("lost", ":ask:repair", ":repair:go", "lost r.Running=no r.Starting=yes r.Launched=yes r.ByUser=yes"), "win panel"),
        @("So does one that is at work before the tray looks", "run win=yes panel=no", @("lost", ":ask:repair", ":repair:go", "lost r.Running=yes r.Launched=yes r.ByUser=yes"), "win panel"),
        @("One that was started outside the tray does not", "run win=no panel=yes", @("lost", ":panel:open", "lost r.Running=yes r.ByUser=yes"), "win panel"),
        @("An automatic one does not", "run win=no panel=no", @("lost", "lost r.Running=yes"), "win panel"),
        @("Windows was told no", "plain uac ask=repair uac=", @("lost", ":ask:repair", ":repair:go", "lost ask.Repair=1:Refused"), "ask uac"),
        @("The repair's script is missing", "plain gone ask=repair", @("lost", ":ask:repair", ":repair:go", "lost ask.Repair=1:Missing"), "ask"),
        @("Put away, that is forgotten", "plain ask=", @("lost", ":ask:repair", "lost ask.Repair=1:Refused", ":ask:no", "lost ask.Repair=1:Refused"), "ask"),
        @("HDR did not switch", "ok hdr", @("", ":hdr", "ask.Hdr=1:Running", "ask.Hdr=1:Failed")),
        @("While it switches", "ok hdr", @("", ":hdr", "ask.Hdr=1:Running")),
        @("The backlight could still not be read", "nolum lum", @("shut s.HdrOffByUser=yes d.BrightnessOk=no", ":lum:again", "shut s.HdrOffByUser=yes d.BrightnessOk=no ask.Lum=1:Failed")),
        @("Looked for and not found", "nodisplay find", @("out", ":find", "out Scanning=yes ask.Scan=1:Running", "out ask.Scan=1:Done")),
        @("Looked for, and it was there all along", "ok found", @("", ":find", "Scanning=yes ask.Scan=1:Running", "ask.Scan=1:Done")),
        @("While Windows asks about the search, the panel stays open and says so", "nodisplay find panel=yes uac=find", @("out", ":panel:open", ":find", "out ask.Scan=1:Running"), "panel uac"),
        @("Windows was told yes: the search is under way", "nodisplay find panel=yes uac=", @("out", ":panel:open", ":find", "out Scanning=yes ask.Scan=1:Running"), "panel uac"),
        @("Windows was told no: nobody has looked, so nothing is said about it", "nodisplay uac=", @("out", ":panel:open", ":find", "out ask.Scan=1:Running", "out ask.Scan=1:Refused"), "uac"),
        @("The same on a tray that needs no permission", "nodisplay find uac=", @("out Admin=yes", ":panel:open", ":find", "out Admin=yes ask.Scan=1:Running"), "uac"),
        @("Escape takes back only the question of Windows", "nodisplay find panel=yes uac= ask=", @("out", ":panel:open", ":find", "out ask.Scan=1:Running", ":esc"), "panel uac ask"),
        @("The simple picture has come instead of the repair: its window closes", "low calm=yes pic=soft win=no", @("low r.Running=yes", ":win:open", "low r.Running=yes r.Ending=Fallback", "low Accepted=Fallback"), "calm pic win"),
        @("5K60 is there again a moment after a repair that has ended without it", "ok res=", @("low x.Reason=Video x.ExitCode=2", "x.Reason=Video x.ExitCode=2 s.TroubleSince=-300"), "res"),
        @("Once the user looks for it, the broken repair is no longer the matter", "nopic find", @("half s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8", ":find", "half s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8 Scanning=yes ask.Scan=1:Running", "half s.TroubleSince=-300 x.Reason=LayoutChanged x.ExitCode=8 ask.Scan=1:Failed")),
        @("Leaving after the repair is off when the cable comes out", "nodisplay leave=no", @("lost r.Running=yes", ":quit:later", "out"), "leave"),
        @("With another display in the way, a click on repair only looks again", "multi:multi ask=", @("lost c.CanSwitch=no", ":ask:repair", "lost c.CanSwitch=no"), "ask"),
        @("When the picture changes by itself, an open row folds", "plain row=", @("", ":row:pc", "lost"), "row"),
        @("Nothing else folds it", "ok row=pc", @("", ":row:pc", ""), "row")
    )) { Assert-Value $case[0] $case[1] (Invoke-Course -Steps $case[2] -Also "$($case[3])") }
}

# A second click must not get in the way of the first one while Windows asks for its permission.
function Test-Waiting {
    $waits = foreach ($changes in "hdr=lost ask=repair", "hdr=lost ask=repair uac=repair", "hdr=lost ask=repair busy=find", "ask=repair busy=find", "ask=quit busy=find", "hdr=lost ask=repair at=win win=yes panel=no", "hdr=lost ask=repair at=win win=yes panel=no uac=repair") {
        $state = New-State $changes
        "$([bool]$(if ($state.win) { (Get-StudioDisplayRepairWindowModel -State $state).primary.wait } else { (Get-StudioDisplayPanelModel -State $state).ask.yes.wait }))"
    }
    Assert-Value "Neither the repair nor the search can be asked for twice, nor one of them during the other" "False True True True False False True" ($waits -join " ")
    $waits = foreach ($changes in "perm=no row=pc", "perm=no row=pc uac=auto") {
        $acts = ((Get-StudioDisplayPanelModel -State (New-State $changes)).rows | Where-Object { $_.id -eq "pc" }).parts | Where-Object { $_.kind -eq "acts" }
        "$([bool]($acts.items | Where-Object { $_.do -eq 'auto:allow' }).wait)"
    }
    Assert-Value "Nor can the permission" "False True" ($waits -join " ")
}

# Where the last repair has stopped is where the window draws its line. The simple picture is no end of a repair.
function Test-Stopped {
    $stops = foreach ($case in @("hdr=lost last=halt", 1), @("hdr=lost last=halt", 3), @("hdr=lost last=one res=broken", 2), @("cable=out hdr=lost last=one res=cut", 1), @("pic=soft last=halt", 2)) {
        $model = Get-StudioDisplayRepairWindowModel -State (New-State $case[0]) -Last @{ step = $case[1]; used = "1"; rounds = 1 }
        "$($model.step) $($model.name)"
    }
    Assert-Value "The window stands at the step where the repair has stopped" "1 halt, 3 halt, 2 broken, 1 cut, 1 soft" ($stops -join ", ")
}

# --- rules that hold wherever a click leads to

function Get-Clicks {
    param([hashtable]$State)

    if ($State.uac) { return "uac:yes", "uac:no" }
    "icon", "icon:menu"
    if ($State.menu) { foreach ($page in Get-StudioDisplayPanelMenuModel -State $State) { foreach ($item in $page) { if ($item -and $item -isnot [string] -and -not $item.off) { $item.do } } } }
    if ($State.panel) {
        $model = Get-StudioDisplayPanelModel -State $State
        foreach ($row in $model.rows) {
            if ($row.can) { "row:$($row.id)" }
            foreach ($part in $row.parts) { if ($part.kind -eq "pick") { $part.picks.do }; if ($part.kind -eq "switch" -and -not $part.wait) { $part.do }; if ($part.kind -eq "acts") { foreach ($item in $part.items) { if (-not $item.wait) { $item.do } } } }
        }
        if ($model.bright.act -and -not $model.bright.act.wait) { $model.bright.act.do }
        if ($model.ask) { $model.ask.yes.do; $model.ask.no.do } else { foreach ($link in $model.links) { $link.do } }
    }
    if ($State.win) { $model = Get-StudioDisplayRepairWindowModel -State $State; "win:close"; foreach ($item in @($model.links) + $model.primary + $model.second) { if ($item) { $item.do } } }
    if ($State.panel -or $State.menu -or $State.win -or $State.ext) { "esc" }
    if ($State.panel -or $State.menu) { "away" }
}

function Test-Clicks {
    $random = New-Object Random 7
    $states = foreach ($table in $panelTable, $windowTable) { foreach ($line in $table.Split([char[]]"`r`n", [StringSplitOptions]::RemoveEmptyEntries)) { $line.Split([char[]]"|", 3)[1] } }
    $broken = @{}
    $clicks = 0
    foreach ($changes in $states | Sort-Object -Unique) {
        $state = New-State $changes
        if ($state.at -eq "win") { $state.win = $true; $state.panel = $false }
        for ($step = 0; $step -lt 7; $step++) {
            $all = @(Get-Clicks $state)
            $kind = Get-StudioDisplayPanelKind $state
            $here = "$changes, step $step"

            $away = $state
            for ($count = 0; ($away.panel -or $away.menu -or $away.win -or $away.uac -or $away.ext) -and $count -lt 9; $count++) { $next = $away.Clone(); Set-PanelKeys $next (Step-StudioDisplayPanelUi -State $away -Do "esc"); $away = $next }
            if ($count -gt 5) { $broken["Escape closes everything within five presses"] = $here }
            if ($state.ask -and "ask:no" -notin $all -and ($state.panel -or $state.win) -and -not $state.uac) { $broken["Every question can be answered with no"] = $here }

            $open = $state.Clone()
            Set-PanelKeys $open @{ panel = $true; menu = 0; row = ""; ask = ""; at = "panel"; uac = "" }
            $offered = @(Get-Clicks $open)
            if ((Get-StudioDisplayPanelTone $open) -in "act", "fail" -and -not $open.run) {
                if ("accept" -notin $offered) { $broken["What asks for the user can be put off"] = $here }
                if (-not ($offered | Where-Object { $_ -in "ask:repair", "ask:reboot" -or ($open.cable -ne "in" -and $_ -eq "find") })) { $broken["It can also be repaired"] = $here }
            }
            if ($open.stuck -and "ask:stop" -notin $offered) { $broken["A repair that is stuck can be ended"] = $here }
            if ($kind -in "replug", "reboot" -and $kind -in $state.tried) { $broken["Nobody is asked to do a thing twice"] = $here }
            foreach ($do in "auto", "guard") {
                if ($do -notin $all) { continue }
                $next = $state.Clone(); Set-PanelKeys $next (Step-StudioDisplayPanelUi -State $state -Do $do); $next[$do] = -not $state[$do]
                if ($do -notin (Get-Clicks $next) -and "auto:allow" -notin (Get-Clicks $next)) { $broken["A switch can be put back in the same place"] = $here }
            }
            $do = $all[$random.Next($all.Count)]
            $next = $state.Clone()
            Set-PanelKeys $next (Step-StudioDisplayPanelUi -State $state -Do $do)
            $state = $next
            $clicks++
        }
    }
    foreach ($rule in "Escape closes everything within five presses", "Every question can be answered with no", "What asks for the user can be put off", "It can also be repaired", "A repair that is stuck can be ended", "Nobody is asked to do a thing twice", "A switch can be put back in the same place") { Assert-Value $rule "" $broken[$rule] }
    Assert-Value "Enough was clicked" $true ($clicks -ge 400)
}

# --- the rest

function Test-Rest {
    $long = foreach ($tag in $languages) { foreach ($line in $panelTable.Split([char[]]"`r`n", [StringSplitOptions]::RemoveEmptyEntries)) { $text = Get-StudioDisplayPanelTooltip -State (New-State $line.Split([char[]]"|", 3)[1] $tag); if ($text.Length -gt 63 -or $text.EndsWith("…") -or $text -notlike "Studio Display`n?*") { "$tag $text" } } }
    Assert-Value "Every tooltip fits into the 63 characters of Windows" "" ($long -join ", ")

    $notices = foreach ($case in @(
        @("AutoStart", "run=one"), @("Result", "last=one"), @("Result", "last=one hdr=off noHdr=yes"), @("Result", "last=dim lum=no"), @("Result", "hdr=lost res=failed"), @("Result", "hdr=lost res=failed pic=low"), @("Result", "hdr=lost pic=low res=no5k"),
        @("Result", "hdr=lost res=replug"), @("Result", "hdr=lost res=limit"), @("Result", "hdr=lost last=halt"), @("Result", "cable=half miss=nopic"), @("Result", "hdr=off noHdr=yes lum=no last=dim"), @("Result", "hdr=lost res=bothAgain both=yes"), @("Back", ""), @("Back", "hdr=off noHdr=yes"), @("Stuck", "run=one stuck=yes"), @("Soft", "pic=soft"), @("SoftBad", "cable=half"), @("First", "")
    )) { Get-StudioDisplayPanelNotice -Happened $case[0] -State (New-State $case[1]) }
    Assert-Value "The notices" "auto done doneOff noLum failed no5k no5k replug limit halt gone noLumOff broken back backOff stuck soft softBad first" ($notices -join " ")
    $ends = foreach ($case in @(
        # Whoever has ended a repair hears that nothing follows, whatever is missing, but not while nobody knows how things are.
        @("Ended", "hdr=lost last=halt"), @("Ended", "hdr=lost pic=low last=halt"), @("Ended", "last=halt"), @("Ended", "cable=half last=halt"), @("Ended", "cable=out last=halt"), @("Ended", "hdr=lost res=broken last=one"), @("Ended", "busy=boot"), @("Ended", "run=one"),
        # The picture has not come back after a repair that the tray has started.
        @("Result", "cable=half")
    )) { "$(Get-StudioDisplayPanelNotice -Happened $case[0] -State (New-State $case[1]))-" }
    Assert-Value "How a repair has ended is told in every case" "halt- halt- halt- halt- halt- broken- - - gone-" ($ends -join " ")
    # When everything comes back by itself, the backlight has not been read yet.
    $claims = foreach ($tag in $languages) { $text = Get-StudioDisplayPanelNoticeText -Key back -State (New-State "" $tag); foreach ($word in "亮度", "brightness", "Helligkeit", "brillo", "luminosité", "明るさ", "밝기") { if ("$($text.Title) $($text.Text)" -match $word) { "$tag $word" } } }
    Assert-Value "The notice that everything is back claims nothing about the brightness" "" ($claims -join ", ")
    # What is to be done by itself is only said where the tray really does it.
    $promises = foreach ($changes in "hdr=lost last=one res=replug", "hdr=lost last=one res=replug auto=no", "calm=yes hdr=lost last=one res=replug", "hdr=off last=one lum=no noHdr=yes res=replug", "hdr=lost last=one pic=low noHdr=yes res=replug") {
        $state = New-State $changes
        $words = Get-PanelWords $state
        "$((Get-PanelNeed $words 'replug' (Test-PanelRepairsItself $state))[2][1].Contains($words.need.replug[3]))"
    }
    Assert-Value "A repair by itself is only promised where one follows" "True False False False True" ($promises -join " ")
    $clicks = foreach ($tag in $languages) { foreach ($pair in $studioDisplayPanelWords[$tag].note.GetEnumerator()) { $key = $pair.Key; (Get-StudioDisplayPanelNoticeText -Key $key -State (New-State "" $tag) -Click $false).Text } }
    Assert-Value "A notice that cannot be clicked does not ask for a click" "" (@($clicks | Where-Object { $_ -match "点这里|點這裡|クリック|클릭|click|klick|cliqu|\bclic\b" }) -join ", ")
    $missing = foreach ($tag in $languages) { foreach ($key in $notices) { $text = Get-StudioDisplayPanelNoticeText -Key $key -State (New-State "" $tag); if (-not $text.Title -or -not $text.Text) { "$tag $key" } } }
    Assert-Value "Each of them has a text" "" ($missing -join ", ")

    # Every state in every language: a text with a wrong placeholder would end the panel.
    $rough = New-Object Collections.Generic.List[string]
    $silent = foreach ($tag in $languages) {
        foreach ($table in $panelTable, $windowTable) {
            $lines = $table.Split([char[]]"`r`n", [StringSplitOptions]::RemoveEmptyEntries)
            foreach ($line in @($lines) + @($lines | Where-Object { $_ -match "pic=low" } | ForEach-Object { $_ -replace "pic=low", "pic=low unlisted=yes" })) {
                $state = New-State $line.Split([char[]]"|", 3)[1] $tag
                $said = if ($table -eq $panelTable) { (Get-StudioDisplayPanelModel -State $state).say } else { (Get-StudioDisplayRepairWindowModel -State $state -Last @{ used = "1"; rounds = 2 }).say }
                if (-not $said -or $said -match "\{\w*\}") { "$tag $($line.Split('|')[0].Trim())" }
                if ($said -match "[？！。?!.:：]\s?[，。.,:：]|[，,]\s?[，,]|\s{2}") { $rough.Add("$tag $($line.Split('|')[0].Trim()) '$($matches[0])'") }
            }
        }
    }
    Assert-Value "Every state can be said in every language" "" ($silent -join ", ")
    Assert-Value "No sentence is said with two marks or two spaces in a row" "" ($rough -join ", ")
    $sentences = foreach ($tag in "zh-CN", "en", "ko", "fr") { (Get-StudioDisplayPanelHintModel -State (New-State "" $tag) -To 65).say }
    Assert-Value "Each language has its own comma and its own sign for per cent" "外屏，65%; External, 65%; 외부 모니터, 65%; Externe, 65$([char]0xA0)%" ($sentences -join "; ")

    $hints = foreach ($to in 65, 0, -1) { $hint = Get-StudioDisplayPanelHintModel -State (New-State "") -To $to; "$($hint.say) $([int]($hint.share * 100)) $($hint.bad)" }
    Assert-Value "The hint of the brightness keys" "外屏，65% 65 False; 外屏，0% 0 False; 外屏，没有调成 0 True" ($hints -join "; ")
    $kinds = foreach ($case in @("", ""), @("hdr=off noHdr=yes", ""), @("", "back"), @("hdr=off noHdr=yes", "sdr")) { (Get-StudioDisplayPanelHintModel -State (New-State $case[0]) -To 5 -Source $case[1]).label }
    Assert-Value "It names the kind of brightness that the key has changed" "SDR 内容亮度, 背光亮度, 背光亮度, SDR 内容亮度" ($kinds -join ", ")

    $levels = @{ External = @{ Source = "sdr"; Percent = 62 }; Internal = @{ Percent = 70; Levels = 0, 35, 70, 100 } }
    Assert-Value "The slider of the built-in panel knows its steps" "0 35 70 100" "$((Get-StudioDisplayPanelModel -State (New-State 'both=yes only=both') -Levels $levels).inner.levels)"
    $texts = foreach ($changes in "", "hdr=off noHdr=yes", "both=yes only=both", "run=one") { $model = Get-StudioDisplayPanelModel -State (New-State $changes) -Levels $levels; "$($model.bright.percent)/$($model.inner.percent)" }
    Assert-Value "A value is shown only for the kind of brightness that it belongs to" "62/70 /70 62/70 /" ($texts -join " ")

    $watch = [Diagnostics.Stopwatch]::StartNew()
    $state = New-State "hdr=lost res=replug"
    foreach ($i in 1..40) { [void](Get-StudioDisplayPanelModel -State $state) }
    $panel = $watch.Elapsed.TotalMilliseconds / 40
    $watch.Restart()
    $ui = New-StudioDisplayPanelUi
    $facts = New-Facts ""
    foreach ($i in 1..40) { $state = Get-StudioDisplayPanelState -Facts $facts -Ui $ui; [void](Get-StudioDisplayPanelIconKey $state); [void](Get-StudioDisplayPanelTooltip -State $state) }
    $closed = $watch.Elapsed.TotalMilliseconds / 40
    # The limits are 15 and 3 ms. Another program can take the processor away for a while, so the test allows more.
    Assert-Value "An open panel is worked out quickly ($([Math]::Round($panel, 1)) ms), a closed one more so ($([Math]::Round($closed, 1)) ms)" "True True" "$($panel -lt 60) $($closed -lt 15)"
}

# name | state | word | colour | icon | where the line is broken | open row | text | actions | external display | built-in panel
$panelTable = @"
ok |  | ok | none | ok |  |  |  |  | +sdrNote | -lapDark
row | row=hdr | ok | none | ok |  | hdr | body.hdrOn | +hdr +guard | +sdrNote | -lapDark
lost | hdr=lost | lost | act | act | hdr:act | hdr | need.lost | *ask:repair accept | +backNote | -lapDark
low | hdr=lost pic=low | low | act | act | pic:act,hdr | pic | need.low | *ask:repair accept | +backNote | -lapDark
replug | hdr=lost last=one res=replug | replug | act | act | hdr:act | hdr | need.replug | ask:repair accept why win:open | +backNote | -lapDark
wait3 | cable=out hdr=lost last=one res=replug | nodisplay | off | off | cable | cable | body.outWait | *find | -outNote | +lapLit
back3 | cable=out gone=yes hdr=lost last=one res=replug | nodisplay | off | off | cable | cable | body.outNow | *find | -outNote | +lapLit
quick | hdr=lost last=one miss=quick res=replug | replug | act | act | hdr:act | hdr | need.quick | ask:repair accept why win:open | +backNote | -lapDark
replugUsb | hdr=lost last=one lum=no res=replug | replug | act | act | hdr:act,keys | hdr | need.replugUsb | ask:repair accept why win:open | -lumPlug | -lapDark
reboot | hdr=lost last=one lum=no res=reboot tried=replug | reboot | act | act | hdr:act,keys | hdr | need.reboot | *ask:reboot accept win:open | -lumBoot | -lapDark
reboot2 | hdr=lost last=one res=reboot tried=replug | reboot | act | act | hdr:act | hdr | need.reboot2 | *ask:reboot accept win:open | +backNote | -lapDark
replug3 | hdr=lost last=one res=replug tried=repair | replug | act | act | hdr:act | hdr | need.replug3 | ask:repair accept why win:open | +backNote | -lapDark
failed | hdr=lost last=one res=failed tried=repair | failed | fail | fail | hdr:fail | hdr | need.failed | *ask:repair accept win:open | +backNote | -lapDark
failed2 | hdr=lost last=one res=failed tried=reboot,replug | failed | fail | fail | hdr:fail | hdr | need.failed2 | *accept ask:repair win:open | +backNote | -lapDark
failed3 | hdr=lost last=one pic=low res=failed tried=reboot,replug | failed | fail | fail | pic:fail,hdr | pic | need.failed3 | *accept ask:repair win:open | +backNote | -lapDark
failedLum | hdr=off last=one lum=no noHdr=yes res=failed tried=reboot,replug | failed | fail | fail | keys:fail | keys | need.failedLum | *accept ask:repair win:open | -lumNote lum:again | -lapDark
no5k | hdr=lost last=one pic=low res=no5k tried=repair | no5k | fail | fail | pic:fail,hdr | pic | need.no5k | *ask:repair accept win:open | +backNote | -lapDark
turnon | hdr=lost last=one res=turnon tried=repair | turnon | act | act | hdr:act | hdr | need.turnon | *settings accept ask:repair win:open | +backNote | -lapDark
limit | hdr=lost last=one res=limit tried=repair | limit | fail | fail | hdr:fail | hdr | need.limit | *ask:repair accept win:open | +backNote | -lapDark
broken | hdr=lost last=one res=broken tried=repair | broken | fail | fail | hdr:fail | hdr | need.broken | *ask:repair accept win:open | +backNote | -lapDark
brokenBoot | auto=no hdr=lost last=one miss=boot res=broken | broken | fail | fail | hdr:fail | hdr | need.brokenBoot | *ask:repair accept win:open | +backNote | -lapDark
gone | cable=half hdr=lost last=one miss=nopic tried=repair | gone | fail | fail | cable:fail | cable | need.gone | *find accept | -halfNote | +lapLit
multi | hdr=lost last=one res=multi | multi | act | act | hdr:act | hdr | need.multi | *ask:repair accept settings win:open | +backNote | -lapDark
stuck | hdr=lost run=one stuck=yes | stuck | act | act | pic:act | pic | need.stuck | *ask:stop | -runNote | -
ending | ending=stop hdr=lost run=one | ending | run | run | pic> | pic | need.ending |  | -endNote | -
softing | ending=soft hdr=lost pic=low run=one was=low | softing | run | run | pic> | pic | need.softing |  | -endNote | -
soft | calm=yes hdr=lost pic=soft | soft | calm | calm | pic,hdr | pic | need.soft | *ask:repair | +backNote | -lapDark
softBad | cable=half calm=yes hdr=lost miss=soft pic=soft | nopic | off | off | cable | cable | need.softBad | *find | -halfNote | +lapLit
calm | calm=yes hdr=lost last=one res=replug | plain | calm | calm | hdr |  |  |  | +backNote | -lapDark
calmLow | calm=yes hdr=lost pic=low | low | calm | calm | pic,hdr |  |  |  | +backNote | -lapDark
calmLum | calm=yes hdr=off last=one lum=no noHdr=yes res=failed row=keys tried=reboot,replug | nolum | calm | calm | keys | keys | body.keysLum | +keys =step:5 -only ask:repair win:open | -lumNote lum:again | -lapDark
mode | pic=mode | mode | calm | calm | pic | pic | need.mode | *settings ask:repair | +sdrNote | -lapDark
stopped | keys=dead | stopped | calm | calm | keys | keys | body.dead | *keys:start keys:off | +sdrNote | -lapOff
keying | busy=keys keys=dead | stopped | calm | calm | keys | keys | body.starting | *keys:start~ | +sdrNote | -lapOff
keysBad | keys=dead miss=keys | stopped | calm | calm | keys | keys | body.deadAgain | *keys:start log keys:off | +sdrNote | -lapOff
keysOff | keys=off row=keys | ok | none | ok |  | keys | body.keysOff | -keys -only | +sdrNote | -lapOff
both | both=yes | both | calm | calm | keys | keys | body.both | *only:go only:both +keys | +sdrNote | +lapLit
use2 | both=yes only=both row=keys | ok | none | ok |  | keys | body.keysLap | +keys =step:5 -only | +sdrNote | +lapLit
moving | both=yes busy=only only=one | both | calm | calm | keys | keys | body.onlyNow | +only | +sdrNote | -lapLit
bothBad | both=yes miss=only only=one | both | calm | calm | keys | keys | body.bothAgain | *only:go only:both +keys | +sdrNote | +lapLit
dark | cable=dark | dark | off | off | pic | pic | body.dark | *only:go only:both | -darkNote | +lapLit
darkNow | busy=only cable=dark only=one | dark | off | off | pic | pic | body.darkNow |  | -darkNote | -lapLit
darkBad | cable=dark miss=only only=one | dark | off | off | pic | pic | body.darkAgain | *only:go only:both | -darkNote | +lapLit
hdroff | hdr=off noHdr=yes row=hdr | ok | none | ok |  | hdr | body.hdrOff | -hdr | +backNote | -lapDark
hdrbad | hdr=off miss=hdr noHdr=yes row=hdr | ok | none | ok |  | hdr | body.hdrBad | -hdr settings | +backNote | -lapDark
nolum | hdr=off lum=no noHdr=yes | nolum | calm | calm | keys |  |  |  | -lumNote lum:again | -lapDark
perm | perm=no row=pc | ok | none | ok |  | pc | body.perm | *auto:allow auto | +sdrNote | -lapDark
unread | blind=yes | unread | calm | calm | pc | pc | need.unread | *look log | -bootNote | -lapDark
other | other=yes run=one | run | run | run | pic> | pic | need.other |  | -runNote | -
out | cable=out | nodisplay | off | off | cable | cable | body.out | *find | -outNote | +lapLit
finding | busy=find cable=out | nodisplay | off | off | cable | cable | body.find | *find~ | -outNote | +lapLit
nofind | cable=out miss=find | nodisplay | off | off | cable | cable | body.miss | *find | -outNote | +lapLit
half | cable=half | nopic | off | off | cable | cable | body.half | *find | -halfNote | +lapLit
cut | cable=out hdr=lost last=one res=cut | nodisplay | off | off | cable | cable | need.cut | *find | -outNote | +lapLit
cut2 | cable=out hdr=lost last=one perm=no res=cut | nodisplay | off | off | cable | cable | need.cut2 | *find | -outNote | +lapLit
boot | busy=boot | boot | calm | calm | pc> | pc | body.boot |  | -bootNote | -
ask | ask=repair hdr=lost | lost | act | act | hdr:act | ask | ask.repair | *repair:go ask:no | +backNote | -lapDark
denied | ask=repair hdr=lost miss=uac | lost | act | act | hdr:act | ask | ask.denied | *repair:go ask:no | +backNote | -lapDark
missing | ask=repair hdr=lost miss=gone | lost | act | act | hdr:act | ask | ask.missing | *repair:go ask:no | +backNote | -lapDark
quit | ask=quit | ok | none | ok |  | ask | ask.quit | *quit:go ask:no | +sdrNote | -lapDark
stuckQuit | ask=quit hdr=lost run=one stuck=yes | stuck | act | act | pic:act | ask | ask.quitStuck | *quit:stop ask:no | -runNote | -
"@

# name | state | word | colour | step | text | whose turn | right side | buttons | links
$windowTable = @"
done | last=one | done | done | 5 | need.done |  |  | *win:close | log settings
doneOff | hdr=off last=one noHdr=yes | done | done | 5 | need.doneOff |  |  | *win:close | log settings
noLumOff | hdr=off last=dim lum=no noHdr=yes | nolum | calm | 3 | need.noLumOff | you | noLumOff | win:repair *accept | log settings
replug | hdr=lost last=one res=replug | replug | act | 2 | need.replug | list | acts0 | accept win:repair | log settings
replugUsb | hdr=lost last=one lum=no res=replug | replug | act | 2 | need.replugUsb | list | acts0 | accept win:repair | log settings
wait3 | cable=out hdr=lost last=one res=replug | replug | act | 2 | need.replug | list | hold |  | log settings
back3 | cable=out gone=yes hdr=lost last=one res=replug | replug | act | 2 | need.replug | list | acts1 |  | log settings
recheck | busy=check fresh=yes hdr=lost last=one res=replug tried=replug | replug | act | 2 | need.replug | list | acts2 | accept win:repair | log settings
reboot | hdr=lost last=one lum=no res=reboot tried=replug | reboot | act | 2 | need.reboot | you | reboot | accept *win:reboot | log settings
multi | hdr=lost last=one res=multi | multi | act | 0 | need.multi | you | multi | accept *win:repair | log settings
failed | hdr=lost last=one res=failed tried=repair | broken | fail | 2 | need.failed | you | 试了 2 轮，5 分 47 秒 | accept *win:repair | log settings
failed2 | hdr=lost last=one res=failed tried=reboot,replug | broken | fail | 2 | need.failed2 | you |  | win:repair *accept | log settings
no5k | hdr=lost last=one pic=low res=no5k tried=repair | broken | fail | 4 | need.no5k | you | low | accept *win:repair | log settings
failed3 | hdr=lost last=one pic=low res=failed tried=reboot,replug | broken | fail | 4 | need.failed3 | you |  | win:repair *accept | log settings
failedLum | hdr=off last=one lum=no noHdr=yes res=failed tried=reboot,replug | broken | fail | 3 | need.failedLum | you |  | win:repair *accept | log settings
turnon | hdr=lost last=one res=turnon tried=repair | turnon | act | 3 | need.turnon | you | turnon | accept *settings | log win:repair
limit | hdr=lost last=one res=limit tried=repair | broken | fail | 1 | need.limit | you | limit | accept *win:repair | log settings
broken | hdr=lost last=one res=broken tried=repair | broken | fail | 1 | need.broken | you | broken | accept *win:repair | log settings
brokenBoot | auto=no hdr=lost last=one miss=boot res=broken | broken | fail | 1 | need.brokenBoot | you | broken | accept *win:repair | log settings
gone | cable=half hdr=lost last=one miss=nopic tried=repair | broken | fail | 1 | need.gone | you | gone | accept *find | log
dark | cable=dark | dark | off | 1 | need.dark | you | dark | only:both *only:go | log
mode | pic=mode | low | calm | 1 | need.mode | back |  | win:repair *settings | log
stuck | hdr=lost run=one stuck=yes | stuck | act | 0 | need.stuck | you | stuck | *win:stop | log
ending | ending=stop hdr=lost run=one | ending | run | 0 | need.ending | auto | ending |  | log
softing | ending=soft hdr=lost pic=low run=one was=low | softing | run | 0 | need.softing | auto | ending |  | log
soft | calm=yes hdr=lost pic=soft | soft | calm | 1 | need.soft | back |  | *win:repair | log settings
softBad | cable=half calm=yes hdr=lost miss=soft pic=soft | nopic | off | 1 | need.softBad | you | half | win:close *find | log
halt | hdr=lost last=halt | halt | calm | 1 | need.halt | you | halt | accept *win:repair | log settings
cut | cable=out hdr=lost last=one res=cut | nodisplay | off | 1 | need.cut | you | acts1 | *win:close | log
away | cable=out last=one | nodisplay | off | 2 | need.away | you | acts1 | *win:close | log
half | cable=half | nopic | off | 2 | need.half | auto | half | *win:close | log
look | busy=check fresh=yes | boot | calm | 1 | need.look | auto |  | *win:close | log
unread | blind=yes | unread | calm | 1 | need.unread | you |  | win:close *look | log
lost2 | hdr=lost | lost | act | 2 | need.lost | you | lost | accept *win:repair | log settings
low | hdr=lost pic=low | low | act | 1 | need.low | you | low | accept *win:repair | log settings
other | other=yes run=one | run | run | 1 | need.other | auto | other |  | log
ask | ask=repair at=win hdr=lost last=one res=failed tried=repair | broken | fail | 2 | ask.repair |  | 试了 2 轮，5 分 47 秒 | ask:no *repair:go | log settings
"@

Test-Words
Test-Tables
Test-Live
Test-Facts
Test-Memory
Test-Waiting
Test-Stopped
Test-Clicks
Test-Rest

$results | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Output
$failed = @($results | Where-Object { -not $_.Ok }).Count
"$($results.Count - $failed) of $($results.Count) checks passed."
if ($failed) { exit 1 }
