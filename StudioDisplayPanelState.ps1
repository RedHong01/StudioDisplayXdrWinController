# What the panel, the menu, the repair window, the icon and the notices say. Everything here is worked out from what it is
# given: nothing asks for the time, reads the display or changes anything, and only the words come from a file.
#
# The tray collects the facts. Get-StudioDisplayPanelState turns them into a state, and the models say what to draw for
# it. Step-StudioDisplayPanelUi says what a click changes in what the interface remembers by itself (which row is open,
# which question is asked). A state is a hashtable:
#
#   cable    in, half (connected without a picture), dark (connected, not lit) or out
#   gone     the cable has been out for three seconds, long enough for Windows to notice
#   both     the built-in panel is lit next to the XDR
#   pair     so it was before the cable came out, so nothing is repaired by itself when it is back
#   only     what the user wants lit: one, both or empty (not asked yet)
#   pic      ok, low (no 5K60), soft (the simple display mode) or mode (a resolution that the user or a game chose)
#   unlisted with low: the desktop still is in 5K, but Windows does not offer 5K60 any more
#   hdr      on, off (by the user) or lost
#   noHdr    HDR is off by the user, so a repair leaves it off
#   keys     on, off (by the user) or dead (the brightness services do not run)
#   lum      the backlight of the XDR can be read; with HDR on, nobody needs it
#   auto, perm, guard    automatic repair, the permission for it, the screenshot guard
#   blind    Windows does not answer
#   run      a repair is under way; other: not one of ours; stuck: it does not get on; ending: stop or soft
#   was      what was missing when it began: low (5K60) or lost (only HDR)
#   res      a result that is not settled yet: replug reboot failed no5k broken multi turnon limit cut bothAgain
#   lid      it was closed during the last repair and still is, so one way was left out
#   keyStep  by how many percent one press of a brightness key changes the external display
#   last     the last repair: one, dim (only the backlight cannot be read) or halt (the user ended it); step: where
#   tried    what has been tried: repair (twice), replug, reboot. Nobody is asked to do a thing twice
#   calm     the user puts up with it for now
#   busy     boot check keys hdr find lum only restart
#   miss     what has just failed: find found keys lum only uac gone hdr quick soft nopic boot
#   panel menu win    what is open; row, ask, at, why: what is open in there; uac: Windows asks for the permission
#   leave    leave after the repair

$studioDisplayPanelWords = [ordered]@{}   # the words of every language as they are in the files
$studioDisplayPanelFilled = @{}           # the same with the real refresh rate and resolution

# The menu lists the languages in one order, whichever is chosen. Whoever has picked one by mistake finds the way back.
$studioDisplayPanelOrder = "de", "en", "es", "fr", "ko", "ja", "zh-CN", "zh-Hant"

# --- the words

# Makes hashtables of the tables that the parser returns. Lists and texts stay as they are.
function ConvertTo-PanelTable {
    param([Collections.IDictionary]$Table)

    $result = @{}
    foreach ($pair in $Table.GetEnumerator()) {
        if ($pair.Value -is [Collections.IDictionary]) { $result[$pair.Key] = ConvertTo-PanelTable $pair.Value } else { $result[$pair.Key] = $pair.Value }
    }
    $result
}

# Loads the words. A file holds one table per language, named by its tag. Returns what a language lacks. Those words are
# then taken from English, or from the first language for a Chinese one, so that no place stays empty.
function Initialize-StudioDisplayPanelText {
    param([Parameter(Mandatory = $true)][string[]]$Path)

    $studioDisplayPanelWords.Clear()
    $studioDisplayPanelFilled.Clear()
    # ConvertFrom-Json uses the same parser, but makes objects of the tables. To turn those into hashtables would take most
    # of a second for eight languages, before the icon is there.
    Add-Type -AssemblyName System.Web.Extensions
    $parser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    foreach ($file in $Path) {
        foreach ($pair in $parser.DeserializeObject([IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)).GetEnumerator()) {
            if ($pair.Key -ne "_") { $studioDisplayPanelWords[$pair.Key] = ConvertTo-PanelTable $pair.Value }
        }
    }
    if (-not $studioDisplayPanelWords.Count) { throw "There are no words for the panel in $($Path -join ', ')." }
    $tags = @($studioDisplayPanelWords.Keys)
    foreach ($tag in $tags) {
        foreach ($from in $(if ($tag -notlike "zh*" -and "en" -in $tags) { "en" }), $tags[0]) {
            if ($from -and $from -ne $tag) { Complete-PanelTable -Table $studioDisplayPanelWords[$tag] -From $studioDisplayPanelWords[$from] -Name $tag }
        }
    }
}

function Complete-PanelTable {
    param([hashtable]$Table, [hashtable]$From, [string]$Name)

    foreach ($pair in $From.GetEnumerator()) { # A table can have an entry named keys, which hides the property.
        $key = $pair.Key
        $value = $pair.Value
        $mine = $Table[$key]
        $same = if ($value -is [hashtable]) { $mine -is [hashtable] }
        elseif ($value -is [array]) { $mine -is [array] -and $mine.Count -eq $value.Count }
        else { $null -ne $mine -and $mine.GetType() -eq $value.GetType() }
        if (-not $same) { $Table[$key] = $value; "$Name.$key" }
        elseif ($value -is [hashtable]) { Complete-PanelTable -Table $mine -From $value -Name "$Name.$key" }
    }
}

function Get-StudioDisplayPanelLanguages {
    $known = @($studioDisplayPanelWords.Keys)
    foreach ($tag in @($studioDisplayPanelOrder | Where-Object { $_ -in $known }) + @($known | Where-Object { $_ -notin $studioDisplayPanelOrder })) {
        [pscustomobject]@{ Tag = $tag; Name = $studioDisplayPanelWords[$tag].name }
    }
}

# Returns the language to use: the one the user has chosen, else the first of Windows' languages that there are words
# for, else English.
function Resolve-StudioDisplayPanelLanguage {
    param([string]$Setting, [string[]]$Preferred)

    $known = @($studioDisplayPanelWords.Keys)
    if ($Setting -and $Setting -in $known) { return $Setting }
    foreach ($name in $Preferred) {
        try { $culture = [Globalization.CultureInfo]::GetCultureInfo($name) } catch { continue }
        # zh-CN stands for every simplified Chinese and zh-Hant for every traditional one.
        while ($culture.Name) {
            foreach ($tag in $known) { if ($tag -eq $culture.Name) { return $tag } }
            if ($culture.Name -eq "zh-Hans" -and "zh-CN" -in $known) { return "zh-CN" }
            if ($culture.Name -eq "zh") { break }
            $culture = $culture.Parent
        }
        if ($culture.Name -eq "zh" -and "zh-CN" -in $known) { return "zh-CN" }
    }
    if ("en" -in $known) { return "en" }
    $known[0]
}

function ConvertTo-PanelFilled {
    param($Value, [string]$Hz, [string]$Picture, [string]$Step)

    if ($Value -is [string]) { return $Value.Replace("{hz}", $Hz).Replace("{pic}", $Picture).Replace("{step}", $Step) }
    if ($Value -is [hashtable]) {
        $table = @{}
        foreach ($pair in $Value.GetEnumerator()) { $table[$pair.Key] = ConvertTo-PanelFilled $pair.Value $Hz $Picture $Step }
        return $table
    }
    if ($Value -is [array]) {
        $list = New-Object object[] $Value.Count
        for ($i = 0; $i -lt $Value.Count; $i++) { $list[$i] = ConvertTo-PanelFilled $Value[$i] $Hz $Picture $Step }
        return , $list
    }
    $Value
}

# Returns the words of a state's language with its refresh rate and resolution, and what a brightness key does.
function Get-PanelWords {
    param([hashtable]$State)

    $hz = if ($State.hz) { $State.hz } else { "60" }
    $step = if ($State.keyStep) { $State.keyStep } else { 5 }
    $picture = if ($State.picture) { $State.picture } else { "2560 × 1440" }
    # A resolution is not torn apart at the end of a line. The two languages that the interface was drawn in break as drawn.
    if ($State.lang -notin "zh-CN", "en") { $picture = $picture.Replace(" ", [string][char]0xA0) }
    $key = "$($State.lang)|$hz|$picture|$step"
    if ($State.unlisted) { $key += "|unlisted $([bool]$State.calm)" }
    $words = $studioDisplayPanelFilled[$key]
    if (-not $words) {
        if ($studioDisplayPanelFilled.Count -gt 40) { $studioDisplayPanelFilled.Clear() }
        $words = ConvertTo-PanelFilled $studioDisplayPanelWords[$State.lang] $hz $picture $step
        if ($State.unlisted) {
            # The usual fault: the desktop is still in 5K, but Windows no longer offers 5K60. "5K60 is gone, the picture is
            # 5120 × 2880" would contradict itself, so it is told what is wrong with this picture.
            $own = $words.unlisted
            $words.word.low = if ($State.calm) { $words.word.plain } else { $own.word }
            foreach ($text in $words.need.low, $words.need.lowOff) { $text[0] = $own.title; $text[1] = $own.text }
            $words.need.no5k[1] = $own.text
            $words.note.no5k[1] = $own.note
        }
        $studioDisplayPanelFilled[$key] = $words
    }
    $words
}

# Puts sentences next to each other. Chinese and Japanese need no space in between.
function Join-PanelText {
    param([hashtable]$Words, [string]$First, [string]$Second)

    if ($First -and $Second) { "$First$($Words.join)$Second" } else { "$First$Second" }
}

# What stands between a heading and the text after it. A heading that ends with a mark needs no full stop.
function Get-PanelGap {
    param([hashtable]$Words, [string]$Title)

    if ($Title -match '[？！。?!.]$') { $Words.join } else { $Words.stop }
}

# A heading, how things are and whose turn it is, as one text for a screen reader.
function Get-PanelTold {
    param([hashtable]$Words, [string]$Title, [string]$Text, $Go)

    $told = $Title
    if ($Text -or $Go) { $told += Get-PanelGap $Words $Title }
    $told += $Text
    if ($Go) { $told += $(if ($Text) { $Words.join }) + $Go[0] + $Go[1] }
    $told
}

function Get-PanelSpan {
    param([hashtable]$Words, [double]$Seconds)

    $all = [int][Math]::Floor($Seconds + 0.5)
    $minutes = [int][Math]::Floor($all / 60)
    $rest = $all % 60
    if (-not $minutes) { $Words.span.sec -f $all } elseif ($rest) { $Words.span.minSec -f $minutes, $rest } else { $Words.span.min -f $minutes }
}

# --- which state it is

function Test-PanelKeysDead {
    # With the built-in panel lit, the brightness keys belong to Windows and work without our services.
    param([hashtable]$State)
    $State.keys -eq "dead" -and -not $State.both -and $State.cable -eq "in"
}

function Test-PanelRepairsItself {
    param([hashtable]$State)
    # Not for what the user puts up with, nor for the backlight alone, while the user keeps HDR off.
    [bool]($State.auto -and $State.perm -and -not $State.both -and -not $State.pair -and -not $State.spent -and
        -not $State.calm -and -not ($State.noHdr -and $State.pic -eq "ok"))
}

function Get-StudioDisplayPanelKind {
    param([hashtable]$State)

    $a = $State
    if ($a.app -eq "off") { return "quit" }
    if ($a.busy -in "boot", "check", "restart" -or ($a.busy -eq "only" -and $a.fresh)) { return "boot" }
    if ($a.run) { return "run" }
    if ($a.cable -ne "in") { return $(if ($a.cable -eq "half") { "nopic" } elseif ($a.cable -eq "dark") { "dark" } else { "nodisplay" }) }
    if ($a.blind) { return "unread" }
    if ($a.asked -and $a.both) { return "both" }
    if (-not $a.calm) {
        if ($a.res) { return $a.res }
        if ($a.pic -in "low", "soft") { return "low" }
        if ($a.hdr -eq "lost") { return "plain" }
    }
    if (Test-PanelKeysDead $a) { return "stopped" }
    if ($a.both -and $a.keys -ne "off" -and -not $a.fixed -and
        (-not $a.only -or ($a.only -eq "one" -and ($a.busy -eq "only" -or $a.miss -eq "only")))) { return "both" }
    if ($a.pic -ne "ok") { return "low" }
    if ($a.hdr -eq "lost") { return "plain" }
    if ($a.hdr -eq "off" -and -not $a.lum) { return "nolum" }
    "ok"
}

# The key of the word on the band, and of the line in the icon's tooltip.
function Get-StudioDisplayPanelWordKey {
    param([hashtable]$State, [string]$Kind = (Get-StudioDisplayPanelKind $State))

    switch ($Kind) {
        "run" { if ($State.ending) { if ($State.ending -eq "soft") { "softing" } else { "ending" } } elseif ($State.stuck) { "stuck" } else { "run" } }
        "plain" { if ($State.calm) { "plain" } else { "lost" } }
        "low" { $State.pic }
        "nopic" { if ($State.miss -eq "nopic") { "gone" } else { "nopic" } }
        "bothAgain" { "both" }
        default { $Kind }
    }
}

function Get-StudioDisplayPanelTone {
    param([hashtable]$State, [string]$Kind = (Get-StudioDisplayPanelKind $State))

    switch ($Kind) {
        "run" { if ($State.stuck) { "act" } else { "run" } }
        { $_ -in "replug", "reboot", "multi", "turnon", "bothAgain" } { "act" }
        "low" { if ($State.calm -or $State.pic -eq "mode") { "calm" } else { "act" } }
        "plain" { if ($State.calm) { "calm" } else { "act" } }
        { $_ -in "failed", "no5k", "broken", "limit" } { "fail" }
        { $_ -in "nodisplay", "dark" } { "off" }
        "nopic" { if ($State.miss -eq "nopic") { "fail" } else { "off" } }
        { $_ -in "both", "stopped", "nolum", "boot", "unread" } { "calm" }
        default { "none" }
    }
}

function Get-StudioDisplayPanelIconKey {
    param([hashtable]$State, [string]$Kind = (Get-StudioDisplayPanelKind $State))

    $tone = Get-StudioDisplayPanelTone $State $Kind
    if ($tone -eq "none") { "ok" } else { $tone }
}

$studioDisplayPanelResults = "replug", "reboot", "failed", "no5k", "broken", "multi", "turnon", "limit", "bothAgain"

# The row that a result belongs to: the picture without 5K60, else HDR. If the user has switched HDR off, only the
# backlight can be missing, and that is the row of the brightness keys.
function Get-PanelResultRow {
    param([hashtable]$State)
    if ($State.pic -ne "ok") { "pic" } elseif ($State.hdr -eq "off") { "keys" } else { "hdr" }
}

# The row that opens by itself, because something in it waits for the user.
function Get-StudioDisplayPanelOpenRow {
    param([hashtable]$State, [string]$Kind = (Get-StudioDisplayPanelKind $State))

    if ($Kind -in "nodisplay", "nopic") { return "cable" }
    if ($Kind -eq "dark") { return "pic" }
    if ($Kind -in "stopped", "both") { return "keys" }
    if ($Kind -in "boot", "unread") { return "pc" }
    if ($Kind -in $studioDisplayPanelResults) { return (Get-PanelResultRow $State) }
    if ($Kind -eq "low" -and ($State.pic -ne "low" -or -not $State.calm)) { return "pic" }
    if ($Kind -eq "plain" -and -not $State.calm) { return "hdr" }
    ""
}

# Nobody is asked to do a thing twice: first connect the cable again, because that takes seconds, then restart Windows.
# A repair that failed a second time asks for the next of these, too.
function Get-StudioDisplayPanelVerdict {
    param([string]$Result, [string[]]$Tried)

    $again = switch ($Result) {
        "reboot" { $false }
        "replug" { "replug" -notin $Tried }
        { $_ -in "failed", "broken", "no5k", "turnon" } { "repair" -notin $Tried }
        default { $true }
    }
    if ($again) { $Result } elseif ("replug" -notin $Tried) { "replug" } elseif ("reboot" -notin $Tried) { "reboot" } else { "failed" }
}

# The key of the text in need that fits the result and what has been tried.
function Get-StudioDisplayPanelNeedKey {
    param([hashtable]$State, [string]$Result = $State.res)

    if ($State.miss -eq "quick") { return "quick" }
    $tried = $State.tried
    $usb = if ($State.ContainsKey("usb")) { $State.usb } else { -not $State.lum }
    switch ($Result) {
        "replug" { if ("repair" -in $tried) { "replug3" } elseif ($usb) { "replugUsb" } else { "replug" } }
        "reboot" { if ($usb) { "reboot" } else { "reboot2" } }
        "failed" {
            if ("replug" -in $tried -and "reboot" -in $tried) { if ($State.pic -ne "ok") { "failed3" } elseif ($State.noHdr) { "failedLum" } else { "failed2" } }
            else { "failed" }
        }
        "cut" { if (Test-PanelRepairsItself $State) { "cut" } else { "cut2" } }
        "broken" { if ($State.miss -eq "boot") { "brokenBoot" } else { "broken" } }
        default { $Result }
    }
}

# --- pieces of the models

$studioDisplayPanelWhose = @{
    look = "auto"; half = "auto"; ending = "auto"; softing = "auto"; other = "auto"; noLum = "auto"
    soft = "back"; lostCalm = "back"; mode = "back"
}

# Returns a text of need as heading, how things are, and whose turn it is with what to do (nothing if there is nothing).
function Get-PanelNeed {
    param([hashtable]$Words, [string]$Key, [bool]$Itself)

    $text = if ($Key -eq "bothAgain") { $Words.body.bothAgain } else { $Words.need[$Key] }
    $go = $null
    if ($text.Count -gt 2 -and $text[2]) {
        $whose = $studioDisplayPanelWhose[$Key]
        if (-not $whose) { $whose = "you" }
        $more = if ($Itself -and $text.Count -gt 3) { $text[3] } else { "" }
        $go = $Words.who[$whose], (Join-PanelText $Words $text[2] $more)
    }
    , ($text[0], $text[1], $go)
}

# With 5K60 missing as well, no text may say that 5K60 works.
function Get-PanelResultNeed {
    param([hashtable]$Words, [hashtable]$State, [string]$Key, [bool]$Itself)

    if ($State.pic -eq "ok" -or -not $State.real) {
        $need = Get-PanelNeed $Words $Key $Itself
        if ($State.lid -and $Key -eq "failed") { $need[2] = $need[2][0], (Join-PanelText $Words $need[2][1] $Words.body.lidTip) }
        return , $need
    }
    if ($Key -eq "failed") { return , (Get-PanelNeed $Words "no5k" $Itself) }
    $need = Get-PanelNeed $Words $Key $Itself
    if ($Key -eq "replug") { $need[1] = $Words.need.no5k[1] }
    elseif ($Key -eq "turnon") { $need[1] = $Words.need.no5k[1] }
    , $need
}

function Add-PanelSaying {
    param([Collections.Generic.List[object]]$To, [object[]]$Text)

    $To.Add(@{ kind = "title"; text = $Text[0] })
    if ($Text.Count -gt 1 -and $Text[1]) { $To.Add(@{ kind = "text"; text = $Text[1] }) }
    if ($Text.Count -gt 2 -and $Text[2]) { $To.Add(@{ kind = "go"; who = $Text[2][0]; text = $Text[2][1] }) }
}

function New-PanelButton {
    param([string]$Label, [string]$Do, [bool]$Wait)
    @{ kind = "button"; label = $Label; do = $Do; wait = $Wait; end = $false }
}

function New-PanelLink {
    param([string]$Label, [string]$Do, [bool]$Wait, [bool]$End)
    @{ kind = "link"; label = $Label; do = $Do; wait = $Wait; end = $End }
}

function Add-PanelActs {
    param([Collections.Generic.List[object]]$To, [object[]]$Items)

    $items = @($Items | Where-Object { $_ })
    if ($items.Count) { $To.Add(@{ kind = "acts"; items = $items }) }
}

function New-PanelSwitch {
    param([hashtable]$Words, [string]$Name, [bool]$On, [bool]$Wait, [string]$Do = $Name)
    @{ kind = "switch"; label = $Words.sw[$Name]; do = $Do; wait = $Wait; on = $On; words = @($Words.sw.on, $Words.sw.off) }
}

# By how much one press of a brightness key changes the external display: one of four.
function New-PanelStepPick {
    param([hashtable]$Words, [int]$Step)
    @{ kind = "pick"; label = $Words.sw.step; picks = @(foreach ($percent in 1, 2, 5, 10) { @{ label = "$percent$($Words.unit)"; do = "step:$percent"; on = $percent -eq $Step } }) }
}

# Where a result stops in the repair window, its colour, and its two buttons as (key in btn, what it does, as a link).
$studioDisplayPanelEnds = & {
    $again = "repairAgain", "win:repair", $false
    $accept = "accept", "accept", $false
    $close = "close", "win:close", $false
    $later = "repairAgain", "win:repair", $true
    $fix = "repair", "win:repair", $false
    $settings = "settings", "settings", $false
    $find = "find", "find", $false
    @{
        done = 5, "done", $close, $null
        replug = 2, "act", $later, $accept
        reboot = 2, "act", ("reboot", "win:reboot", $false), $accept
        failed = 2, "fail", $again, $accept
        failed2 = 2, "fail", $accept, $later
        failed3 = 4, "fail", $accept, $later
        failedLum = 3, "fail", $accept, $later
        no5k = 4, "fail", $again, $accept
        broken = 1, "fail", $again, $accept
        multi = 0, "act", $again, $accept
        bothAgain = 0, "act", $again, $accept
        turnon = 3, "act", $settings, $accept
        limit = 1, "fail", $again, $accept
        gone = 1, "fail", $find, $accept
        noLumOff = 3, "calm", $accept, $later
        lost = 2, "act", $fix, $accept
        low = 1, "act", $fix, $accept
        mode = 1, "calm", $settings, ("repair", "win:repair", $true)
        dark = 1, "off", ("only", "only:go", $false), ("both", "only:both", $false)
        soft = 1, "calm", ("back5k", "win:repair", $false), $null
        softBad = 2, "off", $find, $close
        cut = 1, "off", $close, $null
        away = 2, "off", $close, $null
        look = 1, "calm", $close, $null
        unread = 1, "calm", ("tryAgain", "look", $false), $close
        halt = 1, "calm", $again, $accept
    }
}

# --- questions, in the panel or in the repair window

function Test-PanelSound {
    param([hashtable]$State)
    $State.cable -eq "in" -and $State.pic -eq "ok" -and $State.hdr -ne "lost" -and -not $State.res -and $State.lum -and -not $State.blind
}

function Get-StudioDisplayPanelAsk {
    param([hashtable]$State)

    $a = $State
    if (-not $a.ask) { return }
    $words = Get-PanelWords $a
    $texts = $words.ask
    $more = ""
    switch ($a.ask) {
        "repair" {
            $do = "repair:go"
            if ($a.miss -eq "uac") { $text = $texts.denied }
            elseif ($a.miss -eq "gone") { $text = $texts.missing; if ($a.reason) { $text = $text[0], $a.reason, $text[2], $text[3] } }
            elseif (Test-PanelSound $a) {
                # Where only the brightness keys have stopped, the picture needs no repair.
                if (Test-PanelKeysDead $a) { $text = $texts.only; $do = "keys:start" }
                else { $text = if ($a.hdr -eq "off") { $texts.fineOff } else { $texts.fine }; $do = "find" }
            }
            else {
                $text = if (-not $a.both) { $texts.repair } elseif ($a.only -eq "one") { $texts.repairOne } else { $texts.repairBoth }
                if (-not $a.admin) { $more = $texts.uac }
            }
        }
        "reboot" { $text = $texts.reboot; $do = "reboot:go" }
        "quit" {
            if ((Get-StudioDisplayPanelKind $a) -ne "run" -or $a.other) { $text = $texts.quit; $do = "quit:go" }
            elseif ($a.stuck) { $text = $texts.quitStuck; $do = "quit:stop" }
            else { $text = $texts.quitRun; $do = "quit:later" }
        }
        "stop" { $text = $texts.stop; $do = "stop:go" }
        "soft" { $text = $texts.soft; $do = "soft:go" }
        default { return }
    }
    # Until Windows has its answer, and while it still looks for the display, the button waits. A second click would only be in
    # the way of the first one.
    @{
        title = $text[0]; text = Join-PanelText $words $text[1] $more
        yes = @{ label = $text[2]; do = $do; wait = $do -in "repair:go", "find" -and ([bool]$a.uac -or $a.busy -eq "find") }; no = @{ label = $text[3]; do = "ask:no" }
    }
}

# --- the panel

# Returns what the panel shows. Live is the model of a running repair, Levels the two brightness values.
function Get-StudioDisplayPanelModel {
    param([Parameter(Mandatory = $true)][hashtable]$State, [hashtable]$Live, $Levels)

    $a = $State
    $words = Get-PanelWords $a
    $val = $words.val
    $btn = $words.btn
    $kind = Get-StudioDisplayPanelKind $a
    $away = $kind -in "nodisplay", "nopic"
    $dark = $kind -eq "dark"
    $out = $away -or $dark
    $boot = $kind -eq "boot"
    $deaf = $kind -eq "unread"
    $run = $kind -eq "run"
    $low = $a.pic -in "low", "soft"
    $asked = $a.ask -and $a.at -eq "panel"
    $default = Get-StudioDisplayPanelOpenRow $a $kind
    $show = if ($asked) { "" } elseif ($a.row) { $a.row } else { $default }
    $result = if ($a.res -in $studioDisplayPanelResults) { $a.res } else { "" }
    $at = if ($result) { Get-PanelResultRow $a } else { "" }
    $end = if ($result) { $studioDisplayPanelEnds[(Get-StudioDisplayPanelNeedKey $a)] }
    if ($result -and -not $end) { $end = $studioDisplayPanelEnds[$result] }

    # The external display. Its two kinds of brightness are two values: SDR content with HDR on, else the backlight.
    $hdrOn = $a.hdr -eq "on"
    $lum = $hdrOn -or $a.lum
    $texts = $words.bright
    $bright = @{
        on = -not ($out -or $boot -or $deaf -or $run) -and $lum
        name = $texts.ext
        src = if ($hdrOn) { "sdr" } else { "back" }
        label = if ($hdrOn) { $texts.sdr } else { $texts.back }
        say = if ($hdrOn) { $texts.sdrSay } else { $texts.backSay }
        note = if ($hdrOn) { $texts.sdrNote } elseif ($lum) { $texts.backNote }
            elseif ($a.res -eq "reboot") { $texts.lumBoot } elseif ($a.res -eq "replug") { $texts.lumPlug }
            elseif ($a.busy -eq "lum") { $texts.lumNow }
            elseif ($a.miss -eq "lum") { if ($a.last -eq "dim") { $texts.lumFixed } else { $texts.lumAgain } }
            else { $texts.lumNote }
        act = $null
        percent = $null
        bad = $false
    }
    if (-not $lum -and $a.res -notin "replug", "reboot") { $bright.act = @{ label = $btn.tryAgain; do = "lum:again"; wait = $a.busy -eq "lum" } }

    # The built-in panel. It can be adjusted only while it is lit: Windows and our own services would take a change of a
    # dark one for a press of a brightness key.
    $known = -not $run -and $a.busy -ne "boot" -and -not $a.lapBad
    $lit = if ($null -ne $a.lapLit) { $a.lapLit } else { $a.both -or $out }
    $inner = @{
        exists = -not $a.lapNone
        name = $texts.lap
        known = $known
        on = $known -and $lit -and $a.busy -ne "only" -and -not $a.lapHold
        label = $texts.none
        note = if ($a.lapBad) { $texts.lapUnread } elseif (-not $known) { "" } elseif ($lit) { $texts.lapLit }
            elseif ($a.keys -eq "on") { $texts.lapDark } else { $texts.lapOff }
        percent = $null
        bad = $false
    }

    # The rows. Each gets its value and whether the line is broken there; what is open below one of them comes after.
    $quiet = $a.calm
    $turning = $a.busy -eq "hdr"
    $dead = Test-PanelKeysDead $a
    $wait = $a.busy -eq "keys"
    $move = $a.busy -eq "only"
    $clash = $kind -eq "both"
    $rows = @{
        pc = @{ st = "ok"; cut = ""; v = if ($a.auto -and -not $a.perm) { $val.perm } else { $val.ready } }
        cable = @{
            st = if ($away) { "cut" } else { "ok" }
            cut = if ($a.miss -eq "nopic") { "fail" } else { "" }
            v = if ($a.busy -eq "find") { $val.find } elseif ($kind -eq "nopic") { $val.half } elseif ($away) { $val.out } else { $val.in }
        }
        pic = if ($dark) { @{ st = "cut"; cut = ""; v = $val.dark } }
            elseif ($at -eq "pic") { @{ st = "cut"; cut = if ($quiet) { "" } else { $end[1] }; v = $val.low } }
            elseif ($a.pic -eq "ok") { @{ st = "ok"; cut = if ($quiet) { "" } else { "act" }; v = $val.pic } }
            else { @{ st = "cut"; cut = if ($quiet -or $a.pic -eq "mode") { "" } else { "act" }; v = $val.low } }
        hdr = if ($at -eq "hdr") { @{ st = "cut"; cut = if ($quiet) { "" } else { $end[1] }; v = if ($result -eq "turnon") { $val.still } else { $val.lost } } }
            elseif ($a.hdr -eq "lost") { @{ st = "cut"; cut = if ($quiet -or $low) { "" } else { "act" }; v = if ($a.shut) { $val.still } else { $val.lost } } }
            else { @{ st = "ok"; cut = ""; v = if (-not $turning) { $val[$a.hdr] } elseif ($hdrOn) { $val.turningOff } else { $val.turning } } }
        keys = if ($at -eq "keys" -and -not $quiet) { @{ st = "cut"; cut = $end[1]; v = if ($a.keys -eq "off") { $val.off } else { $val.lost } } }
            else {
                @{
                    st = if ($dead -or -not $lum -or $clash) { "cut" } else { "ok" }
                    cut = ""
                    v = if ($wait) { $val.starting } elseif ($move) { $val.switching } elseif ($a.keys -eq "off") { $val.off } elseif ($dead) { $val.dead }
                        elseif ($a.both) { $val.laptop } elseif ($lum) { $val.works } else { $val.lost }
                }
            }
    }
    $ids = "pc", "cable", "pic", "hdr", "keys"
    foreach ($id in $ids) {
        $rows[$id].id = $id
        $rows[$id].label = $words.row[$id]
        $rows[$id].can = $id -ne $show -or [bool]$a.row
        $rows[$id].parts = @()
        $rows[$id].show = $false
    }

    $closed = if ($boot -or $deaf) { "cable", "pic", "hdr", "keys" } elseif ($away) { "pic", "hdr", "keys" } elseif ($dark) { "hdr", "keys" } else { @() }
    foreach ($id in $closed) { $row = $rows[$id]; $row.v = ""; $row.st = "todo"; $row.cut = ""; $row.can = $false }

    $percent = $null
    if ($run) { $percent = Set-PanelRunRows -State $a -Words $words -Rows $rows -Live $Live -Asked $asked }
    elseif ($boot -or $deaf) {
        $row = $rows.pc
        $row.can = $false
        $parts = New-Object Collections.Generic.List[object]
        if ($boot) {
            $row.v = ""
            $row.st = "now"
            $parts.Add(@{ kind = "text"; text = $words.body.boot })
        }
        else {
            $row.v = $val.unread
            $row.st = "cut"
            if ($show) {
                Add-PanelSaying $parts (Get-PanelNeed $words "unread" $false)
                Add-PanelActs $parts @((New-PanelButton $btn.tryAgain "look"), (New-PanelLink $btn.log "log"))
            }
        }
        $row.parts = $parts.ToArray()
    }
    elseif ($show -and $show -notin $closed) {
        $rows[$show].parts = Get-PanelRowParts -State $a -Words $words -Kind $kind -Row $show -Default $default -ResultRow $at -End $end -Slides $bright.on
    }

    if ($run) {
        $bright.label = $bright.say = $texts.none
        $bright.act = $null
        $bright.note = if ($a.ending) { if ($a.leave) { $texts.endLeave } else { $texts.endNote } } elseif ($a.leave) { $texts.leaveNote } else { $texts.runNote }
    }
    elseif ($out -or $boot -or $deaf) {
        $bright.label = $bright.say = $texts.none
        $bright.act = $null
        $bright.note = if ($kind -eq "nopic") { $texts.halfNote } elseif ($dark) { $texts.darkNote } elseif ($out) { $texts.outNote } else { $texts.bootNote }
    }
    if ($Levels) {
        if ($bright.on -and $Levels.External.Source -eq $bright.src) { $bright.percent = $Levels.External.Percent; $bright.bad = [bool]$Levels.External.Failed }
        if ($inner.known) { $inner.percent = $Levels.Internal.Percent; $inner.bad = [bool]$Levels.Internal.Failed; $inner.levels = $Levels.Internal.Levels }
    }

    $list = foreach ($id in $ids) { $rows[$id].show = $rows[$id].parts.Count -gt 0; $rows[$id] }
    $links = @(
        if ($run) { @{ label = $btn.steps; do = "win:open" } } elseif (-not ($out -or $boot)) { @{ label = $btn.repair; do = "ask:repair" } }
        if ($a.leave) { @{ label = $btn.stay; do = "quit:undo" } } else { @{ label = $btn.settings; do = "settings" } }
        @{ label = $btn.more; do = "more" }
    )
    $ask = $null
    if ($a.ask -and $a.at -eq "panel") { $ask = Get-StudioDisplayPanelAsk $a }
    $wordKey = Get-StudioDisplayPanelWordKey $a $kind
    $line = Get-PanelLine $a $words $kind $wordKey
    @{
        kind = $kind
        lang = $a.lang
        word = $words.word[$wordKey]
        tone = Get-StudioDisplayPanelTone $a $kind
        pct = $percent
        bright = $bright
        inner = $inner
        rows = @($list)
        links = $links
        ask = $ask
        line = $line
        say = Get-PanelSaid $words $words.word[$wordKey] $ask $list $line
    }
}

# The line in the icon's tooltip.
function Get-PanelLine {
    param([hashtable]$State, [hashtable]$Words, [string]$Kind, [string]$WordKey)

    $key = if ($Kind -eq "ok" -and $State.hdr -eq "off") { "okOff" }
    elseif ($Kind -eq "failed" -and $State.pic -ne "ok") { "no5k" }
    elseif ($Kind -eq "failed" -and $State.noHdr) { "nolum" }
    else { $WordKey }
    $Words.line[$key]
}

# What a screen reader says: the word on the band and what is open in the panel, so that it never says anything that the
# panel does not show.
function Get-PanelSaid {
    param([hashtable]$Words, [string]$Word, $Ask, $Rows, [string]$Line)

    if ($Ask) { return $Ask.title + (Get-PanelGap $Words $Ask.title) + $Ask.text }
    $open = $null
    foreach ($row in $Rows) { if ($row.parts.Count) { $open = $row.parts; break } }
    if (-not $open -or $open[0].kind -ne "title") { return "$Word$(Get-PanelGap $Words $Word)$Line" }
    $next = 1
    $text = if ($open.Count -gt $next -and $open[$next].kind -eq "text") { $open[$next].text; $next++ }
    $go = if ($open.Count -gt $next -and $open[$next].kind -eq "go") { $open[$next].who, $open[$next].text }
    "$Word$(Get-PanelGap $Words $Word)$(Get-PanelTold $Words $open[0].text $text $go)"
}

# The rows during a repair. The line walks down them, and where it is, the row says what the repair does.
function Set-PanelRunRows {
    param([hashtable]$State, [hashtable]$Words, [hashtable]$Rows, [hashtable]$Live, [bool]$Asked)

    $a = $State
    $view = $Live
    if ($a.other -or -not $view) {
        $need = Get-PanelNeed $Words "other" $false
        $view = @{ step = 1; meta = $Words.meta.other; title = $need[0]; desc = $need[1]; next = $need[2]; pct = $null; past = $null }
    }
    $on = (0, 2, 3, 4, 4)[$view.step]
    if ($null -eq $on) { $on = 4 }
    $index = 0
    foreach ($id in "pc", "cable", "pic", "hdr", "keys") {
        $row = $Rows[$id]
        $row.can = $false
        $row.cut = if ($a.stuck -and $index -eq $on) { "act" } else { "" }
        if ($index -lt $on) {
            $known = if ($view.past) { $view.past[$id] } else { "" }
            $row.st = if ($known -in "low", "lost", "still") { "cut" } else { "ok" }
            $row.v = if ($id -eq "pc") { $Words.val.ready } elseif ($id -eq "cable") { $Words.val.in } elseif ($known) { $Words.val[$known] } else { "" }
        }
        elseif ($index -gt $on) { $row.st = "todo"; $row.v = "" }
        else {
            $row.st = if ($a.stuck) { "cut" } else { "now" }
            $row.v = if ($a.ending) { $Words.meta.ending } elseif ($a.stuck) { $Words.meta.stuck } else { $view.meta }
            if (-not $Asked) {
                $parts = New-Object Collections.Generic.List[object]
                if ($a.ending) { Add-PanelSaying $parts (Get-PanelNeed $Words $(if ($a.ending -eq "soft") { "softing" } else { "ending" }) $false) }
                elseif ($a.stuck) {
                    Add-PanelSaying $parts (Get-PanelNeed $Words "stuck" $false)
                    Add-PanelActs $parts @(, (New-PanelButton $Words.btn.stop "ask:stop"))
                }
                else { Add-PanelSaying $parts @($view.title, $view.desc, $view.next) }
                $row.parts = $parts.ToArray()
            }
        }
        $index++
    }
    if ($a.ending -or $a.stuck) { $null } else { $view.pct }
}

# What is open below a row.
function Get-PanelRowParts {
    param([hashtable]$State, [hashtable]$Words, [string]$Kind, [string]$Row, [string]$Default, [string]$ResultRow, $End, [bool]$Slides)

    $a = $State
    $body = $Words.body
    $btn = $Words.btn
    $itself = Test-PanelRepairsItself $a
    $parts = New-Object Collections.Generic.List[object]
    $fold = New-PanelLink $btn.fold "row:$Row" $false $true
    # A row that opened by itself cannot be folded, but the user can put up with what it says.
    $rest = if ($Row -ne $Default) { $fold } elseif (-not $a.calm) { New-PanelLink $btn.accept "accept" }
    if ($Row -eq $ResultRow -and $Kind -ne "dark" -and -not ($Row -eq "keys" -and $a.calm)) {
        Add-PanelResult -To $parts -State $a -Words $Words -Default $Default -Row $Row -End $End
        return , $parts.ToArray()
    }

    switch ($Row) {
        "pc" {
            if ($a.auto -and -not $a.perm) {
                Add-PanelSaying $parts $body.perm
                Add-PanelActs $parts @((New-PanelButton $btn.allow "auto:allow" ($a.uac -eq "auto")), (New-PanelLink $btn.autoOff "auto"), $fold)
            }
            else {
                $parts.Add(@{ kind = "text"; text = Join-PanelText $Words $body.auto $(if ($a.both) { $body.autoBoth }) })
                $parts.Add((New-PanelSwitch $Words "auto" $a.auto $false))
                Add-PanelActs $parts @(, $fold)
            }
        }
        "cable" {
            if ($Kind -in "nodisplay", "nopic") {
                $find = New-PanelButton $btn.find "find" ($a.busy -eq "find")
                if ($a.busy -eq "find") { Add-PanelSaying $parts $body.find; Add-PanelActs $parts @(, $find) }
                elseif ($a.miss -eq "find") { Add-PanelSaying $parts $body.miss; Add-PanelActs $parts @(, (New-PanelButton $btn.findAgain "find")) }
                elseif ($a.miss -eq "soft") { Add-PanelSaying $parts (Get-PanelNeed $Words "softBad" $itself); Add-PanelActs $parts @(, $find) }
                elseif ($a.miss -eq "nopic") { Add-PanelSaying $parts (Get-PanelNeed $Words "gone" $itself); Add-PanelActs $parts @($find, (New-PanelLink $btn.accept "accept")) }
                elseif ($a.res -eq "cut") { Add-PanelSaying $parts (Get-PanelNeed $Words (Get-StudioDisplayPanelNeedKey $a) $itself); Add-PanelActs $parts @(, $find) }
                else {
                    Add-PanelSaying $parts $(if ($Kind -eq "nopic") { $body.half } elseif ($a.res -ne "replug") { $body.out } elseif ($a.gone) { $body.outNow } else { $body.outWait })
                    Add-PanelActs $parts @(, $find)
                }
            }
            else {
                if ($a.busy -eq "find") { Add-PanelSaying $parts $body.find }
                else { $parts.Add(@{ kind = "text"; text = if ($a.miss -eq "found") { $body.found } else { $body.cable } }) }
                Add-PanelActs $parts @((New-PanelLink $btn.find "find" ($a.busy -eq "find")), $fold)
            }
        }
        "pic" {
            if ($Kind -eq "dark") {
                if ($a.busy -eq "only") { Add-PanelSaying $parts $body.darkNow }
                else {
                    Add-PanelSaying $parts $(if ($a.miss -eq "only") { $body.darkAgain } else { $body.dark })
                    Add-PanelActs $parts @((New-PanelButton $btn.only "only:go"), (New-PanelLink $btn.both "only:both"))
                }
            }
            elseif ($a.pic -eq "ok") {
                $parts.Add(@{ kind = "text"; text = Join-PanelText $Words $body.pic $body.picMore })
                Add-PanelActs $parts @((New-PanelLink $btn.settings "settings"), $fold)
            }
            elseif ($a.pic -eq "mode") {
                Add-PanelSaying $parts (Get-PanelNeed $Words "mode" $itself)
                Add-PanelActs $parts @((New-PanelButton $btn.settings "settings"), (New-PanelLink $btn.repair "ask:repair"))
            }
            else {
                Add-PanelSaying $parts (Get-PanelNeed $Words $(if ($a.pic -eq "low" -and $a.noHdr) { "lowOff" } else { $a.pic }) $itself)
                Add-PanelActs $parts @((New-PanelButton $(if ($a.pic -eq "soft") { $btn.back5k } else { $btn.repair }) "ask:repair"), $rest)
            }
        }
        "hdr" {
            $low = $a.pic -in "low", "soft"
            $on = $a.hdr -eq "on"
            if ($a.hdr -eq "lost") {
                if ($low) { Add-PanelSaying $parts (Get-PanelNeed $Words "lostLow" $itself); Add-PanelActs $parts @(, $fold) }
                else {
                    Add-PanelSaying $parts (Get-PanelNeed $Words $(if ($a.calm) { "lostCalm" } else { "lost" }) $itself)
                    Add-PanelActs $parts @((New-PanelButton $(if ($a.last) { $btn.repairAgain } else { $btn.repair }) "ask:repair"), $rest)
                }
            }
            elseif ($a.busy -eq "hdr") {
                $parts.Add(@{ kind = "text"; text = $body.hdrWait })
                $parts.Add((New-PanelSwitch $Words "hdr" (-not $on) $true))
                Add-PanelActs $parts @(, $fold)
            }
            else {
                $failed = $a.miss -eq "hdr"
                if ($failed) { Add-PanelSaying $parts $body.hdrBad }
                elseif ($on) { Add-PanelSaying $parts $body.hdrOn }
                else { $parts.Add(@{ kind = "text"; text = if ($low) { $body.hdrOffLow } else { $body.hdrOff } }) }
                if ($on -or -not $low) { $parts.Add((New-PanelSwitch $Words "hdr" $on $false)) }
                if ($on) { $parts.Add((New-PanelSwitch $Words "guard" $a.guard $false)) }
                Add-PanelActs $parts @($(if ($failed) { New-PanelLink $btn.settings "settings" }), $fold)
            }
        }
        "keys" { Add-PanelKeysParts -To $parts -State $a -Words $Words -Kind $Kind -Slides $Slides -AfterResult ($ResultRow -eq "keys") -Fold $fold }
    }
    , $parts.ToArray()
}

# What to do about the last repair, or how to put it off. Once it is put off, the row still says the same when it is
# opened, but it does not ask for anything any more.
function Add-PanelResult {
    param([Collections.Generic.List[object]]$To, [hashtable]$State, [hashtable]$Words, [string]$Default, [string]$Row, $End)

    $a = $State
    $btn = $Words.btn
    $need = Get-PanelResultNeed $Words $a (Get-StudioDisplayPanelNeedKey $a) (Test-PanelRepairsItself $a)
    if ($a.why) { $need = $need[0], $Words.body.why }
    Add-PanelSaying $To $need
    $items = @()
    $first = $true
    foreach ($action in $End[2], $End[3]) {
        if (-not $action -or ($a.calm -and $action[1] -eq "accept")) { continue }
        $do = switch ($action[1]) { "win:repair" { "ask:repair" } "win:reboot" { "ask:reboot" } default { $_ } }
        $items += if ($first -and -not $action[2]) { New-PanelButton $btn[$action[0]] $do } else { New-PanelLink $btn[$action[0]] $do }
        $first = $false
    }
    if ($a.calm -or $Default -ne $Row) { $items += New-PanelLink $btn.fold "row:$Row" $false $true }
    Add-PanelActs $To $items
    $more = switch ($a.res) {
        "replug" { New-PanelLink $(if ($a.why) { $btn.whyFold } else { $btn.why }) "why" }
        "multi" { New-PanelLink $btn.settings "settings" }
        "turnon" { New-PanelLink $btn.repairAgain "ask:repair" }
    }
    Add-PanelActs $To @($more, (New-PanelLink $btn.steps "win:open"))
}

function Add-PanelKeysParts {
    param([Collections.Generic.List[object]]$To, [hashtable]$State, [hashtable]$Words, [string]$Kind, [bool]$Slides, [bool]$AfterResult, $Fold)

    $a = $State
    $body = $Words.body
    $btn = $Words.btn
    $slider = if ($Slides) { $body.slider } else { "" } # Only a slider that works is worth a word.
    $one = $a.only -eq "one"
    if (Test-PanelKeysDead $a) {
        if ($a.busy -eq "keys") {
            Add-PanelSaying $To $body.starting
            Add-PanelActs $To @(, (New-PanelButton $btn.startKeys "keys:start" $true))
            return
        }
        $again = $a.miss -eq "keys"
        $text = if ($again) { $body.deadAgain } else { $body.dead }
        Add-PanelSaying $To @($text[0], (Join-PanelText $Words $text[1] $slider))
        Add-PanelActs $To @((New-PanelButton $(if ($again) { $btn.tryAgain } else { $btn.startKeys }) "keys:start"), $(if ($again) { New-PanelLink $btn.log "log" }))
        Add-PanelActs $To @(, (New-PanelLink $btn.keysOff "keys:off"))
        return
    }
    if ($a.busy -eq "only") {
        Add-PanelSaying $To $(if ($one) { $body.onlyNow } else { $body.bothNow })
        $To.Add((New-PanelSwitch $Words "only" $one $false))
        return
    }
    if ($Kind -eq "both") {
        $again = $a.miss -eq "only"
        Add-PanelSaying $To $(if ($again) { $body.bothAgain } else { $body.both })
        Add-PanelActs $To @((New-PanelButton $(if ($again) { $btn.tryAgain } else { $btn.only }) "only:go"), (New-PanelLink $btn.both "only:both"))
        $To.Add((New-PanelSwitch $Words "keys" $true $false))
        return
    }

    $lum = $a.hdr -eq "on" -or $a.lum
    $text = if ($a.keys -eq "off") { Join-PanelText $Words $body.keysOff $slider } elseif ($a.both) { Join-PanelText $Words $body.keysLap $slider }
    elseif ($lum) { $body.keysExt } else { $body.keysLum }
    $To.Add(@{ kind = "text"; text = $text })
    $To.Add((New-PanelSwitch $Words "keys" ($a.keys -ne "off") $false))
    if ($a.keys -ne "off") { $To.Add((New-PanelStepPick $Words $(if ($a.keyStep) { $a.keyStep } else { 5 }))) }
    $To.Add((New-PanelSwitch $Words "only" $one $false))
    Add-PanelActs $To @(
        if ($AfterResult) { New-PanelLink $btn.repairAgain "ask:repair"; New-PanelLink $btn.steps "win:open" }
        if ($a.both -and $one -and -not $a.fixed) { New-PanelLink $btn.onlyNow "only:go" }
        $Fold
    )
}

# --- the menu

# Returns the first page and, if it is open, the second one. "-" is a line.
function Get-StudioDisplayPanelMenuModel {
    param([Parameter(Mandatory = $true)][hashtable]$State)

    $a = $State
    $texts = (Get-PanelWords $a).menu
    $kind = Get-StudioDisplayPanelKind $a
    $open = $a.menu -eq 2
    $first = @(
        @{ label = $texts.open; do = "panel:open"; first = $true }
        if ($kind -eq "run" -or $kind -in $studioDisplayPanelResults) { @{ label = $texts.steps; do = "win:open" } }
        else { @{ label = $texts.repair; do = "ask:repair"; off = $kind -in "nodisplay", "nopic", "dark", "boot" } }
        "-"
        if ($a.auto -and -not $a.perm) { @{ label = $texts.autoPerm; do = "auto:allow"; on = $false } } else { @{ label = $texts.auto; do = "auto"; on = [bool]$a.auto } }
        @{ label = $texts.keys; do = "keys"; on = $a.keys -ne "off" -and -not (Test-PanelKeysDead $a); off = $kind -in "run", "boot" -or $a.busy -eq "keys" }
        @{ label = $texts.guard; do = "guard"; on = [bool]$a.guard }
        "-"
        @{ label = $texts.settings; do = "settings" }
        @{ label = $texts.more; do = "menu:more"; sub = $true; open = $open }
        "-"
        if ($a.leave) { @{ label = $texts.stay; do = "quit:undo" } } else { @{ label = $texts.quit; do = "ask:quit" } }
    )
    $second = if ($open) {
        @(
            @{ label = $texts.log; do = "log" }
            @{ label = $texts.folder; do = "folder" }
            "-"
            foreach ($language in Get-StudioDisplayPanelLanguages) { @{ label = $language.Name; do = "lang:$($language.Tag)"; lang = $language.Tag; pick = $language.Tag -eq $a.lang } }
            "-"
            @{ label = $texts.back; do = "menu:back" }
        )
    }
    , ($first, $second)
}

# --- the repair window

# The stages of a repair: the step they belong to, from where to where they move the percentage and how many seconds they
# usually take. "line": the time runs evenly, because the stage waits for a fixed time.
$studioDisplayPanelStages = @{
    check = 0, 2, 8, 5; driver = 0, 2, 8, 20; target = 0, 8, 12, 4; backup = 0, 12, 26, 20
    link = 1, 26, 60, 50; wait = 2, 60, 70, 30, "line"; again = 2, 70, 77, 50; wait2 = 2, 77, 82, 30, "line"
    apply = 3, 82, 94, 12; applyOff = 3, 82, 94, 12; keys = 3, 82, 94, 12; undo = 3, 82, 94, 23; usb = 3, 82, 94, 120
    verify = 4, 95, 99, 7
}

function Get-PanelCreep {
    # Fast at first, then slower, and never quite there.
    param([double]$Share)
    1 - [Math]::Exp(-2.2 * $Share)
}

function Get-PanelStagePercent {
    param([object[]]$Stage, [double]$Seconds, [int]$Limit)

    $usual = if ($Stage.Count -gt 4 -and $Limit) { $Limit } else { $Stage[3] }
    $share = $Seconds / $usual
    $share = if ($Stage.Count -gt 4) { [Math]::Min(1.0, $share) } else { Get-PanelCreep $share }
    $Stage[1] + ($Stage[2] - $Stage[1]) * [Math]::Min(1.0, $share)
}

# Reads the course of a repair from the history in its progress file: when which stage began, in which step of the window
# it belongs. A repair never goes back to an earlier step. A stage without a name keeps the present one.
function Get-StudioDisplayRepairCourse {
    param($Progress)

    $course = New-Object Collections.Generic.List[object]
    $step = 0
    $last = $null
    foreach ($entry in @($Progress.History)) {
        if (-not $entry -or -not $entry.StageId) { continue }
        $id = [string]$entry.StageId
        $stage = $studioDisplayPanelStages[$id]
        if (-not $stage -or ($last -and $last.Id -eq $id -and $last.Round -eq [int]$entry.Round)) { continue }
        $at = ConvertTo-PanelTime $entry.UpdatedAt
        if (-not $at) { continue }
        $step = [Math]::Max($step, $stage[0])
        $last = @{ Id = $id; Round = [int]$entry.Round; At = $at; Step = $step; Stage = $stage }
        $course.Add($last)
    }
    , $course
}

function ConvertTo-PanelTime {
    param($Value)

    if ($Value -is [DateTime]) { return $Value }
    $time = [DateTime]::MinValue
    if ([DateTime]::TryParse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)) { $time }
}

# Returns whether the course of a repair shows that 5K60 is back: the rebuild for HDR and the repair of the USB control only
# follow where it works. The brightness keys, the settings and the last check follow in any case.
function Test-PanelVideoProved {
    param($Course)

    $after = $false
    foreach ($beat in $Course) {
        if ($beat.Id -in "driver", "link" -and -not $beat.Round) { $after = $true; $proved = $false }
        elseif ($after -and ($beat.Id -in "backup", "wait", "again", "wait2", "apply", "usb" -or $beat.Id -eq "link")) { $proved = $true }
    }
    [bool]$proved
}

# Returns when each step began and a few words about how it went, for the steps that are over. Course is not empty.
function Get-PanelSteps {
    param([hashtable]$Words, [hashtable]$State, $Course, [DateTime]$StartedAt, $Run, [bool]$Ended, [bool]$Sound)

    $texts = $Words.sum
    $low = $State.was -eq "low"
    $proved = $Ended -or (Test-PanelVideoProved $Course)
    $times = New-Object object[] 5
    $sums = New-Object object[] 5
    $first = @{}
    foreach ($beat in $Course) { if (-not $first.ContainsKey($beat.Step)) { $first[$beat.Step] = $beat } }
    $reached = $Course[$Course.Count - 1].Step
    $ids = @(foreach ($beat in $Course) { $beat.Id })
    foreach ($step in 0..4) {
        $beat = $first[$step]
        if (-not $beat) { continue }
        $times[$step] = $beat.At.ToString("HH:mm", [Globalization.CultureInfo]::InvariantCulture)
        if ($step -ge $reached -and -not $Ended) { continue }
        $end = foreach ($later in $Course) { if ($later.Step -gt $step) { $later.At; break } }
        $seconds = if ($end) { ($end - $beat.At).TotalSeconds } else { 0 }
        $sums[$step] = switch ($step) {
            0 {
                if ($Run.BackupWritten) { $texts.backup } elseif (-not $low) { if ($State.was -eq "dim") { $texts.noLum } else { $texts.noHdr } }
                elseif ($State.noHdr -or $State.hadHdr) { $texts.low } else { $texts.bad }
            }
            1 {
                if ($beat.Round -and "wait" -in $ids) { $texts.took -f $beat.Round, (Get-PanelSpan $Words $seconds) }
                elseif ($low -and (-not $proved -or ($Ended -and $State.pic -ne "ok"))) { "" }
                else { $(if ($low) { $texts.back } else { $texts.fine }) -f (Get-PanelSpan $Words $seconds) }
            }
            2 {
                # Windows has recognised HDR if the settings come next.
                $round = 0
                $found = $false
                foreach ($later in $Course) { if ($later.Id -in "wait", "wait2") { $round = $later.Round } elseif ($later.Id -eq "apply") { $found = [bool]$round; break } }
                if ($found) { $texts.found[[Math]::Min(1, $round - 1)] -f $round } else { "" }
            }
            3 {
                if ($State.noHdr) { if ("applyOff" -in $ids) { $texts.hdrOff } else { "" } }
                elseif ("apply" -in $ids) { if (-not $Ended) { "" } elseif ($State.shut) { $texts.shut } else { $texts.hdr } } # Windows can refuse.
                elseif ("keys" -in $ids -and $State.keys -ne "off") { $texts.keys }
                else { "" }
            }
            4 { if ($Sound) { if ($State.lum) { $texts.all } else { $texts.noLum } } else { "" } }
        }
    }
    @{ times = $times; sums = $sums; reached = $reached }
}

# Returns the parts of the window's model that a running repair gives: the step and its words, the percentage, how far the
# square has moved in the step (f) and what is known about the rows already passed.
function Get-StudioDisplayRepairLive {
    param([Parameter(Mandatory = $true)][hashtable]$State, $Progress, [Parameter(Mandatory = $true)][DateTime]$Now, $Run, [bool]$Black)

    $a = $State
    $words = Get-PanelWords $a
    $course = Get-StudioDisplayRepairCourse $Progress
    $startedAt = ConvertTo-PanelTime $Progress.StartedAt
    if (-not $startedAt -or [Math]::Abs(($Now - $startedAt).TotalDays) -gt 30) { $startedAt = $Now } # not a time that can be right
    if (-not $course.Count) {
        # The repair has been started and has not reported anything yet.
        $course.Add(@{ Id = "check"; Round = 0; At = $startedAt; Step = 0; Stage = $studioDisplayPanelStages.check })
    }
    $beat = $course[$course.Count - 1]
    $id = $beat.Id
    $stage = $beat.Stage
    $limit = if ($id -in "wait", "wait2") { if ([int]$Progress.LimitSeconds) { [int]$Progress.LimitSeconds } else { 30 } } else { 0 }
    $seconds = [Math]::Max(0.0, ($Now - $beat.At).TotalSeconds)
    foreach ($entry in $course) { if ($entry.Step -eq $beat.Step) { $first = $entry; break } }
    $inStep = [Math]::Max(0.0, ($Now - $first.At).TotalSeconds)

    # The percentage only grows. A stage that belongs to an earlier step keeps what was reached.
    $percent = Get-PanelStagePercent $stage $seconds $limit
    for ($i = 0; $i -lt $course.Count - 1; $i++) {
        $spent = ($course[$i + 1].At - $course[$i].At).TotalSeconds
        $percent = [Math]::Max($percent, (Get-PanelStagePercent $course[$i].Stage $spent $limit))
    }

    # The square waits half a second in a new step, until it has got there. It moves evenly while the repair waits for HDR,
    # because that takes a fixed time, and else more and more slowly.
    $usual = (30, 50, 0, 14, 8)[$beat.Step]
    $far = 0.0
    if ($beat.Step -eq 2) { $far = [Math]::Min(0.96, 0.05 + $inStep / 120) }
    else {
        if ($beat.Step -eq 3) {
            foreach ($entry in $course) {
                if ($entry.Id -ne "usb") { continue }
                # Only now it is known that this step takes minutes. The square must not go back.
                $far = 0.94 * (Get-PanelCreep (($entry.At - $first.At).TotalSeconds / $usual))
                $usual = 165
                break
            }
        }
        $far = [Math]::Max($far, 0.94 * (Get-PanelCreep ($inStep / $usual)))
    }
    $far *= [Math]::Min(1.0, [Math]::Max(0.0, ($inStep - 0.48) / 0.5))

    $name = if ($id -in "wait", "apply" -and $a.noHdr) { "applyOff" } elseif ($id -eq "keys" -and $a.keys -eq "off") { "keysOff" } else { $id }
    $out = if ($a.was -eq "low") { "soft" } else { "stop" }
    $text = $words.stage[$name]
    $hold = if ($id -in "backup", "driver", "link", "again") { $words.hold[$out] } else { "" }
    $whole = [int][Math]::Floor($seconds)
    $meta = if ($limit -and -not $a.noHdr) { $words.meta.wait -f $beat.Round, [Math]::Min($whole, $limit), $limit }
    elseif ($beat.Round -and $id -in "link", "again") { $words.meta.round -f $beat.Round, $whole }
    else { $words.meta.sec -f $whole }

    # The rows above say what was really read, not what they usually say. What is not known yet stays empty.
    $ids = @(foreach ($entry in $course) { $entry.Id })
    $past = @{
        pic = if ($a.was -ne "low" -or (Test-PanelVideoProved $course)) { "pic" } else { "" }
        hdr = if ($a.noHdr) { "off" } elseif ("undo" -in $ids) { "lost" } elseif ("apply" -in $ids) { "" } elseif ("keys" -in $ids) { "lost" } else { "" }
    }
    $steps = Get-PanelSteps -Words $words -State $a -Course $course -StartedAt $startedAt -Run $Run
    @{
        kind = "running"; name = $id; step = $beat.Step; tone = "run"; word = $words.word.run; pct = $percent; f = $far
        title = $text[0]; desc = Join-PanelText $words ($text[1].Replace("{0}", $limit)) $hold; next = $null
        times = $steps.times; sums = $steps.sums; past = $past; meta = $meta
        used = Get-PanelSpan $words ($Now - $startedAt).TotalSeconds
        links = @(@{ label = $words.btn.log; do = "log" }, @{ label = $words.btn[$out]; do = "win:$out" })
        black = $Black; note = $words.win.note; round = $beat.Round
    }
}

# Returns the parts of the window's model that the last repair leaves behind: when each step began, how it went, how long it
# took and in which step it really stopped. What the repair does to tidy up does not count as a step.
function Get-StudioDisplayRepairLast {
    param([Parameter(Mandatory = $true)][hashtable]$State, $Progress, $Run, [string[]]$Ticks)

    $words = Get-PanelWords $State
    $course = Get-StudioDisplayRepairCourse $Progress
    if (-not $course.Count) { return @{ times = @(); sums = @(); used = ""; step = $null; rounds = [int]$Run.Rounds; ticks = $Ticks } }
    $startedAt = ConvertTo-PanelTime $Progress.StartedAt
    if (-not $startedAt) { $startedAt = $course[0].At }
    $endedAt = ConvertTo-PanelTime $Run.UpdatedAt
    if (-not $endedAt -or $endedAt -lt $startedAt) { $endedAt = $course[$course.Count - 1].At }
    $stopped = 0
    foreach ($beat in $course) { if ($beat.Id -notin "undo", "keys", "applyOff", "verify") { $stopped = $beat.Step } }
    $steps = Get-PanelSteps -Words $words -State $State -Course $course -StartedAt $startedAt -Run $Run -Ended $true -Sound ([int]$Run.ExitCode -eq 0 -or $Run.Reason -eq "Brightness")
    @{
        times = $steps.times; sums = $steps.sums; used = Get-PanelSpan $words ($endedAt - $startedAt).TotalSeconds
        step = $stopped; rounds = [int]$Run.Rounds; ticks = $Ticks
    }
}

# The model of a repair that is over. Text is the key of the words in need, which change with what has been tried.
function Get-PanelFinished {
    param([hashtable]$Words, [hashtable]$State, [string]$End, [string]$Text = $End, $Step, [int]$Act, [bool]$Hold, [hashtable]$Last)

    $itself = Test-PanelRepairsItself $State
    $ending = $studioDisplayPanelEnds[$Text]
    if (-not $ending) { $ending = $studioDisplayPanelEnds[$End] }
    $need = Get-PanelResultNeed $Words $State $Text $itself
    $meta = $Words.meta
    # A list of what to do already says it all, so the text below the heading only adds what a further repair is like.
    $again = $itself -and $Words.need[$Text].Count -gt 3
    $acts = $null
    if ($End -eq "replug") {
        $need = $need[0], (Join-PanelText $Words $need[1] $(if ($again) { $Words.actsMore })), $null
        $acts = if ($again) { $Words.actsAuto } else { $Words.acts }
    }
    $wordKey = switch ($End) {
        "cut" { "nodisplay" }
        "away" { switch ($Text) { "away" { "nodisplay" } "dark" { "dark" } "gone" { "gone" } default { "nopic" } } }
        "look" { "boot" }
        "bothAgain" { "both" }
        default { $End }
    }
    $right = if ($End -eq "failed") {
        if ($Last.used -and $Last.rounds -eq 2) { $meta.tried -f $Last.used } elseif ($Text -eq "failed") { $Last.used } else { "" }
    }
    elseif ($End -eq "replug") { if ($Hold) { $meta.hold } else { $meta.acts[$Act] } }
    elseif ($End -eq "away" -and $Text -ne "away") { if ($meta[$Text]) { $meta[$Text] } else { $meta.half } }
    elseif ($meta[$End] -is [string]) { $meta[$End] }
    else { "" }

    $links = @(@{ label = $Words.btn.log; do = "log" })
    if ($End -notin "cut", "away", "look", "unread", "mode") {
        # The main button of this one is the display settings already.
        $links += if ($ending[2][1] -eq "settings") { @{ label = $Words.btn.repairAgain; do = "win:repair" } } else { @{ label = $Words.btn.settings; do = "settings" } }
    }
    $buttons = foreach ($action in $ending[2], $ending[3]) { if ($action) { @{ label = $Words.btn[$action[0]]; do = $action[1]; plain = $action[2] } } else { $null } }
    $sums = $Last.sums
    if ($Text -eq "noLum" -and $sums) { $sums = @($sums); $sums[4] = $Words.sum.noLum }
    @{
        kind = if ($End -eq "done") { "done" } elseif ($ending[1] -eq "fail") { "failed" } else { "waiting" }
        name = $Text; step = if ($null -ne $Step) { $Step } else { $ending[0] }; tone = $ending[1]; word = $Words.word[$wordKey]
        title = $need[0]; desc = $need[1]; next = $need[2]; acts = $acts; act = $Act; ticks = $Last.ticks
        times = $Last.times; sums = $sums; used = $Last.used; pct = $null; f = 0; black = $false; note = ""; meta = $right
        links = $links; primary = $buttons[0]; second = $buttons[1]
    }
}

# Returns what the repair window shows: a running repair, a result that is not settled, or how the last one went. A question
# stands in the present step. Live comes from Get-StudioDisplayRepairLive, Last from Get-StudioDisplayRepairLast.
function Get-StudioDisplayRepairWindowModel {
    param([Parameter(Mandatory = $true)][hashtable]$State, [hashtable]$Live, [hashtable]$Last)

    $a = $State
    $words = Get-PanelWords $a
    $kind = Get-StudioDisplayPanelKind $a
    $out = $a.cable -ne "in"
    $dark = $a.cable -eq "dark"
    $low = $a.pic -in "low", "soft"
    $bad = $a.pic -ne "ok" -or $a.hdr -eq "lost"
    $common = @{ Words = $words; State = $a; Last = if ($Last) { $Last } else { @{} } }
    $stopped = if ($null -ne $Last.step) { $Last.step } else { $a.step } # where the last repair stopped

    if ($a.run) {
        if ($Live) { $m = $Live.Clone() }
        else {
            $m = @{
                kind = "running"; name = "check"; step = 0; tone = "run"; word = $words.word.run; pct = 2; f = 0; times = @(); sums = @()
                title = $words.stage.check[0]; desc = $words.stage.check[1]; next = $null; meta = $words.meta.sec -f 0; used = ""; note = $words.win.note
                links = @(@{ label = $words.btn.log; do = "log" }, @{ label = $words.btn.stop; do = "win:stop" })
            }
        }
        if ($a.other) {
            $need = Get-PanelNeed $words "other" $false
            Set-PanelKeys $m @{
                name = "other"; step = 1; title = $need[0]; desc = $need[1]; next = $need[2]; meta = $words.meta.other; pct = $null; f = 0; black = $false
                times = @(); sums = @(); links = @($m.links | Where-Object { $_.do -eq "log" })
            }
        }
        elseif ($a.ending) {
            $name = if ($a.ending -eq "soft") { "softing" } else { "ending" }
            $need = Get-PanelNeed $words $name $false
            Set-PanelKeys $m @{
                name = $name; word = $words.word[$name]; title = $need[0]; desc = $need[1]; next = $need[2]; meta = $words.meta.ending; pct = $null; black = $false
                note = $words.win.endNote; links = @($m.links | Where-Object { $_.do -eq "log" })
            }
        }
        elseif ($a.stuck) {
            $need = Get-PanelNeed $words "stuck" $false
            Set-PanelKeys $m @{
                name = "stuck"; kind = "waiting"; tone = "act"; word = $words.word.stuck; title = $need[0]; desc = $need[1]; next = $need[2]; meta = $words.meta.stuck
                pct = $null; black = $false; primary = @{ label = $words.btn.stop; do = "win:stop" }; links = @($m.links | Where-Object { $_.do -ne "win:stop" })
            }
        }
    }
    elseif ($kind -eq "boot" -and ($a.res -ne "replug" -or $a.busy -eq "boot")) { $m = Get-PanelFinished @common -End look -Step $(if ($a.res -eq "cut") { $stopped } else { 1 }) }
    elseif ($kind -eq "unread") { $m = Get-PanelFinished @common -End unread }
    elseif ($out -and ($dark -or $a.res -notin "cut", "replug")) {
        $text = if ($dark) { "dark" } elseif ($a.miss -eq "soft") { "softBad" } elseif ($a.miss -eq "nopic") { "gone" } elseif ($a.cable -eq "half") { "half" } else { "away" }
        $step = if ($dark -or $a.miss -eq "nopic") { 1 } elseif ($a.res) { $studioDisplayPanelEnds[$a.res][0] } elseif ($a.miss -eq "soft") { $stopped } else { 2 }
        $m = Get-PanelFinished @common -End away -Text $text -Step $step
    }
    elseif ($a.res) {
        # With HDR off by the user, only the backlight can be missing. That stops where the settings are restored.
        $step = if ($a.res -eq "cut") { $stopped } elseif ($a.noHdr -and $a.pic -eq "ok" -and $a.res -in "replug", "reboot", "failed") { 3 }
        elseif ($a.res -eq "broken" -and ($a.real -or $null -ne $Last.step)) { $stopped }
        $act = if ($out) { [int]$a.gone } elseif ($kind -eq "boot") { 2 } else { 0 }
        $m = Get-PanelFinished @common -End $a.res -Text (Get-StudioDisplayPanelNeedKey $a) -Step $step -Act $act -Hold ($out -and -not $a.gone)
    }
    elseif ($bad) {
        # The simple picture is what the user has chosen instead of the repair, so it is what counts.
        if ($a.last -eq "halt" -and $a.pic -ne "soft") { $m = Get-PanelFinished @common -End halt -Step $stopped }
        elseif ($low) { $m = Get-PanelFinished @common -End $a.pic -Text $(if ($a.pic -eq "low" -and $a.noHdr) { "lowOff" } else { $a.pic }) }
        elseif ($a.hdr -eq "lost") { $m = Get-PanelFinished @common -End lost -Text $(if ($a.calm) { "lostCalm" } else { "lost" }) }
        else { $m = Get-PanelFinished @common -End mode }
    }
    # With HDR off and no backlight, neither the slider nor the keys work, so this is no complete repair.
    elseif (-not $a.lum -and $a.hdr -ne "on") { $m = Get-PanelFinished @common -End noLumOff }
    else { $m = Get-PanelFinished @common -End "done" -Text $(if (-not $a.lum) { "noLum" } elseif ($a.noHdr) { "doneOff" } else { "done" }) }

    if ($a.res -eq "replug" -and $out -and -not $dark -and $kind -ne "boot") { Set-PanelKeys $m @{ primary = $null; second = $null; note = $words.win.outNote } }
    if ($a.calm -and -not $a.run -and ($bad -or $m.name -eq "noLumOff") -and -not $out) {
        # The user puts up with it: the words and the buttons stay, but nothing presses any more.
        $rest = @($m.primary, $m.second | Where-Object { $_ -and $_.do -ne "accept" })
        Set-PanelKeys $m @{
            tone = "calm"; word = $words.word[(Get-StudioDisplayPanelWordKey $a $kind)]
            primary = $rest[0]; second = $rest[1]
        }
    }
    $question = if ($a.at -eq "win") { Get-StudioDisplayPanelAsk $a }
    if ($question) {
        Set-PanelKeys $m @{
            name = "ask:$($a.ask)$($a.miss)"; asking = $true; title = $question.title; desc = $question.text; next = $null; acts = $null
            primary = $question.yes; second = $question.no
        }
    }

    $m.lang = $a.lang
    $m.label = $words.win.title
    $m.shut = $words.win.close
    $m.aside = $words.win.aside
    $m.steps = $words.steps
    $said = $m.word + (Get-PanelGap $words $m.word) + (Get-PanelTold $words $m.title $m.desc $m.next)
    if ($m.acts) { for ($i = 0; $i -lt $m.acts.Count; $i++) { $said += (Get-PanelGap $words $said) + $words.actsWho[$i] + $words.sep + $m.acts[$i] } }
    $m.say = $said
    $m
}

function Set-PanelKeys {
    param([hashtable]$Table, [hashtable]$Change)
    foreach ($pair in $Change.GetEnumerator()) { $Table[$pair.Key] = $pair.Value }
}

# --- what a click changes

# What the interface remembers by itself. Everything else in a state comes from the facts.
function New-StudioDisplayPanelUi {
    @{
        panel = $false; win = $false; menu = 0; start = $false; ext = ""   # what is open
        row = ""; ask = ""; at = "panel"; why = $false                     # what is open in there
        uac = ""; busy = ""; miss = ""; leave = $false; note = ""
        lang = "zh-CN"
        Before = $null          # the part of the last state that came from the facts
        Handled = @{}           # the last request of every kind whose end has been shown
        Dismissed = ""          # the repair whose missing picture the user has answered
        Ticks = @("", "")       # when the cable came out and went in again, for the list of what to do
    }
}

$studioDisplayPanelOwn = "panel", "row", "ask", "at", "why", "menu", "win", "uac", "busy", "miss", "leave", "note", "ext", "start"

# Returns what a click, a key or an answer changes in what the interface remembers. The state is left as it is.
function Step-StudioDisplayPanelUi {
    param([Parameter(Mandatory = $true)][hashtable]$State, [Parameter(Mandatory = $true)][string]$Do)

    $a = $State
    $own = @{}
    foreach ($key in $studioDisplayPanelOwn) { $own[$key] = $a[$key] }
    # A question that is put away takes its explanation with it.
    $rest = if ($a.miss -in "uac", "gone") { "" } else { $a.miss }
    $shut = @{ panel = $false; row = ""; ask = ""; at = "panel"; why = $false; menu = 0; start = $false }
    $name, $value = $Do -split ":", 2

    switch -Regex ($Do) {
        '^row:' {
            Set-PanelKeys $own @{ row = if ($a.row -eq $value -or (Get-StudioDisplayPanelOpenRow $a) -eq $value) { "" } else { $value }; ask = ""; why = $false }
            break
        }
        '^icon$' { Set-PanelKeys $own $shut; if (-not $a.panel) { $own.panel = $true; if ($a.app -eq "off") { $own.busy = "boot" } }; break }
        '^(start|panel:open)$' { Set-PanelKeys $own $shut; $own.panel = $true; if ($a.app -eq "off") { $own.busy = "boot" }; break }
        '^icon:menu$' { Set-PanelKeys $own $shut; $own.menu = if ($a.menu) { 0 } else { 1 }; break }
        '^start:menu$' { Set-PanelKeys $own $shut; $own.start = -not $a.start; break }
        '^more$' { Set-PanelKeys $own $shut; $own.menu = 1; break }
        '^menu:more$' { $own.menu = if ($a.menu -eq 2) { 1 } else { 2 }; break }
        '^menu:back$' { $own.menu = 1; break }
        '^why$' { $own.why = -not $a.why; break }
        '^ask:no$' { Set-PanelKeys $own @{ ask = ""; at = "panel"; miss = $rest }; break }
        '^(ask|win):repair$' {
            if ($a.alone) {
                # Another display is in the way, and a repair would only say so again. Looking once more is all that helps.
                Set-PanelKeys $own @{ busy = "check"; miss = "" }
                break
            }
            Set-PanelKeys $own $shut
            Set-PanelKeys $own @{ $(if ($name -eq "win") { "win" } else { "panel" }) = $true; ask = "repair"; at = if ($name -eq "win") { "win" } else { "panel" }; miss = $rest }
            break
        }
        '^ask:(reboot|quit|stop)$' { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ panel = $true; ask = $value; miss = $rest }; break }
        '^win:(reboot|stop|soft)$' { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ win = $true; ask = $value; at = "win"; miss = $rest }; break }
        '^repair:go$' { $own.uac = "repair"; if ($a.busy -eq "bye") { $own.busy = ""; $own.leave = $false }; break }
        '^auto:allow$' { $own.uac = "auto"; break }
        '^uac:yes$' {
            $own.uac = ""
            if ($a.uac -ne "auto") { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ miss = ""; busy = ""; win = $true; note = "" } }
            break
        }
        '^uac:no$' { $own.uac = ""; if ($a.uac -notin "auto", "find") { $own.miss = "uac" }; break }
        '^accept$' {
            Set-PanelKeys $own @{ win = $false; row = ""; why = $false; ask = ""; at = "panel"; note = "" }
            if ($a.miss -in "quick", "nopic") { $own.miss = "" }
            break
        }
        '^(settings|log|folder)$' { Set-PanelKeys $own $shut; break } # They open in a window of their own.
        '^ext:close$' { $own.ext = ""; break }
        '^win:open$' { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ win = $true; note = "" }; break }
        '^win:close$' { $own.win = $false; if ($a.at -eq "win") { Set-PanelKeys $own @{ ask = ""; at = "panel"; miss = $rest } }; break }
        '^keys$' {
            if (Test-PanelKeysDead $a) { Set-PanelKeys $own @{ busy = "keys"; miss = ""; ask = ""; row = "" } }
            else { Set-PanelKeys $own @{ miss = ""; row = if ($a.panel) { "keys" } else { "" } } }
            break
        }
        '^keys:off$' { Set-PanelKeys $own @{ miss = ""; row = if ($a.panel) { "keys" } else { "" } }; if ($a.busy -eq "keys") { $own.busy = "" }; break }
        '^keys:start$' { Set-PanelKeys $own @{ busy = "keys"; miss = ""; ask = ""; row = "" }; break }
        '^lum:again$' { Set-PanelKeys $own @{ busy = "lum"; miss = "" }; break }
        '^hdr$' { Set-PanelKeys $own @{ busy = "hdr"; miss = "" }; break }
        '^look$' { Set-PanelKeys $own @{ busy = "check"; miss = "" }; break }
        '^find$' {
            Set-PanelKeys $own @{ busy = "find"; miss = ""; ask = ""; row = if ($a.cable -ne "in") { "" } else { "cable" } }
            if ($a.admin -eq $false) { $own.uac = "find" } # Windows asks first, and the panel must not close when the question gets the focus.
            break
        }
        '^only:go$' { Set-PanelKeys $own @{ busy = "only"; miss = "" }; break }
        '^only:both$' {
            $own.miss = ""
            if ($a.cable -eq "dark") { $own.busy = "only" }
            else { if ($a.busy -eq "only") { $own.busy = "" }; $own.row = if ($a.panel) { "keys" } else { "" } }
            break
        }
        '^only$' {
            $both = $a.only -eq "one"
            $busy = if ($a.run -or ($a.busy -and $a.busy -ne "only")) { $a.busy } elseif ($both -ne [bool]$a.both) { "only" } else { "" }
            Set-PanelKeys $own @{ miss = ""; busy = $busy; row = if ($a.panel) { "keys" } else { "" } }
            break
        }
        '^reboot:go$' { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ win = $false; note = ""; ext = ""; busy = "restart" }; break }
        '^quit:go$' { Set-PanelKeys $own $shut; Set-PanelKeys $own @{ win = $false; note = ""; busy = ""; miss = ""; leave = $false; uac = "" }; break }
        '^quit:later$' { Set-PanelKeys $own $shut; $own.leave = $true; break }
        '^quit:undo$' { $own.leave = $false; if ($a.busy -eq "bye") { $own.busy = "" }; break }
        '^(stop:go|soft:go|quit:stop)$' { Set-PanelKeys $own @{ ask = ""; at = "panel"; miss = ""; note = "" }; if ($Do -eq "quit:stop") { $own.leave = $true }; break }
        '^note:open$' {
            Set-PanelKeys $own $shut
            if ($a.note -in "soft", "back", "backOff", "first", "hung", "restarted") { $own.panel = $true } else { $own.win = $true }
            $own.note = ""
            break
        }
        '^note:close$' { $own.note = ""; break }
        '^away$' {
            Set-PanelKeys $own $shut
            if ($a.at -eq "win") { Set-PanelKeys $own @{ ask = $a.ask; at = "win" } } else { $own.miss = $rest }
            break
        }
        '^esc$' {
            # One step back, never more.
            if ($a.uac) { return (Step-StudioDisplayPanelUi -State $a -Do "uac:no") }
            if ($a.start) { $own.start = $false }
            elseif ($a.menu) { $own.menu = $a.menu - 1 }
            elseif ($a.panel) {
                if ($a.ask) { return (Step-StudioDisplayPanelUi -State $a -Do "ask:no") }
                elseif ($a.row) { $own.row = ""; $own.why = $false }
                elseif ($a.why) { $own.why = $false }
                else { Set-PanelKeys $own $shut }
            }
            elseif ($a.ext) { $own.ext = "" }
            elseif ($a.win) { if ($a.ask) { return (Step-StudioDisplayPanelUi -State $a -Do "ask:no") } else { $own.win = $false } }
            break
        }
        '^(auto|guard|lang:.*|step:\d+)$' { break }
        default { throw "The panel knows no action '$Do'." }
    }
    $own
}

# --- from the facts to a state

# 5K60; HDR on, or off by the user; with HDR off, the backlight must be readable, because the slider needs it.
function Test-StudioDisplayPanelGood {
    param($Display, [bool]$HdrOff)

    [bool]($Display.ModeKnown -and $Display.HdrKnown -and $Display.Current5K -and $Display.FiveK60Enumerated -and
        ($Display.HdrActive -or ($HdrOff -and $Display.BrightnessOk -ne $false)))
}

# Another external display is connected, so what is missing here can neither be switched nor repaired.
function Test-StudioDisplayPanelAlone {
    param($Connection, $Display, [bool]$HdrOff)

    if (-not $Display -or -not $Connection.StudioActive -or $Connection.CanSwitch) { return $false }
    $video = $Display.Current5K -and $Display.FiveK60Enumerated
    if (-not $Connection.ExternalOnly) { return [bool](-not $video -or ($Display.HdrUnsupported -and -not $HdrOff)) }
    # Lit alone, 5K60 can still be repaired. Only the rebuild for HDR needs the other display gone.
    [bool]($video -and $Display.HdrUnsupported -and -not $HdrOff)
}

# Returns the result of the last repair that is still to be settled, before what has been tried is looked at. An empty
# string: the state follows from what is read.
function Get-PanelResult {
    param([hashtable]$Facts, [hashtable]$State)

    $settings = $Facts.Settings
    $trouble = $settings.TroubleSince
    if ($Facts.Stage -eq "RepairLimit") { return "limit" }
    if ($Facts.Interrupted -and $Facts.Interrupted -gt $trouble) { return "brokenBoot" }
    $result = $Facts.Result
    if (-not $result -or $trouble -eq [DateTime]::MinValue -or $result.UpdatedAt -le $trouble -or [int]$result.ExitCode -eq 0) { return "" }
    # What the user has ended counts as ended, unless the settings could not be written back.
    if ($result.EndedByUser -and $result.Reason -ne "RestoreIncomplete") { return "" }
    $connection = $Facts.Connection
    switch ($result.Reason) {
        { $_ -in "ProbeUnreadable", "Unplugged", "Cancelled", "Busy", "Brightness" } { "" }
        "Hdr" {
            # With the lid open, the second round tries one more way. HDR has come back without it as well, so nobody has to
            # open it; it is only mentioned. Once it is open, the repair is worth another try.
            $lid = $result.NoPanel -and $Facts.LidPresent
            $State.lid = $lid -and -not [int]$connection.AvailableInternalTargetCount
            if ($Facts.Display.HdrSupported) { "turnon" }
            elseif ($lid -and -not $State.lid) { "" }
            elseif ([int]$result.Rounds) { "failed" }
            else { "replug" }
        }
        "RestartRequired" { if ([int]$result.ExitCode -eq 5 -and $State.hdr -eq "on") { "" } else { "reboot" } }
        "Video" { if ($State.pic -eq "ok") { "" } else { "no5k" } } # Windows can offer 5K60 again a moment after the repair.
        "LayoutChanged" {
            if (-not $result.ByUser) { "" }
            elseif ($connection.InternalActive -and $connection.StudioActive -and $connection.CanSwitch) { "bothAgain" }
            elseif ($connection.InternalActive -or $connection.ExternalOnly) { "broken" }
            else { "broken" }
        }
        default { "broken" }
    }
}

# Returns what was missing when a repair began. If nobody has kept it, its course tells: only for HDR the link is rebuilt in
# rounds, which are counted.
function Get-PanelMissing {
    param([hashtable]$Repair)

    if ($Repair.Missing) { return $Repair.Missing }
    foreach ($entry in @($Repair.Progress.History)) {
        if ($entry.StageId -in "driver", "link") { return $(if ([int]$entry.Round) { "Hdr" } else { "Video" }) }
    }
    "Hdr"
}

# Works out the part of a state that comes from the facts. What cannot be read for a moment stays as it was last shown.
function Get-PanelFactState {
    param([hashtable]$Facts, [hashtable]$Before, [string]$Dismissed)

    $f = $Facts
    $connection = $f.Connection
    $display = $f.Display
    $settings = $f.Settings
    $repair = $f.Repair
    $now = $f.Now
    $never = [DateTime]::MinValue
    $a = @{
        app = "on"; real = $true
        cable = "in"; gone = $false; fresh = $false; both = $false; pair = $false; pic = "ok"; hdr = "on"; lum = $true
        only = switch ($settings.LitDisplays) { "One" { "one" } "Both" { "both" } default { "" } }
        noHdr = [bool]$settings.HdrOffByUser; guard = [bool]$settings.ScreenshotGuard; auto = [bool]$settings.AutoRepair
        perm = $f.Permission -ne $false; admin = [bool]$f.Admin; spent = [bool]$f.TriesSpent
        keys = if (-not $settings.BrightnessKeys) { "off" } elseif ($f.Services -or -not ($f.ServicesFailed -or $f.KeysAskedAt -gt $never)) { "on" } else { "dead" }
        blind = $false; run = ""; other = $false; stuck = $false; ending = ""; was = "lost"; step = 1; res = ""; usb = $false; last = ""
        tried = @($(if ($settings.FailedRepairs -ge 2) { "repair" }), $(if ($settings.TriedReplug) { "replug" }), $(if ($settings.TriedReboot) { "reboot" }) | Where-Object { $_ })
        calm = [bool]$f.Accepted; busy = ""; miss = ""; alone = $false; fixed = $false; shut = $false; asked = $false; unlisted = $false; lid = $false
        keyStep = if ($settings.KeyStep) { $settings.KeyStep } else { 5 }
        hz = if ($f.Mode.RefreshRate) { "$($f.Mode.RefreshRate)" } else { "60" }
        # In 5K it is the refresh rate that is too low, so it is named as well.
        picture = if ($f.Mode.Width) { "$($f.Mode.Width) × $($f.Mode.Height)$(if ($f.Mode.Width -ge 5120 -and $f.Mode.RefreshRate -lt 59) { " · $($f.Mode.RefreshRate) Hz" })" } else { "2560 × 1440" }
        lapNone = $f.InternalExists -eq $false; lapLit = $null; lapHold = [bool]$f.InternalHeld; lapBad = [bool]$f.InternalUnread
    }
    if (-not $a.lapNone -and $connection.Known) { $a.lapLit = [bool]$connection.InternalActive }
    if ($settings.AutoRepair -and $settings.Unreadable) { $a.spent = $true }

    $unread = if ($f.UnreadSince -gt $never) { ($now - $f.UnreadSince).TotalSeconds } else { -1 }
    $long = $unread -ge 10
    $asked = $f.OnlyAsked -gt $never -and $connection.Known -and $connection.StudioAvailable

    # What the last readings say. Where one is missing, the last one that was shown stays.
    if ($display -and $display.ModeKnown -and $display.HdrKnown) {
        $video = $display.Current5K -and $display.FiveK60Enumerated
        $a.pic = if ($video) { "ok" } elseif ($f.Accepted -eq "Fallback") { "soft" }
        elseif ($f.Accepted -eq "Mode" -or ($f.VideoWorked -and $display.FiveK60Enumerated -and -not $display.Current5K)) { "mode" } else { "low" }
        $a.unlisted = $a.pic -eq "low" -and $display.Current5K -and -not $display.FiveK60Enumerated -and $f.Mode.RefreshRate -ge 59
        $a.hdr = if ($display.HdrActive) { "on" } elseif ($settings.HdrOffByUser) { "off" } else { "lost" }
        $a.shut = $a.hdr -eq "lost" -and [bool]$display.HdrSupported
    }
    elseif ($Before) { $a.pic = $Before.pic; $a.hdr = $Before.hdr; $a.shut = $Before.shut; $a.unlisted = $Before.unlisted }
    $a.lum = if ($display -and $null -ne $display.BrightnessOk) { [bool]$display.BrightnessOk } elseif ($Before) { $Before.lum } else { $true }
    if ($connection.Known) {
        $a.both = [bool]($connection.InternalActive -and $connection.StudioActive)
        $a.fixed = $a.both -and -not $connection.CanSwitch
        $a.cable = if ($connection.StudioActive) { "in" } elseif ($connection.StudioAvailable) { "dark" } elseif ($connection.UsbPresent) { "half" }
        elseif ($connection.UsbPresent -eq $false) { "out" } elseif ($Before) { $Before.cable } else { "in" }
        if ($a.cable -ne "in") { $a.pair = [bool]$f.PairBefore -and $settings.LitDisplays -ne "One" }
    }
    elseif ($Before) { $a.both = $Before.both; $a.fixed = $Before.fixed; $a.cable = $Before.cable }
    $a.gone = $a.cable -eq "out" -and $f.OutSince -gt $never -and ($now - $f.OutSince).TotalSeconds -ge 3
    if ($f.KeysAskedAt -gt $never -and -not $f.Services) {
        if (($now - $f.KeysAskedAt).TotalSeconds -lt 10) { $a.busy = "keys" } else { $a.miss = "keys" }
    }

    # The last repair, as far as it belongs to this trouble.
    $result = $f.Result
    $counts = $result -and $settings.TroubleSince -gt $never -and $result.UpdatedAt -gt $settings.TroubleSince
    if ($counts) {
        $a.last = if ($result.EndedByUser -and $result.Reason -ne "RestoreIncomplete") { "halt" } elseif ($result.Reason -eq "Brightness") { "dim" } else { "one" }
    }
    $id = if ($result) { "$($result.LogPath)$($result.StartedAt)" } else { "" }
    $a.resultId = $id
    $past = if ($repair) { $repair } else { $result }
    if ($past) {
        $a.was = switch (Get-PanelMissing $past) { "Video" { "low" } "Brightness" { "dim" } default { "lost" } }
        $a.hadHdr = [bool]$past.HadHdr
    }

    # 1. A repair. Nothing else is looked at meanwhile, because it switches the display off and on itself.
    if ($repair) {
        $between = $repair.Series -and -not ($repair.Running -or $repair.Starting -or $repair.Ending)
        $settling = $repair.SettlingSince -gt $never -and ($now - $repair.SettlingSince).TotalSeconds -lt 10 -and (-not $connection.Known -or $connection.StudioActive -or $f.Samples -lt 2)
        if ($between) { $show = $settling -or ($connection.StudioActive -and -not $long -and -not (Test-StudioDisplayPanelAlone $connection $display $a.noHdr)) }
        else { $show = $repair.Running -or $repair.Starting -or $repair.Ending -or $repair.Foreign -or $settling }
        if ($show) {
            $a.run = "one"
            $a.other = [bool]$repair.Foreign
            $a.ending = switch ($repair.Ending) { "Stop" { "stop" } "Fallback" { "soft" } default { "" } }
            $a.stuck = [bool]$repair.Stuck -and -not $a.ending
            $a.busy = ""
            $a.miss = ""
            return $a
        }
    }
    if ($f.Restarting) { $a.busy = "restart"; return $a }
    if (-not $connection) { $a.busy = "boot"; return $a }

    # Windows reports a change of the displays piece by piece. Until it says the same twice, nothing is concluded.
    if ($connection.Known -and $f.Samples -lt 2) { return (Get-PanelKeptState $a $Before) }

    # The user has just asked for the XDR as the only display.
    if ($f.Scanning) { $a.busy = "find" }
    if ($asked) {
        if ($a.cable -eq "dark" -or $a.both) { $a.busy = "only"; $a.only = "one"; $a.asked = $true; return $a }
        return (Get-PanelKeptState $a $Before)
    }
    if ($f.Requests.Layout.State -eq "Running" -and $f.Requests.Layout.Goal -eq "Both") { $a.busy = "only" }

    # 2. The tray is still at work on it by itself, so nothing is asked of the user yet.
    $round = ($now - $f.RoundStartedAt).TotalSeconds
    $new = $display -and $f.DisplayAt -gt $f.RoundStartedAt -and $f.DisplayAt -gt $f.RepairEndedAt
    if (-not $long) {
        $checking = $f.Stage -eq "SwitchingHdrOn"
        if (-not $checking -and $round -lt 45 -and $f.RepairEndedAt -lt $f.RoundStartedAt) {
            $checking = ($connection.StudioActive -and -not $new) -or $f.Stage -in "Checking", "Settling", "SwitchingLayout" -or
                ($f.Stage -eq "SeveralDisplays" -and $f.Action -eq "Wait" -and $display -and $round -lt 30 -and -not (Test-StudioDisplayPanelGood $display $a.noHdr))
        }
        if ($checking) { $a.busy = "check"; return $a }
    }

    # 3. The display is not lit.
    $failedSwitch = $f.Stage -eq "LayoutSwitchFailed"
    if ($connection.Known -and -not $connection.StudioActive) {
        if ($null -eq $connection.UsbPresent -and -not $connection.StudioAvailable) {
            if ($long) { $a.blind = $true; $a.cable = "in"; return $a }
            return (Get-PanelKeptState $a $Before)
        }
        if ($a.cable -eq "dark") { if ($failedSwitch -or $f.Requests.Layout.State -eq "Failed") { $a.miss = "only" } }
        elseif ($f.SoftFailedAt -gt $never) { if ("soft$($f.SoftFailedAt.Ticks)" -ne $Dismissed) { $a.miss = "soft" } }
        elseif ($counts -and $id -ne $Dismissed) {
            if ($a.cable -eq "half" -and $result.ByUser -and $result.Reason -eq "LayoutChanged" -and -not $a.calm) { $a.miss = "nopic" }
            elseif ($result.Reason -eq "Unplugged") { $a.res = "cut" }
        }
        if (-not $a.res -and -not $a.miss -and $Before.res -eq "replug") { $a.res = "replug"; $a.usb = $Before.usb } # The user is doing what was asked.
        if ($a.cable -eq "dark" -and $a.miss -ne "only" -and $a.busy -eq "keys") { $a.busy = "" }
        return $a
    }

    # 4. Windows does not answer.
    if ($long) { $a.blind = $true; return $a }
    if ($unread -ge 0) { return (Get-PanelKeptState $a $Before) }
    $canAsk = $a.both -and $connection.CanSwitch -and $settings.LitDisplays -eq "One"
    if ($canAsk -and $f.Stage -eq "SwitchingLayout") { $a.busy = "only" }
    elseif ($canAsk -and $failedSwitch) { $a.miss = "only" }
    if (-not $display) { if ($a.busy -eq "only" -or $a.miss -eq "only") { return $a }; return (Get-PanelKeptState $a $Before) }

    # 5. Another display is in the way, or the last repair left something to do.
    $good = Test-StudioDisplayPanelGood $display $a.noHdr
    if (-not $f.Accepted -and (Test-StudioDisplayPanelAlone $connection $display $a.noHdr)) {
        $a.res = "multi"
        $a.alone = $true
        return $a
    }
    if (-not $good) {
        $raw = Get-PanelResult $f $a
        if ($raw -eq "brokenBoot") { $raw = "broken"; $a.miss = "boot" }
        elseif ($raw -eq "bothAgain" -or $raw -eq "limit") { $a.res = $raw }
        if ($raw -and -not $a.res) {
            $a.usb = $raw -eq "reboot"
            $a.res = Get-StudioDisplayPanelVerdict -Result $raw -Tried $a.tried
        }
        # HDR is there and only not switched on. No repair helps better than the switch in Windows' settings.
        if (-not $a.res -and $a.pic -eq "ok" -and $a.shut) { $a.res = "turnon" }
    }
    $a
}

# Keeps on show what was shown last, with the switches as they are now.
function Get-PanelKeptState {
    param([hashtable]$New, [hashtable]$Before)

    if (-not $Before) { $New.busy = "boot"; return $New }
    if ($Before.run) { $New.busy = "check"; return $New } # The repair is over, and nothing has been read since.
    $kept = $Before.Clone()
    foreach ($key in "only", "noHdr", "guard", "auto", "perm", "keys", "keyStep", "tried", "calm", "admin", "spent", "hz", "picture", "resultId") { $kept[$key] = $New[$key] }
    if ($New.busy -eq "find" -or $kept.busy -eq "find") { $kept.busy = $New.busy }
    if ($New.only -ne $Before.only -and $kept.both) { $kept.busy = "only"; $kept.asked = $New.only -eq "one" }
    $kept
}

# Turns the facts into the state that everything is drawn from. It also brings the interface's memory up to date: what was
# asked for and has ended, and what no longer fits because the cable, the repair or the picture has changed.
function Get-StudioDisplayPanelState {
    param([Parameter(Mandatory = $true)][hashtable]$Facts, [Parameter(Mandatory = $true)][hashtable]$Ui)

    $before = $Ui.Before
    $a = Get-PanelFactState -Facts $Facts -Before $before -Dismissed $Ui.Dismissed
    if ($before) { Update-PanelMemory -Ui $Ui -Before $before -New $a -Facts $Facts }
    if ($Facts.Scanning -and $Ui.uac -eq "find") { $Ui.uac = "" } # Windows was told yes, and the search is under way.
    Update-PanelRequests -Ui $Ui -Requests $Facts.Requests -Cable $a.cable
    if ($a.busy -eq "find" -and ($before.miss -in "nopic", "soft" -or $before.res -eq "cut")) {
        # The user has answered it. What the search finds is what counts from now on.
        $Ui.Dismissed = if ($before.miss -eq "soft") { "soft$($Facts.SoftFailedAt.Ticks)" } else { $a.resultId }
        $a = Get-PanelFactState -Facts $Facts -Before $before -Dismissed $Ui.Dismissed
    }
    $Ui.Before = $a.Clone()

    # One place says what has just failed. What the facts show counts more than the answer to an earlier click.
    $state = $a
    foreach ($key in "panel", "row", "ask", "at", "why", "menu", "win", "uac", "leave", "note", "ext", "start", "lang") { $state[$key] = $Ui[$key] }
    if ($Ui.miss -in "uac", "gone" -and $Ui.ask -eq "repair") { $state.miss = $Ui.miss; $state.reason = $Ui.Reason }
    elseif ($Ui.miss -eq "find" -and $a.cable -ne "in") { $state.miss = "find" }
    elseif (-not $state.miss) { $state.miss = $Ui.miss }
    if (-not $state.busy) { $state.busy = $Ui.busy }
    $state
}

# What the outside changes in the interface's memory.
function Update-PanelMemory {
    param([hashtable]$Ui, [hashtable]$Before, [hashtable]$New, [hashtable]$Facts)

    $clock = $Facts.Now.ToString("HH:mm", [Globalization.CultureInfo]::InvariantCulture)
    if ($Before.cable -ne $New.cable) {
        Set-PanelKeys $Ui @{ row = ""; why = $false; miss = ""; at = "panel"; ask = if ($Ui.ask -eq "quit") { "quit" } else { "" } }
        if ($New.cable -eq "in") {
            $Ui.Ticks[1] = $clock
            # Back too soon: Windows has not noticed that the cable was out, so this does not count as connecting it again.
            if ($Before.cable -eq "out" -and $Before.res -eq "replug" -and "replug" -notin $New.tried -and -not $New.calm) { $Ui.miss = "quick" }
        }
        else { $Ui.leave = $false; if ($New.cable -eq "out") { $Ui.Ticks = @($clock, "") } }
    }
    elseif ($New.pic -ne $Before.pic -or $New.hdr -ne $Before.hdr) {
        if (-not $New.run) { $Ui.miss = "" }
        if ($New.pic -ne "ok" -or $New.hdr -eq "lost") { $Ui.row = "" }
        if ($New.pic -eq "soft") { $Ui.win = $false } # The repair window has nothing more to say. A notice tells the rest.
    }
    if ($New.run -and -not $Before.run) {
        Set-PanelKeys $Ui @{ row = ""; ask = ""; at = "panel"; why = $false; miss = ""; busy = "" }
        # Whether it is still starting must not matter: a quick one is at work before the tray looks for the first time.
        if ($Facts.Repair.ByUser -and $Facts.Repair.Launched -and -not $New.other) { $Ui.win = $true; $Ui.panel = $false; $Ui.menu = 0 }
    }
    elseif ($Before.run -and -not $New.run) { Set-PanelKeys $Ui @{ ask = if ($Ui.ask -eq "quit") { "quit" } else { "" }; at = "panel"; miss = "" } }

    # A question whose reason has gone goes, too.
    $gone = switch ($Ui.ask) {
        "stop" { -not $New.run -or $New.ending -or ($Before.stuck -and -not $New.stuck -and $Ui.at -eq "panel") }
        "soft" { -not $New.run -or [bool]$New.ending }
        "reboot" { $New.res -ne "reboot" }
        "repair" { $New.cable -ne "in" -or [bool]$New.run }
        default { $false }
    }
    if ($gone) { $Ui.ask = ""; $Ui.at = "panel" }
}

# Turns requests that have ended into what the interface says about them. A request is a table with Id, Goal, State and Reason.
function Update-PanelRequests {
    param([hashtable]$Ui, $Requests, [string]$Cable)

    $Ui.busy = ""
    if (-not $Requests) { return }
    foreach ($name in "Lum", "Hdr") { if ($Requests[$name].State -eq "Running") { $Ui.busy = $name.ToLowerInvariant() } }
    if ($Requests.Scan.State -eq "Running") { $Ui.busy = "find" }
    foreach ($name in "Repair", "Permission", "Lum", "Hdr", "Scan") {
        $request = $Requests[$name]
        if (-not $request -or $request.State -eq "Running" -or $Ui.Handled[$name] -eq $request.Id) { continue }
        $Ui.Handled[$name] = $request.Id
        $worked = $request.State -eq "Done"
        switch ($name) {
            "Repair" {
                $Ui.uac = ""
                if ($request.State -eq "Refused") { $Ui.miss = "uac" }
                elseif ($request.State -in "Missing", "Failed") { $Ui.miss = "gone"; $Ui.Reason = $request.Reason }
            }
            "Permission" { $Ui.uac = "" }
            "Lum" { if (-not $worked) { $Ui.miss = "lum" } }
            "Hdr" { if (-not $worked) { $Ui.miss = "hdr" } }
            "Scan" {
                if ($Ui.uac -eq "find") { $Ui.uac = "" }
                # If the user has said no, or it could not begin, nobody has looked, and there is no result.
                if ($request.State -in "Refused", "Foreign", "Missing" -or $request.Reason) { continue }
                if ($Cable -eq "in") { $Ui.miss = "found" } elseif ($Cable -eq "out" -or -not $worked) { $Ui.miss = "find" }
            }
        }
    }
}

# --- the hint, the tooltip and the notices

# The hint that a brightness key brings up. To is the new percentage, or -1 if it could not be set. Source is the kind of
# brightness that the key has changed, sdr or back; without it, the one that the slider of the panel sets.
function Get-StudioDisplayPanelHintModel {
    param([Parameter(Mandatory = $true)][hashtable]$State, [int]$To, [string]$Source)

    $words = Get-PanelWords $State
    $bad = $To -lt 0
    $value = if ($bad) { $words.hud.bad } else { "$To$($words.unit)" }
    if (-not $Source) { $Source = if ($State.hdr -eq "on") { "sdr" } else { "back" } }
    @{
        name = $words.bright.ext; label = $words.bright[$Source]; value = $value; share = if ($bad) { 0.0 } else { $To / 100 }; bad = $bad
        say = "$($words.bright.ext)$($words.comma)$value"; lang = $State.lang
    }
}

# The guide that shows where the icon is. Out: it stands on the taskbar and not behind the ^, where Windows puts a new one.
function Get-StudioDisplayPanelGuideModel {
    param([Parameter(Mandatory = $true)][hashtable]$State, [bool]$Out)

    $words = Get-PanelWords $State
    $title, $text = $words.guide.$(if ($Out) { "out" } else { "in" })
    @{ title = $title; text = $text; act = $words.guide.ok; icon = Get-StudioDisplayPanelIconKey $State; say = Get-PanelTold $words $title $text; lang = $State.lang }
}

# Windows allows 63 characters.
function Get-StudioDisplayPanelTooltip {
    param([Parameter(Mandatory = $true)][hashtable]$State)

    $words = Get-PanelWords $State
    $kind = Get-StudioDisplayPanelKind $State
    $text = "Studio Display`n$(Get-PanelLine $State $words $kind (Get-StudioDisplayPanelWordKey $State $kind))"
    if ($text.Length -gt 63) { $text = $text.Substring(0, 62) + "…" }
    $text
}

# Returns the key of the notice for something that has just happened, or nothing. AutoStart: an automatic repair begins.
# Result: a repair, or a series of them, is over. Back: everything works again without a repair. Stuck, Soft, SoftBad and
# First say it themselves.
function Get-StudioDisplayPanelNotice {
    param([Parameter(Mandatory = $true)][ValidateSet("AutoStart", "Result", "Ended", "Back", "Stuck", "Soft", "SoftBad", "First")][string]$Happened, [Parameter(Mandatory = $true)][hashtable]$State)

    $a = $State
    switch ($Happened) {
        "AutoStart" { "auto" }
        "Stuck" { "stuck" }
        "Soft" { "soft" }
        "SoftBad" { "softBad" }
        "First" { "first" }
        "Ended" { switch (Get-StudioDisplayPanelKind $a) { { $_ -in "boot", "run" } { "" } "broken" { "broken" } default { "halt" } } } # by the user
        "Back" { if ($a.noHdr) { "backOff" } else { "back" } } # With HDR on, it says nothing about the backlight.
        "Result" {
            $kind = Get-StudioDisplayPanelKind $a
            switch ($kind) {
                { $_ -in "replug", "reboot", "multi", "turnon", "broken", "no5k", "limit" } { $kind }
                "bothAgain" { "broken" }
                "failed" { if ($a.pic -ne "ok") { "no5k" } elseif ($a.noHdr) { "noLumOff" } else { "failed" } }
                "nopic" { "gone" }
                "nolum" { "noLumOff" }
                { $_ -in "ok", "stopped", "both" } {
                    if ($a.last -eq "halt") { "halt" } elseif ($a.noHdr) { if ($a.lum) { "doneOff" } else { "noLumOff" } } elseif ($a.lum) { "done" } else { "noLum" }
                }
                { $_ -in "low", "plain" } { if ($a.last -eq "halt") { "halt" } elseif ($a.pic -ne "ok") { "no5k" } else { "failed" } }
            }
        }
    }
}

# Returns title and text of a notice. Click is false where the notice cannot be clicked.
function Get-StudioDisplayPanelNoticeText {
    param([Parameter(Mandatory = $true)][string]$Key, [Parameter(Mandatory = $true)][hashtable]$State, [bool]$Click = $true)

    $words = Get-PanelWords $State
    $title, $text = $words.note[$Key]
    if (-not $Click) { foreach ($pair in $words.noteClick.Split("|")) { $from, $to = $pair.Split("="); $text = $text.Replace($from, $to) } }
    [pscustomobject]@{ Title = $title; Text = $text }
}
