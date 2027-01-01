# The panel, the menu, the brightness hint and the guide to the icon. A view decides nothing: it draws a model of
# StudioDisplayPanelState.ps1 and reports what the user does as -Invoke {param($Do, $Value)}, such as row:hdr, ask:repair, esc or away.
#
#   Initialize-...   makes the window; call it when there is time, and Update-... once after it, so that opening is quick
#   Show-...         draws a model, puts the window in its place and gives it the keyboard
#   Update-...       draws another model, open or not; the focus stays on the same action
#   Hide-...         takes the window away
#   Test-...Shown
#
# Needs StudioDisplayTheme.ps1. Near is the icon's rectangle in pixels ([System.Drawing.Rectangle]); without it the window
# goes to the corner at the clock.

$studioDisplayPanelView = $null
$studioDisplayMenuView = $null
$studioDisplayHintView = $null
$studioDisplayGuideView = $null

# How long each part of the line takes, from the first row to the last: where it comes and where it goes.
$studioDisplayLineComes = 70, 72, 80, 98, 170
$studioDisplayLineGoes = 40, 40, 45, 50, 70

function Read-LookTemplates {
    param([string]$Name)

    if (-not $studioDisplayTheme.Templates) { $studioDisplayTheme.Templates = @{} }
    if (-not $studioDisplayTheme.Templates[$Name]) { $studioDisplayTheme.Templates[$Name] = Read-LookXaml $Name }
    $studioDisplayTheme.Templates[$Name]
}

# --- the panel

# Near: returns where the icon is now, because it can go to another screen while the panel is open.
function Initialize-StudioDisplayPanel {
    param([Parameter(Mandatory = $true)][scriptblock]$Invoke, [scriptblock]$Near)

    $templates = Read-LookTemplates "StudioDisplayPanel.xaml"
    $layer = New-LookLayer -Name "Panel" -Templates $templates -Invoke $Invoke -Draw { param($Layer) Set-PanelView $Layer $Layer.Model $true }
    $parts = $layer.Parts
    Add-LookShadow $layer $parts.Shadow 410 $true

    $layer.Rows = @(foreach ($index in 0..4) {
        $root = $templates["Row"].LoadContent()
        [void]$parts.Rows.Children.Add($root)
        $named = [StudioDisplayLook.Tree]::Named($root)
        if ($index -eq 4) {
            # The last part of the line goes on until it is the slider.
            $named.Line.Margin = [Windows.Thickness]::new(24, 19, 0, -73)
            $named.Dash.Margin = [Windows.Thickness]::new(25, 19, 0, -73)
        }
        $row = @{ Id = ""; State = ""; Cut = ""; Whole = $false; Under = $false; Can = $false; Open = $false; Keys = ""; Items = @(); Parts = $named }
        $named.Head.DataContext = $row
        $named.Head.add_MouseEnter({ Set-PanelUnderline $this.DataContext $false })
        $named.Head.add_MouseLeave({ Set-PanelUnderline $this.DataContext $false })
        [StudioDisplayLook.Motion]::Size($named.Under).ScaleX = 0
        $row
    })
    $layer.External = New-StudioDisplaySlider $layer "bright:external" "Level" 236 $parts.ExternalTrack $parts.ExternalNumber $parts.ExternalUnit
    $layer.Internal = New-StudioDisplaySlider $layer "bright:internal" "LevelSmall" 208 $parts.InternalTrack $parts.InternalNumber $parts.InternalUnit
    $layer.Levels = $layer.External, $layer.Internal
    Set-PanelWidth $layer 372
    $layer.Source = ""
    $layer.NoteKey = $null
    $layer.LinksKey = $null
    $layer.AskKey = ""
    $layer.AskedBy = ""
    # How much room the window has: that of the highest panel of all languages, with the fonts of the design. Highest is that
    # of each language, as far as it is higher than in Chinese and English; so much must fit on the screen.
    $layer.Tall = 748
    $layer.Highest = @{}

    Add-LookKeys $layer
    $layer.Window.add_PreviewKeyDown({ if ($_.Key -in "Up", "Down") { $_.Handled = Step-PanelRow $this.DataContext $(if ($_.Key -eq "Down") { 1 } else { -1 }) } })
    Add-LookAway $layer
    # The shadow catches clicks too, but it is not part of the panel.
    $layer.Window.add_MouseDown({ if (-not [StudioDisplayLook.Tree]::Inside($this.DataContext.Parts.Sheet, $_.OriginalSource)) { Send-LookDo $this.DataContext "away" } })
    [StudioDisplayLook.Native]::AddStyle($layer.Window, 0x80) # not in Alt+Tab
    $layer.FindNear = $Near
    [StudioDisplayLook.Native]::WatchScreens($layer.Window, { if ($studioDisplayPanelView.Shown) { Update-LookNear $studioDisplayPanelView; Set-PanelPlace $studioDisplayPanelView; & $studioDisplayPanelView.Draw $studioDisplayPanelView } })
    [Windows.Forms.Integration.ElementHost]::EnableModelessKeyboardInterop($layer.Window)
    $script:studioDisplayPanelView = $layer
}

function Test-StudioDisplayPanelShown { [bool]($studioDisplayPanelView -and $studioDisplayPanelView.Shown) }

# Returns whether the user has clicked beside the panel while it does not have the focus. No event tells that: Windows' question
# has taken the focus away, or Windows has never given it. To be asked again and again while the panel is open.
function Test-StudioDisplayPanelLeft {
    $layer = $studioDisplayPanelView
    $pressed = [StudioDisplayLook.Native]::Pressed()
    $was = $layer.Unfocused
    $layer.Unfocused = $layer.Shown -and -not $layer.Window.IsActive
    if (-not $pressed -or -not $was -or -not $layer.Unfocused) { return $false }
    $spot = [Windows.Forms.Cursor]::Position
    $edges = [StudioDisplayLook.Native]::Where($layer.Window)
    $spot.X -lt $edges.Left -or $spot.X -ge $edges.Right -or $spot.Y -lt $edges.Top -or $spot.Y -ge $edges.Bottom
}

# The icon can have moved to another screen.
function Update-LookNear {
    param([hashtable]$Layer)
    $near = if ($Layer.FindNear) { & $Layer.FindNear }
    if ($near -and $near.Width) { $Layer.Near = $near }
}

function Show-StudioDisplayPanel {
    param([Parameter(Mandatory = $true)][hashtable]$Model, $Near, [switch]$ByKeyboard)

    $layer = $studioDisplayPanelView
    if ($layer.Shown) { Update-StudioDisplayPanel -Model $Model; [void]$layer.Window.Activate(); return }
    $layer.Near = $Near
    Set-PanelPlace $layer
    $size = "$($layer.Wide) $(Get-PanelHighest $layer)"
    Set-PanelView $layer $Model $true
    if ("$($layer.Wide) $(Get-PanelHighest $layer)" -ne $size) { Set-PanelPlace $layer }
    $layer.Parts.Reveal.Clip = $null
    $slide = [StudioDisplayLook.Motion]::Shift($layer.Parts.Reveal)
    [StudioDisplayLook.Motion]::Stop($slide, [Windows.Media.TranslateTransform]::YProperty)
    $slide.Y = 0
    Show-LookLayer $layer $ByKeyboard -Place { param($Layer) Set-PanelPlace $Layer }
    Send-LookGreeting $layer $Model.say
    Set-LookFocus $layer (Get-PanelFirstStop $layer $Model)
    Start-PanelOpening $layer
}

function Update-StudioDisplayPanel {
    param([Parameter(Mandatory = $true)][hashtable]$Model)

    $layer = $studioDisplayPanelView
    if (-not $layer.Shown) {
        Set-PanelView $layer $Model $true
        if (-not $layer.Turn) { Open-PanelUnseen $layer }
        return
    }
    $before = $layer.Model
    $focused = Get-LookFocus $layer
    # It looks at the displays because they are changing, often before Windows has told the window.
    if ($Model.kind -ceq "boot" -and $before.kind -cne "boot") { [StudioDisplayLook.Motion]::Rest(0.5) }
    Set-PanelView $layer $Model $false
    Set-PanelFocus $layer $before $Model $focused
}

# The first opening takes several times as long as the ones after it. So it is done beforehand, when nobody waits for it:
# the window comes and goes again at once, clear as glass and without the focus.
function Open-PanelUnseen {
    param([hashtable]$Layer)

    $Layer.Turn++ # only once
    $window = $Layer.Window
    Set-PanelPlace $Layer
    $window.ShowActivated = $false
    $Layer.Stage.Opacity = 0
    try {
        $window.Show()
        Start-PanelOpening $Layer
    }
    finally {
        $window.Hide()
        $Layer.Stage.Opacity = 1
        $window.ShowActivated = $true
    }
}

function Hide-StudioDisplayPanel {
    Hide-LookLayer $studioDisplayPanelView {
        param($Layer, $Gone, $State)
        $sheet = $Layer.Parts.Reveal
        if (-not (Test-LookStill)) {
            Start-LookSlide $sheet 14.0 250 -Leaving
            Start-LookMotion $Layer.Stage ([Windows.UIElement]::OpacityProperty) 1.0 0.0 90 160 "Leave"
        }
        Start-LookReveal $sheet "Bottom" $Layer.Parts.Sheet.ActualHeight 250 -Cover -Then $Gone -State $State
    }
}

# 12 above the taskbar, its middle at the middle of the icon, but at least 12 from the edge of the screen.
function Set-PanelPlace {
    param([hashtable]$Layer)

    $screen = Get-LookScreen $Layer.Near
    $work = $screen.Work
    $wide = $Layer.Wide[0]
    $zoom = [Math]::Min((Get-LookTextScale), ($work.Height / $screen.Scale - 24) / (Get-PanelHighest $Layer))
    $unit = $zoom * $screen.Scale
    $right = $work.Right - 12 * $screen.Scale
    if ($screen.Found) { $right = [Math]::Min($right, $Layer.Near.Left + $Layer.Near.Width / 2 + $wide / 2 * $unit) }
    $right = [Math]::Max($right, $work.Left + $wide * $unit)
    Set-LookPlace $Layer $screen ($wide + 120) ($Layer.Tall + 72) $zoom ($right + 60 * $unit) $work.Bottom
}

# How wide the panel is. Side is what the band leaves of it; every width of a text and of a slider follows from that.
function Set-PanelWidth {
    param([hashtable]$Layer, [double]$Wide)

    if (-not (Set-LookSheets $Layer $Wide)) { return }
    $Layer.Side = $Wide - 90
    Set-LookLevelWidth $Layer.External ($Layer.Side - 46)
    Set-LookLevelWidth $Layer.Internal ($Layer.Side - 74)
    if ($Layer.Shown) { Set-PanelPlace $Layer }
}

# Draws a model. Still: without movements, because nobody sees it or because the opening shows them all.
function Set-PanelView {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    $parts = $Layer.Parts
    $fresh = Set-LookLanguage $Layer $Model.lang
    $words = $Layer.Words
    if ($fresh) {
        $Layer.NoteKey = $Layer.LinksKey = $null
        foreach ($row in $Layer.Rows) { $row.Keys = "" }
        # Where Windows' own names for things are long, everything beside the band gets more room.
        Set-PanelWidth $Layer $(if ($words.wide) { 396 } else { 372 })
    }
    Set-LookBand $Layer $Model $words $false $Still
    $come = Set-PanelRows $Layer $Model $Still

    # The external display.
    $bright = $Model.bright
    $external = $Layer.External
    if ($Layer.Source -ne $bright.src) {
        # Its two kinds of brightness are two values. A drag that began with the other one is worth nothing now.
        if ($external.Drag) { Stop-LookLevelDrag $external -Void }
        $Layer.Source = $bright.src
        $external.On = $false
    }
    $comma = $words.comma
    Set-LookText $parts.ExternalName $bright.name
    Set-LookText $parts.ExternalKind $bright.label
    [Windows.Automation.AutomationProperties]::SetName($external.Slider, $bright.name + $comma + $bright.say)
    $was = $external.On
    if (-not $external.Drag -or -not $bright.on) { Set-LookLevel $external $(if ($bright.on) { $bright.percent }) (-not $Still) }
    if ($external.On -and -not $was -and -not $Still) { Start-LookReach $external $come 380 }
    Set-PanelNote $Layer $(if ($bright.bad) { $words.hud.bad } else { $bright.note }) $bright.act $Still

    # The built-in panel. Its own level is known while it is dark, but it cannot be changed then.
    $inner = $Model.inner
    $internal = $Layer.Internal
    $parts.Inner.Visibility = if ($inner.exists -eq $false) { "Collapsed" } else { "Visible" }
    $note = if ($inner.bad) { $words.hud.bad } else { $inner.note }
    Set-LookText $parts.InternalName $inner.name
    Set-LookText $parts.InternalNote $note
    [Windows.Automation.AutomationProperties]::SetName($internal.Slider, $inner.name + $comma + $inner.label + $(if ($note) { $comma + $note }))
    $internal.Levels = $inner.levels
    if (-not $internal.Drag -or -not $inner.on) { Set-LookLevel $internal $(if ($inner.known) { $inner.percent }) (-not $Still) $inner.on }
    # Where there is no slider, the name says all of it; a slider that is only switched off would tell its last value.
    $level = if ($null -ne $internal.Percent) { "$($internal.Percent)$($words.unit)" } else { "" }
    [Windows.Automation.AutomationProperties]::SetName($parts.InternalName, $(if ($internal.On) { $inner.name } else { (@($inner.name, $inner.label, $level, $note) | Where-Object { $_ }) -join $comma }))

    Set-PanelFoot $Layer $Model $Still
    Test-PanelHeight $Layer $Model
    Set-LookSaid $Layer $Model.say
    $Layer.Model = $Model
    # Space ends a repair only while there is one that can be ended.
    $Layer.CanHold = $Model.kind -eq "run" -and ($null -ne $Model.pct -or $Model.ask.yes.do -in "stop:go", "quit:stop" -or [bool](Find-PanelCommand $Model "ask:stop"))
}

function Get-PanelHighest {
    param([hashtable]$Layer)
    [Math]::Max(727.0, [double]$Layer.Highest[$Layer.Language])
}

# In some languages a panel is higher than any in Chinese and English, and with other fonts it can be higher than the window.
# Then the window grows, and on a low screen all of it gets a little smaller. It does not change back, so that the panel
# never jumps.
function Test-PanelHeight {
    param([hashtable]$Layer, [hashtable]$Model)

    $parts = $Layer.Parts
    $high = 309 + $(if ($Model.inner.exists -eq $false) { 0 } else { 62 }) + [StudioDisplayLook.Tree]::High($parts.NoteBox, $Layer.Side)
    foreach ($row in $Layer.Rows) { if ($row.Open) { $high += [StudioDisplayLook.Tree]::High($row.Parts.Body, $Layer.Side - 62) } }
    $high += if ($Model.ask) { [StudioDisplayLook.Tree]::High($parts.AskBody, $Layer.Side) } else { 47 }
    if ($high -le (Get-PanelHighest $Layer)) { return }
    $Layer.Highest[$Layer.Language] = [Math]::Ceiling($high)
    $Layer.Tall = [Math]::Max([double]$Layer.Tall, [Math]::Ceiling($high))
    if ($Layer.Shown) { Set-PanelPlace $Layer }
}

function Find-PanelCommand {
    param([hashtable]$Model, [string]$Do)

    foreach ($row in $Model.rows) { foreach ($part in $row.parts) { foreach ($item in $part.items) { if ($item.do -eq $Do) { return $item } } } }
}

# --- its rows

# Draws the five rows and returns after how many milliseconds the line is complete.
function Set-PanelRows {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    # The line grows from the top down and breaks from the bottom up, one part after the other.
    $wait = 0, 0, 0, 0, 0
    $time = 420, 420, 420, 420, 420
    $come = $go = 0
    foreach ($index in 0..4) {
        if ($Model.rows[$index].st -eq "ok" -and -not $Layer.Rows[$index].Whole) { $wait[$index] = $come; $time[$index] = $studioDisplayLineComes[$index]; $come += $time[$index] }
    }
    foreach ($index in 4..0) {
        if ($Model.rows[$index].st -ne "ok" -and $Layer.Rows[$index].Whole) { $wait[$index] = $go; $time[$index] = $studioDisplayLineGoes[$index]; $go += $time[$index] }
    }

    foreach ($index in 0..4) {
        $row = $Layer.Rows[$index]
        $data = $Model.rows[$index]
        $named = $row.Parts
        $head = $named.Head
        $open = @($data.parts).Count -gt 0
        $row.Id = $data.id
        $row.Can = [bool]$data.can
        $head.Uid = "row:$($data.id)"
        $head.Tag = $head.Uid
        $head.IsEnabled = $row.Can
        Set-LookText $named.Label $data.label
        [Windows.Automation.AutomationProperties]::SetName($head, $data.label + $(if ($data.v) { $Layer.Words.sep + $data.v }))
        [Windows.Automation.AutomationProperties]::SetHelpText($head, $(if ($open) { $Layer.Words.a11y.open } elseif ($row.Can) { $Layer.Words.a11y.shut } else { "" }))
        Set-LookFalling -Cell $named.Value -Text $data.v -Style "Value" -High 16 -Wait $wait[$index] -Time 300 -Still $Still -Build { param($Block) $Block.HorizontalAlignment = "Right" }
        Set-PanelRowState $row $data.st $data.cut $wait[$index] $time[$index] $Still
        Set-PanelBody $Layer $row $data.parts $Still
        $row.Open = $open
        Set-PanelUnderline $row $Still
    }
    $come
}

# ok: the line goes through. now: a square, the line is on its way. cut: a square between two gaps. todo: a dotted line.
function Set-PanelRowState {
    param([hashtable]$Row, [string]$State, [string]$Cut, [double]$Wait, [double]$Time, [bool]$Still)

    $named = $Row.Parts
    if ($Row.State -eq $State -and $Row.Cut -eq $Cut) { return }
    $was = $Row.State
    $Row.State = $State
    $Row.Cut = $Cut
    $whole = $State -eq "ok"
    $square = $State -in "now", "cut"
    if ($Still) { $Wait = $Time = 0 }
    $quick = if ($Still) { 0 } else { 1 }
    $x = [Windows.Media.ScaleTransform]::ScaleXProperty
    $y = [Windows.Media.ScaleTransform]::ScaleYProperty

    if ($square) {
        $named.Gap.Visibility = if ($State -eq "cut") { "Visible" } else { "Collapsed" }
        $fill = if ($State -eq "now") { "Strong" } elseif ($Cut -eq "act") { "Act" } elseif ($Cut -eq "fail") { "Fail" } else { "Paper" }
        $named.Box.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $fill)
    }
    if ($was -eq $State) { return }
    if ($whole -ne $Row.Whole -or -not $was) {
        $Row.Whole = $whole
        foreach ($part in @($named.Line, $y, $Time), @($named.Mark, $x, (300 * $quick))) {
            $shape, $property, $long = $part
            $shape.Visibility = "Visible"
            Start-LookMotion ([StudioDisplayLook.Motion]::Size($shape)) $property $null $(if ($whole) { 1.0 } else { 0.0 }) $Wait $long
        }
    }
    if (-not $was -or $square -ne ($was -in "now", "cut")) {
        $named.Square.Visibility = "Visible"
        $size = [StudioDisplayLook.Motion]::Size($named.Square)
        foreach ($property in $x, $y) { Start-LookMotion $size $property $(if ($was) { $null } else { 0.0 }) $(if ($square) { 1.0 } else { 0.0 }) $Wait (280 * $quick) }
    }
    $named.Thin.Visibility = if ($State -eq "todo") { "Visible" } else { "Hidden" }
    Start-LookMotion $named.Dash ([Windows.UIElement]::OpacityProperty) $null $(if ($State -eq "cut") { 0.0 } else { 1.0 }) 0 (200 * $quick)
    $named.Label.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($State -eq "todo") { "Muted" } else { "Strong" }))
}

# The line below the name of a row that can be opened: there while the mouse is over the row, and as long as it is open.
function Set-PanelUnderline {
    param([hashtable]$Row, [bool]$Still)

    $under = $Row.Can -and ($Row.Open -or $Row.Parts.Head.IsMouseOver)
    if ($under -eq $Row.Under) { return }
    $Row.Under = $under
    Start-LookMotion ([StudioDisplayLook.Motion]::Size($Row.Parts.Under)) ([Windows.Media.ScaleTransform]::ScaleXProperty) $null $(if ($under) { 1.0 } else { 0.0 }) 0 $(if ($Still) { 0 } else { 280 })
}

# What is open below a row.
function Set-PanelBody {
    param([hashtable]$Layer, [hashtable]$Row, [object[]]$Parts, [bool]$Still)

    $more = $Row.Parts.More
    $body = $Row.Parts.Body
    $height = [Windows.FrameworkElement]::HeightProperty
    if ($Parts.Count) {
        $more.Visibility = "Visible"
        $body.IsEnabled = $true
        $fresh = @(Set-PanelParts $Layer $Row $Parts)
        if ($Still) { [StudioDisplayLook.Motion]::Stop($more, $height); $more.Height = [double]::NaN; return }
        $wait = 0
        if (-not $Row.Open) {
            $wait = 90
            $from = if ([double]::IsNaN($more.Height)) { 0.0 } else { $more.ActualHeight }
            Start-LookMotion $more $height $from ([StudioDisplayLook.Tree]::High($body, $Layer.Side - 62)) 0 320 -State $more -Then { param($More) $More.Height = [double]::NaN }
        }
        Start-LookRise $fresh $wait
    }
    elseif ($Row.Open) {
        $body.IsEnabled = $false # on its way out it takes neither clicks nor keys
        Start-LookMotion $more $height $more.ActualHeight 0.0 0 $(if ($Still) { 0 } else { 320 }) -State $more -Then { param($More) $More.Visibility = "Collapsed"; $More.Height = [double]::NaN }
    }
}

# New texts come down a little while they appear, one after the other.
function Start-LookRise {
    param([object[]]$Elements, [double]$Wait)

    if (Test-LookStill) { return }
    foreach ($element in $Elements) {
        Start-LookMotion ([StudioDisplayLook.Motion]::Shift($element)) ([Windows.Media.TranslateTransform]::YProperty) -8.0 0.0 $Wait 360
        Start-LookMotion $element ([Windows.UIElement]::OpacityProperty) 0.0 1.0 $Wait 360
        $Wait += 35
    }
}

# Puts headings, texts, switches and buttons below each other. As long as they are the same ones, only their words change.
# A switch stays the same object in any case, so that pressing it again turns it back. Returns what is new.
function Set-PanelParts {
    param([hashtable]$Layer, [hashtable]$Row, [object[]]$Parts)

    $keys = @(foreach ($part in $Parts) {
        switch ($part.kind) {
            "switch" { "switch $($part.do)" }
            "pick" { "pick $($part.picks.do -join ' ')" }
            "acts" { "acts" + -join $(foreach ($item in $part.items) { " $($item.kind) $($item.do) $([bool]$item.end)" }) }
            default { $part.kind }
        }
    }) -join "|"
    $same = $keys -ceq $Row.Keys
    $body = $Row.Parts.Body
    if (-not $same) {
        $switches = @{}
        foreach ($item in $Row.Items) { if ($item.Kind -eq "switch") { $switches[$item.Control.Uid] = $item.Control; $item.Element.Children.Remove($item.Control) } }
        $body.Children.Clear()
        $before = ""
        $Row.Items = @(foreach ($part in $Parts) {
            $item = @{ Kind = $part.kind; Text = $null }
            # Above a part: what the prototype has between two of them.
            $above = switch ($part.kind) { "text" { if ($before -eq "text") { 8 } else { 0 } } "go" { 6 } { $_ -in "switch", "pick" } { 10 } "acts" { 12 } default { 0 } }
            $item.Element = switch ($part.kind) {
                "title" { New-StudioDisplayText "Title" }
                "text" { New-StudioDisplayText "Body" }
                "go" { $go = New-StudioDisplayText "Go"; $go.LineStackingStrategy = "MaxHeight"; $go } # its heavy letters need a little more
                { $_ -in "switch", "pick" } {
                    $line = New-Object Windows.Controls.Grid
                    $line.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
                    $line.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::Auto }))
                    $rule = New-Object Windows.Shapes.Rectangle
                    [Windows.Controls.Grid]::SetColumnSpan($rule, 2)
                    $rule.Height = 1
                    $rule.VerticalAlignment = "Top"
                    $rule.SetResourceReference([Windows.Shapes.Shape]::FillProperty, "Faint")
                    $item.Label = New-StudioDisplayText "Label"
                    # A long name goes on in a second line and leaves the switch its place. It stays further away from the
                    # two words of the switch than these are from each other.
                    $item.Label.VerticalAlignment = "Center"
                    $item.Label.Margin = [Windows.Thickness]::new(0, 9.5, 14, -0.5)
                    $item.Control = if ($part.kind -eq "pick") { New-StudioDisplayPick $part.picks } elseif ($switches[$part.do]) { $switches[$part.do] } else { New-StudioDisplaySwitch $part.label $part.words $part.do ([bool]$part.on) ([bool]$part.wait) }
                    [Windows.Controls.Grid]::SetColumn($item.Control, 1)
                    $item.Control.Margin = [Windows.Thickness]::new(0, 9, 0, 0)
                    foreach ($child in $rule, $item.Label, $item.Control) { [void]$line.Children.Add($child) }
                    $line
                }
                "acts" {
                    $panel = New-Object StudioDisplayLook.ActsPanel
                    $panel.MinHeight = 30
                    $item.Controls = @(foreach ($act in $part.items) {
                        $control = if ($act.kind -eq "button") { New-StudioDisplayButton $act.label $act.do $act.wait } else { New-StudioDisplayLink $act.label $act.do $act.wait }
                        if ($act.end) { $control.SetValue([StudioDisplayLook.ActsPanel]::EndProperty, $true) }
                        [void]$panel.Children.Add($control)
                        $control
                    })
                    $panel
                }
            }
            $item.Element.Margin = [Windows.Thickness]::new(0, $above, 0, $(if ($part.kind -eq "title" -and $Parts.Count -gt 1) { 4 } else { 0 }))
            if ($part.kind -in "go", "acts" -and $before -eq "title") { $item.Element.Margin = [Windows.Thickness]::new(0, $above - 4, 0, 0) }
            $before = $part.kind
            [void]$body.Children.Add($item.Element)
            $item
        })
        $Row.Keys = $keys
    }

    for ($index = 0; $index -lt $Parts.Count; $index++) {
        $part = $Parts[$index]
        $item = $Row.Items[$index]
        $fresh = -not $same
        switch ($part.kind) {
            "switch" {
                Set-LookText $item.Label (Join-LookHangul $part.label)
                [Windows.Automation.AutomationProperties]::SetName($item.Label, $part.label)
                Set-LookCommand $item.Control $part.do $part.wait
                [Windows.Automation.AutomationProperties]::SetName($item.Control, $part.label)
                if (($item.Control.Content -join "|") -cne ($part.words -join "|")) { $item.Control.Content = [string[]]$part.words }
                if ($item.Control.IsChecked -ne [bool]$part.on) { $Layer.Silent = $true; $item.Control.IsChecked = [bool]$part.on; $Layer.Silent = $false }
            }
            "pick" {
                Set-LookText $item.Label (Join-LookHangul $part.label)
                [Windows.Automation.AutomationProperties]::SetName($item.Label, $part.label)
                for ($at = 0; $at -lt $part.picks.Count; $at++) {
                    $one = $item.Control.Children[$at]
                    $one.Content = $part.picks[$at].label
                    [Windows.Automation.AutomationProperties]::SetName($one, "$($part.label) $($part.picks[$at].label)")
                    if ($one.IsChecked -ne $part.picks[$at].on) { $Layer.Silent = $true; $one.IsChecked = $part.picks[$at].on; $Layer.Silent = $false }
                }
            }
            "acts" {
                for ($at = 0; $at -lt $item.Controls.Count; $at++) {
                    Set-LookLabel $item.Controls[$at] $part.items[$at].label
                    Set-LookCommand $item.Controls[$at] $part.items[$at].do $part.items[$at].wait
                }
            }
            default {
                $text = "$($part.who)|$($part.text)"
                if ($item.Text -cne $text) {
                    $item.Text = $text
                    $fresh = $true
                    if ($part.kind -eq "go") { Set-LookLead $item.Element $part.who $part.text "Lead" }
                    elseif ($part.kind -eq "title") { Set-LookTitle $item.Element $part.text $Layer.Words.cjk ($Layer.Side - 74) }
                    else { Set-LookProse $item.Element $part.text }
                }
            }
        }
        if ($fresh) { $item.Element }
    }
}

# --- below the slider, and the lower edge

# The sentence below the external slider, sometimes with a link that tries to read the brightness again.
function Set-PanelNote {
    param([hashtable]$Layer, [string]$Text, $Act, [bool]$Still)

    $key = "$Text|$($Act.do)|$($Act.label)"
    $note = $Layer.Parts.Note
    if ($Layer.NoteKey -cne $key) {
        $Layer.NoteKey = $key
        $note.Inlines.Clear()
        $note.Inlines.Add((New-Object Windows.Documents.Run (Get-LookProse $Text)))
        [Windows.Automation.AutomationProperties]::SetName($note, $Text)
        $Layer.NoteLink = $null
        if ($Act) {
            $link = New-StudioDisplayLink $Act.label $Act.do $false "NoteLink"
            $link.Margin = [Windows.Thickness]::new(0)
            $link.Padding = [Windows.Thickness]::new(0, 3, 0, 3)
            $link.BorderThickness = [Windows.Thickness]::new(0, 0, 0, 1)
            [Windows.Controls.TextBlock]::SetBaselineOffset($link, 17)
            $note.Inlines.Add((New-Object Windows.Documents.Run " "))
            $note.Inlines.Add((New-Object Windows.Documents.InlineUIContainer $link))
            $Layer.NoteLink = $link
        }
        if (-not $Still) { Start-LookMotion $note ([Windows.UIElement]::OpacityProperty) 0.0 1.0 0 260 }
    }
    if ($Layer.NoteLink) { Set-LookCommand $Layer.NoteLink $Act.do $Act.wait }
}

function Set-PanelFoot {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    $parts = $Layer.Parts
    $links = $parts.Links
    $key = @(foreach ($link in $Model.links) { "$($link.do) $($link.label)" }) -join "|"
    if ($Layer.LinksKey -cne $key) {
        $Layer.LinksKey = $key
        $links.Children.Clear()
        $links.ColumnDefinitions.Clear()
        # The first one stands on the left, the last one on the right, and the space between them is the same everywhere.
        $column = 0
        $needs = 0.0
        foreach ($link in $Model.links) {
            if ($column) { $links.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition)) }
            $links.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::Auto }))
            $control = New-StudioDisplayLink $link.label $link.do $false
            $control.Margin = [Windows.Thickness]::new(0)
            [Windows.Controls.Grid]::SetColumn($control, $column)
            [void]$links.Children.Add($control)
            $needs += [StudioDisplayLook.Tree]::Wide($control) + $(if ($column) { 12 } else { 0 })
            $column += 2
        }
        Set-LookCrowded $links.Children ($needs -gt $Layer.Side - 44)
        if (-not $Still) { Start-LookMotion $links ([Windows.UIElement]::OpacityProperty) 0.0 1.0 0 240 }
    }

    # A question takes the place of the links.
    $ask = $Model.ask
    $box = $parts.Ask
    $body = $parts.AskBody
    $height = [Windows.FrameworkElement]::HeightProperty
    $links.Visibility = if ($ask) { "Collapsed" } else { "Visible" }
    if ($ask) {
        $key = "$($Layer.Language)|$($ask.title)|$($ask.text)|$($ask.yes.do)|$($ask.yes.label)|$($ask.no.label)"
        $open = $box.Visibility -eq "Visible" -and $body.IsEnabled
        if ($Layer.AskKey -cne $key -or -not $open) {
            $Layer.AskKey = $key
            $Layer.AskedAt = [Diagnostics.Stopwatch]::GetTimestamp()
            $box.Visibility = "Visible"
            $body.IsEnabled = $true
            Set-LookTitle $parts.AskTitle $ask.title $Layer.Words.cjk ($Layer.Side - 44)
            Set-LookProse $parts.AskText $ask.text
            $acts = New-Object StudioDisplayLook.ActsPanel
            $yes = New-StudioDisplayButton $ask.yes.label $ask.yes.do $false
            $no = New-StudioDisplayLink $ask.no.label $ask.no.do $false
            foreach ($control in $yes, $no) { [Windows.Automation.AutomationProperties]::SetHelpText($control, $ask.title + $Layer.Words.join + $ask.text); [void]$acts.Children.Add($control) }
            $Layer.Yes = $yes
            $parts.AskActs.Children.Clear()
            [void]$parts.AskActs.Children.Add($acts)
        }
        Set-LookCommand $Layer.Yes $ask.yes.do ([bool]$ask.yes.wait) # it waits while Windows asks for the permission
        if (-not $open -and -not $Still) {
            $from = if ([double]::IsNaN($box.Height)) { 0.0 } else { $box.ActualHeight }
            Start-LookMotion $box $height $from ([StudioDisplayLook.Tree]::High($body, $Layer.Side)) 0 320 -State $box -Then { param($Box) $Box.Height = [double]::NaN }
        }
        elseif ($Still) { [StudioDisplayLook.Motion]::Stop($box, $height); $box.Height = [double]::NaN }
    }
    elseif ($Layer.AskKey) {
        $Layer.AskKey = ""
        $Layer.Yes = $null
        $body.IsEnabled = $false
        Start-LookMotion $box $height $box.ActualHeight 0.0 0 $(if ($Still) { 0 } else { 320 }) -State $box -Then { param($Box) $Box.Visibility = "Collapsed"; $Box.Height = [double]::NaN }
    }
}

# --- its focus

# Where the focus goes when the panel opens: to what should be done now. Where nothing should, it goes to the external
# display's slider, never to that of the built-in panel.
function Get-PanelFirstStop {
    param([hashtable]$Layer, [hashtable]$Model)

    $sheet = $Layer.Parts.Sheet
    if ($Model.ask) { return [StudioDisplayLook.Tree]::Find($sheet, $Model.ask.no.do) }
    foreach ($row in $Model.rows) { foreach ($part in $row.parts) { foreach ($item in $part.items) { if ($item.kind -eq "button") { return [StudioDisplayLook.Tree]::Find($sheet, $item.do) } } } }
    if ($Layer.External.On) { return $Layer.External.Slider }
    [StudioDisplayLook.Tree]::Find($sheet, $Model.links[0].do)
}

# Keeps the focus where it was. What had it can be gone: then the same action elsewhere gets it, or what led there, and
# if there is nothing of that kind the sheet itself. It never goes to another button, where the next key would do harm.
function Set-PanelFocus {
    param([hashtable]$Layer, [hashtable]$Before, [hashtable]$Model, [string]$Focused)

    $sheet = $Layer.Parts.Sheet
    if ($Model.ask -and (-not $Before.ask -or $Before.ask.title -cne $Model.ask.title)) {
        if (-not $Before.ask) { $Layer.AskedBy = $Focused }
        Set-LookFocus $Layer ([StudioDisplayLook.Tree]::Find($sheet, $Model.ask.no.do))
        return
    }
    $Layer.Window.UpdateLayout() # until then a link in a text that has been made anew seems to be there still
    if (Get-LookFocus $Layer) { return } # still there
    $stop = if ($Focused) { [StudioDisplayLook.Tree]::Find($sheet, $Focused) }
    if (-not $stop) {
        $like = @{ "only:go" = "only"; "only:both" = "only" }[$Focused]
        if ($like) { $stop = [StudioDisplayLook.Tree]::Find($sheet, $like) }
    }
    if (-not $stop -and $Before.ask -and -not $Model.ask -and $Layer.AskedBy) { $stop = [StudioDisplayLook.Tree]::Find($sheet, $Layer.AskedBy) }
    if (-not $stop) {
        foreach ($row in $Before.rows) { if (@($row.parts).Count) { $stop = [StudioDisplayLook.Tree]::Find($sheet, "row:$($row.id)"); break } }
    }
    Set-LookFocus $Layer $stop
}

# The arrows go from row to row. They stop at the last one: the slider comes next, and a key that is held down would dim
# the screen. Elsewhere they do nothing, except on a slider. Returns whether that was all.
function Step-PanelRow {
    param([hashtable]$Layer, [int]$By)

    $focused = [Windows.Input.FocusManager]::GetFocusedElement($Layer.Window)
    if ($focused -is [Windows.Controls.Slider]) { return $false }
    $heads = @(foreach ($row in $Layer.Rows) { if ($row.Can) { $row.Parts.Head } })
    $at = [Array]::IndexOf($heads, $focused)
    if ($at -ge 0 -and $at + $By -ge 0 -and $at + $By -lt $heads.Count) { [void]$heads[$at + $By].Focus() }
    $true
}

# --- its opening

# The sheet rises from the taskbar, the word falls, the line grows from row to row, and at its end it pushes the slider to
# where the brightness is.
function Start-PanelOpening {
    param([hashtable]$Layer)

    if (Test-LookStill) { return }
    $parts = $Layer.Parts
    $y = [Windows.Media.TranslateTransform]::YProperty
    $faint = [Windows.UIElement]::OpacityProperty
    $Layer.Window.UpdateLayout()
    Start-LookReveal $parts.Reveal "Bottom" $parts.Sheet.ActualHeight 300
    Start-LookSlide $parts.Reveal 14.0 300
    $index = 0
    foreach ($cell in $parts.Word.Children[0].Children) {
        Start-LookMotion ([StudioDisplayLook.Motion]::Shift($cell.Tag.Block)) $y (-1.02 * $cell.Height) 0.0 (50 + $index * 40) 380
        $index++
    }
    Start-LookMotion $parts.Tail $faint 0.0 1.0 160 300
    $at = 40
    foreach ($index in 0..4) {
        $row = $Layer.Rows[$index]
        $named = $row.Parts
        $time = $studioDisplayLineComes[$index]
        if ($row.Whole) {
            Start-LookMotion ([StudioDisplayLook.Motion]::Size($named.Line)) ([Windows.Media.ScaleTransform]::ScaleYProperty) 0.0 1.0 $at $time "Even"
            Start-LookMotion ([StudioDisplayLook.Motion]::Size($named.Mark)) ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.0 1.0 $at 200
        }
        elseif ($row.State -ne "todo") {
            $size = [StudioDisplayLook.Motion]::Size($named.Square)
            foreach ($property in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { Start-LookMotion $size $property 0.0 1.0 $at 240 }
        }
        Start-LookMotion ([StudioDisplayLook.Motion]::Shift($named.Head)) ([Windows.Media.TranslateTransform]::XProperty) -8.0 0.0 $at 260
        Start-LookMotion $named.Head $faint 0.0 1.0 $at 260
        if ($row.Open) { Start-LookMotion $named.More $faint 0.0 1.0 ($at + 30) 260 }
        $at += $time
    }
    if ($Layer.External.On) { Start-LookReach $Layer.External ($at - 60) 340 }
    foreach ($element in $parts.ExternalName, $parts.ExternalKind, $parts.ExternalNumber.Parent, $parts.NoteBox, $parts.Inner) { Start-LookMotion $element $faint 0.0 1.0 ($at - 60) 240 }
}

# --- the menu

function Initialize-StudioDisplayMenu {
    param([Parameter(Mandatory = $true)][scriptblock]$Invoke, [scriptblock]$Near)

    $layer = New-LookLayer -Name "Menu" -Templates (Read-LookTemplates "StudioDisplayPanel.xaml") -Invoke $Invoke -Draw { param($Layer) Set-MenuView $Layer $Layer.Model $Layer.Language $true }
    $parts = $layer.Parts
    Add-LookShadow $layer $parts.FirstShadow 327 $false
    Add-LookShadow $layer $parts.SecondShadow 416 $false # with eight languages
    $layer.Pages = @(@{ Panel = $parts.FirstPage; Keys = $null; Entries = @(); High = 327 }, @{ Panel = $parts.SecondPage; Keys = $null; Entries = @(); High = 416 })
    Set-MenuSize $layer 236 176
    $layer.Window.add_PreviewKeyDown({ Invoke-MenuKey $this.DataContext $_ })
    Add-LookAway $layer
    $layer.Window.add_MouseDown({
        foreach ($page in $this.DataContext.Pages) { if ([StudioDisplayLook.Tree]::Inside($page.Panel.Parent, $_.OriginalSource)) { return } }
        Send-LookDo $this.DataContext "away"
    })
    [StudioDisplayLook.Native]::AddStyle($layer.Window, 0x80)
    $layer.FindNear = $Near
    [StudioDisplayLook.Native]::WatchScreens($layer.Window, { if ($studioDisplayMenuView.Shown) { Update-LookNear $studioDisplayMenuView; Set-MenuPlace $studioDisplayMenuView; & $studioDisplayMenuView.Draw $studioDisplayMenuView } })
    [Windows.Forms.Integration.ElementHost]::EnableModelessKeyboardInterop($layer.Window)
    $script:studioDisplayMenuView = $layer
}

function Test-StudioDisplayMenuShown { [bool]($studioDisplayMenuView -and $studioDisplayMenuView.Shown) }

# Model is the pair of pages of Get-StudioDisplayPanelMenuModel; they do not say in which language they are.
function Show-StudioDisplayMenu {
    param([Parameter(Mandatory = $true)][AllowNull()][object[]]$Model, [Parameter(Mandatory = $true)][string]$Language, $Near, [switch]$ByKeyboard)

    $layer = $studioDisplayMenuView
    if ($layer.Shown) { Update-StudioDisplayMenu -Model $Model -Language $Language; return }
    $layer.Near = $Near
    Set-MenuPlace $layer
    $size = "$($layer.Wide) $($layer.Tall)"
    Set-MenuView $layer $Model $Language $true
    if ("$($layer.Wide) $($layer.Tall)" -ne $size) { Set-MenuPlace $layer }
    $layer.Parts.Sheet.Clip = $null
    Show-LookLayer $layer $ByKeyboard -Place { param($Layer) Set-MenuPlace $Layer }
    $page = if ($layer.Two) { 1 } else { 0 }
    Set-LookFocus $layer (Get-MenuStop $layer $page 0 1)
    $layer.Window.UpdateLayout()
    Start-LookReveal $layer.Parts.Sheet "Bottom" ($layer.Parts.Sheet.ActualHeight - 72) 240
    Start-LookSlide $layer.Parts.Sheet 10.0 240
}

function Update-StudioDisplayMenu {
    param([Parameter(Mandatory = $true)][AllowNull()][object[]]$Model, [Parameter(Mandatory = $true)][string]$Language)

    $layer = $studioDisplayMenuView
    $two = $layer.Two
    $focused = Get-LookFocus $layer
    Set-MenuView $layer $Model $Language (-not $layer.Shown)
    if (-not $layer.Shown) { return }
    if ($layer.Two -and -not $two) { Set-LookFocus $layer (Get-MenuStop $layer 1 0 1) }
    elseif ($two -and -not $layer.Two) { Set-LookFocus $layer ([StudioDisplayLook.Tree]::Find($layer.Parts.FirstPage, "menu:more")) }
    elseif (-not (Get-LookFocus $layer)) {
        # An entry can change what it does: "Repair" becomes "See all steps". Its place in the menu stays the same.
        $stop = if ($focused) { [StudioDisplayLook.Tree]::Find($layer.Parts.Sheet, $focused) }
        if (-not $stop) { $stop = Get-MenuStop $layer $(if ($layer.Two) { 1 } else { 0 }) $layer.At 1 }
        Set-LookFocus $layer $stop
    }
}

function Hide-StudioDisplayMenu {
    Hide-LookLayer $studioDisplayMenuView {
        param($Layer, $Gone, $State)
        Start-LookSlide $Layer.Parts.Sheet 8.0 170 -Leaving
        Start-LookMotion $Layer.Stage ([Windows.UIElement]::OpacityProperty) $null 0.0 0 170 "Leave" -Then $Gone -State $State
    }
}

function Set-MenuPlace {
    param([hashtable]$Layer)

    $screen = Get-LookScreen $Layer.Near
    $work = $screen.Work
    $wide = $Layer.Parts.Sheet.Width
    $zoom = [Math]::Min((Get-LookTextScale), ($work.Height / $screen.Scale - 24) / $Layer.Tall)
    $unit = $zoom * $screen.Scale
    $right = $work.Right - 12 * $screen.Scale
    if ($screen.Found) { $right = [Math]::Min($right, $Layer.Near.Left + $Layer.Near.Width / 2 + $Layer.Wide[0] / 2 * $unit) }
    $right = [Math]::Max($right, $work.Left + ($wide - 120) * $unit)
    Set-LookPlace $Layer $screen $wide ($Layer.Tall + 72) $zoom ($right + 60 * $unit) $work.Bottom
}

# How wide the two pages are; how high they are follows from their entries. There is room for both of them from the
# beginning, so that the window does not change when the second one opens.
function Set-MenuSize {
    param([hashtable]$Layer, [double]$First, [double]$Second)

    $high = $Layer.Pages[0].High, $Layer.Pages[1].High
    if (-not (Set-LookSheets $Layer ($First, $Second) $high)) { return }
    $Layer.Parts.Sheet.Width = $First + $Second - 1 + 120 # their frames share a line
    $Layer.Tall = [Math]::Max([double]$Layer.Tall, [Math]::Max($high[0], $high[1] + 44)) # it does not get smaller again
    if ($Layer.Shown) { Set-MenuPlace $Layer }
}

function Set-MenuView {
    param([hashtable]$Layer, [object[]]$Model, [string]$Language, [bool]$Still)

    if (Set-LookLanguage $Layer $Language) { foreach ($page in $Layer.Pages) { $page.Keys = $null } }
    foreach ($index in 0, 1) {
        $page = $Layer.Pages[$index]
        $items = @($Model[$index])
        if (-not $Model[$index] -or -not $items.Count) { continue }
        $keys = @(foreach ($item in $items) { if ($item -is [string]) { "-" } else { "$($item.do)" } }) -join "|"
        if ($page.Keys -cne $keys) {
            $page.Keys = $keys
            $page.Panel.Children.Clear()
            $page.Entries = @(foreach ($item in $items) {
                if ($item -is [string]) {
                    $rule = New-Object Windows.Shapes.Rectangle
                    $rule.Height = 1
                    $rule.Margin = [Windows.Thickness]::new(18, 6, 18, 6)
                    $rule.SetResourceReference([Windows.Shapes.Shape]::FillProperty, "Faint")
                    [void]$page.Panel.Children.Add($rule)
                    continue
                }
                $entry = New-Object StudioDisplayLook.MenuEntry
                $entry.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "MenuEntry")
                $entry.Uid = $item.do
                [void]$page.Panel.Children.Add($entry)
                $entry
            })
            $page.High = 16 + 34 * $page.Entries.Count + 13 * ($items.Count - $page.Entries.Count)
        }
        $at = 0
        foreach ($item in $items) {
            if ($item -is [string]) { continue }
            $entry = $page.Entries[$at]
            $at++
            $checked = if ($null -ne $item.pick) { $item.pick } else { $item.on }
            $entry.Content = $item.label
            [Windows.Automation.AutomationProperties]::SetName($entry, $item.label)
            if ($item.first) { $entry.FontWeight = "SemiBold" }
            $entry.Mark = if ($item.sub) { [string][char]0x203A } elseif ($checked) { [string][char]0x2713 } else { "" }
            $entry.Leads = [bool]$item.sub
            $entry.Held = [bool]$item.open
            $entry.Off = [bool]$item.off
            $entry.On = if ($null -ne $checked) { [bool]$checked } else { $null }
            $entry.Tag = if ($item.off) { $null } else { $item.do }
            if ($item.lang) {
                # The name of a language is written with its own letters, and read out as what it is.
                $entry.Language = [Windows.Markup.XmlLanguage]::GetLanguage($item.lang)
                if ($studioDisplayScripts[$item.lang]) { $entry.Resources["Text.Menu"] = (Get-LookTypes -Language $item.lang -Cjk $Layer.Words.cjk -Scale $Layer.Typed)["Text.Menu"] }
            }
        }
    }
    if ($Layer.Words.wide) { Set-MenuSize $Layer 264 200 } else { Set-MenuSize $Layer 236 176 }
    $two = [bool]$Model[1]
    if ($two -ne $Layer.Two) {
        $Layer.Two = $two
        $second = $Layer.Parts.Second
        $second.IsHitTestVisible = $two
        $second.Clip = $null
        if ($two -or $Still) { $second.Visibility = if ($two) { "Visible" } else { "Collapsed" } }
        if (-not $Still) {
            $second.UpdateLayout()
            if ($two) { Start-LookReveal $second "Bottom" ($second.ActualHeight - 72) 220 }
            else { Start-LookReveal $second "Bottom" ($second.ActualHeight - 72) 170 -Cover -State $second -Then { param($Second, $Same) if ($Same) { $Second.Visibility = "Collapsed" } } }
        }
    }
    $Layer.Model = $Model
}

# The next entry from a place on in a direction; what cannot be used now is passed over, and the ends are connected.
function Get-MenuStop {
    param([hashtable]$Layer, [int]$Page, [int]$At, [int]$By)

    $entries = $Layer.Pages[$Page].Entries
    for ($try = 0; $try -lt $entries.Count; $try++) {
        $place = (($At + $try * $By) % $entries.Count + $entries.Count) % $entries.Count
        if (-not $entries[$place].Off) { $Layer.At = $place; return $entries[$place] }
    }
}

function Invoke-MenuKey {
    param([hashtable]$Layer, $KeyEvent)

    $page = if ($Layer.Two) { 1 } else { 0 }
    $entries = $Layer.Pages[$page].Entries
    $at = [Array]::IndexOf($entries, [Windows.Input.FocusManager]::GetFocusedElement($Layer.Window))
    $KeyEvent.Handled = $true
    switch ([string]$KeyEvent.Key) {
        "Down" { Set-LookFocus $Layer (Get-MenuStop $Layer $page ($at + 1) 1) }
        "Up" { Set-LookFocus $Layer (Get-MenuStop $Layer $page $(if ($at -lt 0) { -1 } else { $at - 1 }) -1) }
        "Home" { Set-LookFocus $Layer (Get-MenuStop $Layer $page 0 1) }
        "End" { Set-LookFocus $Layer (Get-MenuStop $Layer $page -1 -1) }
        "Right" { if ($page -eq 0 -and $at -ge 0 -and $entries[$at].Leads) { Send-LookDo $Layer "menu:more" } }
        "Left" { if ($page -eq 1) { Send-LookDo $Layer "menu:back" } }
        "Escape" { Send-LookDo $Layer "esc" }
        "Tab" { }
        "Return" { $KeyEvent.Handled = $KeyEvent.IsRepeat -or [StudioDisplayLook.Native]::Repeats } # one press, one click
        default { $KeyEvent.Handled = $false }
    }
}

# --- the brightness hint

# It never takes the focus and a click goes through it to what is below.
function Initialize-StudioDisplayHint {
    param([scriptblock]$Invoke = { })

    $layer = New-LookLayer -Name "Hint" -Templates (Read-LookTemplates "StudioDisplayPanel.xaml") -Invoke $Invoke -Draw { param($Layer) Set-HintView $Layer $Layer.Model $true }
    $parts = $layer.Parts
    Add-LookShadow $layer $parts.Shadow 104 $false
    [void](Set-LookSheets $layer 300)
    $layer.Window.ShowActivated = $false
    $layer.Window.Focusable = $false
    $layer.Level = New-StudioDisplaySlider $layer "" "Level" 252 $parts.ExternalTrack $parts.ExternalNumber $parts.ExternalUnit
    $layer.Level.Slider.Focusable = $false
    [StudioDisplayLook.Native]::AddStyle($layer.Window, 0x080000A0) # no focus, clicks pass, not in Alt+Tab
    $layer.Timer = New-Object Windows.Threading.DispatcherTimer
    $layer.Timer.Interval = [TimeSpan]::FromMilliseconds(1500)
    $layer.Timer.add_Tick({ Hide-StudioDisplayHint })
    # It is read out when the key has been let go, not at every step.
    $layer.Voice = New-Object Windows.Threading.DispatcherTimer
    $layer.Voice.Interval = [TimeSpan]::FromMilliseconds(500)
    $layer.Voice.add_Tick({ $studioDisplayHintView.Voice.Stop(); Set-LookSaid $studioDisplayHintView $studioDisplayHintView.Model.say })
    $script:studioDisplayHintView = $layer
}

function Test-StudioDisplayHintShown { [bool]($studioDisplayHintView -and $studioDisplayHintView.Shown) }

# Work is the space of the external display that the taskbar leaves, in pixels. The hint goes away by itself.
function Show-StudioDisplayHint {
    param([Parameter(Mandatory = $true)][hashtable]$Model, $Work)

    if (-not $studioDisplayHintView) { Initialize-StudioDisplayHint }
    $layer = $studioDisplayHintView
    $new = -not $layer.Shown
    if ($new) {
        $layer.Parts.Say.Text = ""
        $screen = Get-LookScreen $Work
        if ($Work -and $Work.Width) { $screen.Work = $Work }
        $zoom = Get-LookTextScale
        $unit = $zoom * $screen.Scale
        # Above the bar that Windows shows for a brightness key.
        $right = $screen.Work.Left + $screen.Work.Width / 2 + 210 * $unit
        $bottom = $screen.Work.Bottom - 74 * $screen.Scale + 60 * $unit
        Set-LookPlace $layer $screen 420 224 $zoom $right $bottom
        $leaving = $layer.Window.IsVisible
        $clear = $layer.Stage.Opacity
        Set-HintView $layer $Model (-not $leaving)
        Show-LookLayer $layer $false $false -Place { param($Layer) Set-LookPlace $Layer $screen 420 224 $zoom $right $bottom }
        $faint = [Windows.UIElement]::OpacityProperty
        if ($leaving) {
            # The next press came while it was on its way out: it turns round.
            Start-LookMotion $layer.Stage $faint $clear 1.0 0 160 "Open"
            Start-LookMotion ([StudioDisplayLook.Motion]::Shift($layer.Parts.Reveal)) ([Windows.Media.TranslateTransform]::YProperty) $null 0.0 0 160 "Open"
        }
        else {
            # Its shadow is more than half as high as the hint. It waits, so that the time goes to what is seen.
            Start-LookReveal $layer.Parts.Reveal "Top" 104 360 -Beyond 4
            Start-LookSlide $layer.Parts.Reveal -12.0 360
            Start-LookMotion $layer.Parts.Shadow $faint 0.0 1.0 360 200 "Open"
        }
    }
    else { Set-HintView $layer $Model $false }
    foreach ($timer in $layer.Timer, $layer.Voice) { $timer.Stop(); $timer.Start() }
}

function Update-StudioDisplayHint {
    param([Parameter(Mandatory = $true)][hashtable]$Model)
    if (Test-StudioDisplayHintShown) { Show-StudioDisplayHint -Model $Model }
}

# Now: without delay, because the panel opens, Windows asks for something, a repair begins or the display is gone.
function Hide-StudioDisplayHint {
    param([switch]$Now)

    $layer = $studioDisplayHintView
    if (-not $layer -or -not $layer.Shown) { return }
    $layer.Timer.Stop()
    if ($Now) { $layer.Voice.Stop() }
    $layer.Quick = [bool]$Now
    Hide-LookLayer $layer {
        param($Layer, $Gone, $State)
        $time = if ($Layer.Quick) { 140 } else { 240 }
        Start-LookSlide $Layer.Parts.Reveal -8.0 $time -Leaving
        Start-LookMotion $Layer.Stage ([Windows.UIElement]::OpacityProperty) $null 0.0 0 $time "Leave" -Then $Gone -State $State
    }
}

function Set-HintView {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    [void](Set-LookLanguage $Layer $Model.lang)
    $parts = $Layer.Parts
    $level = $Layer.Level
    $before = $level.Percent
    $percent = if ($Model.bad) { $null } else { [int][Math]::Floor($Model.share * 100 + 0.5) }
    Set-LookText $parts.ExternalName $Model.name
    # Below the name: which of the two values it is, or that it was not set.
    Set-LookText $parts.ExternalKind $(if ($Model.bad) { $Model.value } else { "$($Model.label)" })
    $parts.ExternalKind.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Model.bad) { "Strong" } else { "Muted" }))
    Set-LookLevel $level $percent (-not $Still)
    $parts.Line.Height = if ($Model.bad) { 60 } else { 75 }
    $Layer.Model = $Model
    if (-not $Still -and $null -ne $percent -and $percent -eq $before -and $percent -in 0, 100 -and -not (Test-LookStill)) {
        # It is at its end and the key was pressed again: the handle pushes against the end, so that one sees that the key works.
        $slide = [StudioDisplayLook.Motion]::Shift($level.Slider.Template.FindName("Handle", $level.Slider))
        $x = $percent / 100 * ($level.Width - $level.Handle) # where it rests: it may still be on its way back from the last push
        $property = [Windows.Media.TranslateTransform]::XProperty
        $push = if ($percent) { 5 } else { -5 }
        Start-LookMotion $slide $property $x ($x + $push) 0 77 -State @{ Slide = $slide; Property = $property; X = $x } -Then {
            param($State)
            Start-LookMotion $State.Slide $State.Property $null $State.X 0 143
        }
    }
}

# --- the guide

# It shows where the icon is and never takes the focus. It goes away after a minute, or when the user has found the place. Hardly
# anybody sees it twice, so it is made only when it is needed.
function Initialize-StudioDisplayGuide {
    $layer = New-LookLayer -Name "Guide" -Templates (Read-LookTemplates "StudioDisplayPanel.xaml") -Invoke { param($Do) if ($Do -eq "guide:close") { Hide-StudioDisplayGuide } } -Draw { param($Layer) Set-GuideView $Layer }
    $layer.CloseDo = "guide:close"
    $layer.Leg = 52.0 # from the sheet to the taskbar
    $layer.High = 0.0
    $layer.Limit = 60.0 # seconds
    Add-LookShadow $layer $layer.Parts.Shadow 0 $false
    $layer.Window.ShowActivated = $false
    $layer.Window.Focusable = $false
    # The shadow catches clicks too. Whoever clicks there wants what is below.
    $layer.Window.add_MouseDown({ $parts = $this.DataContext.Parts; if (-not [StudioDisplayLook.Tree]::Inside($parts.Sheet, $_.OriginalSource) -and -not [StudioDisplayLook.Tree]::Inside($parts.Leg, $_.OriginalSource)) { Hide-StudioDisplayGuide -Now } })
    [StudioDisplayLook.Native]::AddStyle($layer.Window, 0x08000080) # no focus, not in Alt+Tab
    [StudioDisplayLook.Native]::WatchScreens($layer.Window, { Move-StudioDisplayGuide })
    $layer.Look = { }
    $layer.Since = New-Object Diagnostics.Stopwatch # since when nobody has read it
    $layer.Seen = New-Object Diagnostics.Stopwatch
    $layer.Timer = New-Object Windows.Threading.DispatcherTimer
    $layer.Timer.Interval = [TimeSpan]::FromMilliseconds(100)
    $layer.Timer.add_Tick({ Step-GuideTime $studioDisplayGuideView })
    $script:studioDisplayGuideView = $layer
}

function Test-StudioDisplayGuideShown { [bool]($studioDisplayGuideView -and $studioDisplayGuideView.Shown) }

# For how many seconds the guide has been there, or was the last time.
function Get-StudioDisplayGuideTime { if ($studioDisplayGuideView) { $studioDisplayGuideView.Seen.Elapsed.TotalSeconds } else { 0.0 } }

# Whether the guide can point at a place: it has to be on the taskbar, and that below.
function Test-GuidePlace {
    param($Near)
    $screen = Get-LookScreen $Near
    $work = $screen.Work
    $screen.Found -and $Near.Bottom -ge $work.Bottom -and $Near.Left -ge $work.Left -and $Near.Right -le $work.Right
}

# Whether the guide has room without covering the window beside it, in any language.
function Test-StudioDisplayGuideRoom {
    param($Near, [Drawing.Rectangle]$Beside)

    if (-not (Test-GuidePlace $Near)) { return $true } # It does not come then.
    $room = Get-GuideRoom $Near 340 282
    $shadow = 60 * $room.Unit
    -not $Beside.IntersectsWith([Drawing.Rectangle]::FromLTRB($room.Right - 340 * $room.Unit - $shadow, $room.Floor - 282 * $room.Unit - $shadow, $room.Right + $shadow, $room.Floor))
}

# Near returns where Windows says the icon is, in pixels: the icon, or the ^ if it is behind that. Look is called ten times a second
# as long as the guide is there, so that the tray learns at once that its panel is wanted. Returns whether the guide can point at the
# icon, which it cannot when the taskbar is not below.
function Show-StudioDisplayGuide {
    param([Parameter(Mandatory = $true)][hashtable]$Model, [Parameter(Mandatory = $true)][scriptblock]$Near, [scriptblock]$Look = { })

    $place = & $Near
    if (-not (Test-GuidePlace $place)) { return $false }
    if (Test-StudioDisplayGuideShown) { return $true }
    if (-not $studioDisplayGuideView) { Initialize-StudioDisplayGuide }
    $layer = $studioDisplayGuideView
    $layer.Near = $place
    $layer.FindNear = $Near
    $layer.Look = $Look
    $layer.Model = $Model
    $layer.Scale = (Get-LookScreen $place).Scale
    Set-GuideView $layer
    $parts = $layer.Parts
    [StudioDisplayLook.Motion]::Stop([StudioDisplayLook.Motion]::Shift($parts.Reveal), [Windows.Media.TranslateTransform]::YProperty)
    Show-LookLayer $layer $false $false -Place { param($Layer) Set-GuidePlace $Layer }
    Send-LookGreeting $layer $Model.say
    # The sheet is uncovered from above, and the line falls on to the taskbar.
    Start-LookReveal $parts.Reveal "Top" ($layer.High + $layer.Leg) 600 -Beyond 0
    Start-LookSlide $parts.Reveal -12.0 600
    Start-GuideKnock @{ Layer = $layer; Turn = $layer.Turn; Left = 3 } 600
    [void](Test-GuideClicked $layer) # what was pressed before does not count
    $layer.Since.Restart()
    $layer.Seen.Restart()
    $layer.Timer.Start()
    $true
}

# The icon in the taskbar has changed, so the one on the sheet does, too.
function Update-StudioDisplayGuide {
    param([string]$Icon)

    $layer = $studioDisplayGuideView
    if (-not (Test-StudioDisplayGuideShown) -or $layer.Model.icon -eq $Icon) { return }
    $layer.Model.icon = $Icon
    Set-GuideIcon $layer $Icon
}

# The screens or the taskbar have changed, so the icon can be elsewhere.
function Move-StudioDisplayGuide {
    $layer = $studioDisplayGuideView
    if (-not (Test-StudioDisplayGuideShown)) { return }
    Update-LookNear $layer
    if (-not (Test-GuidePlace $layer.Near)) { Hide-StudioDisplayGuide -Now; return }
    $layer.Scale = (Get-LookScreen $layer.Near).Scale
    Set-GuideView $layer
}

# Now: without delay, because something else opens or a repair begins.
function Hide-StudioDisplayGuide {
    param([switch]$Now)

    $layer = $studioDisplayGuideView
    if (-not $layer -or -not $layer.Shown) { return }
    $layer.Timer.Stop()
    $layer.Seen.Stop()
    $layer.Quick = [bool]$Now
    Hide-LookLayer $layer {
        param($Layer, $Gone, $State)
        $time = if ($Layer.Quick) { 140 } else { 240 }
        Start-LookSlide $Layer.Parts.Reveal -8.0 $time -Leaving
        Start-LookMotion $Layer.Stage ([Windows.UIElement]::OpacityProperty) $null 0.0 0 $time "Leave" -Then $Gone -State $State
    }
}

# The square at the end of the line knocks on the taskbar, three times altogether. The pause is a movement of its own: one that waits
# already stands where it begins, and the square would be large for most of the time.
function Start-GuideKnock {
    param([hashtable]$State, [double]$Wait)

    if (Test-LookStill) { return }
    $State.Size = [StudioDisplayLook.Motion]::Size($State.Layer.Parts.Square)
    Start-LookMotion $State.Size ([Windows.Media.ScaleTransform]::ScaleXProperty) 1.0 1.0 0 $Wait -State $State -Then {
        param($State)
        if (-not $State.Layer.Shown -or $State.Layer.Turn -ne $State.Turn) { return }
        Start-LookMotion $State.Size ([Windows.Media.ScaleTransform]::ScaleYProperty) 1.6 1.0 0 420
        Start-LookMotion $State.Size ([Windows.Media.ScaleTransform]::ScaleXProperty) 1.6 1.0 0 420 -State $State -Then { param($State) if (--$State.Left) { Start-GuideKnock $State 700 } }
    }
}

# Whether the user has clicked the place since the last call.
function Test-GuideClicked {
    param([hashtable]$Layer, [bool]$Pressed = [StudioDisplayLook.Native]::Pressed(), [Drawing.Point]$At = [Windows.Forms.Cursor]::Position)
    $Pressed -and $Layer.Near.Contains($At)
}

function Step-GuideTime {
    param([hashtable]$Layer)

    # Whoever clicks the place has found it. What opens there then needs the room.
    if (Test-GuideClicked $Layer) { Hide-StudioDisplayGuide -Now; return }
    if ($Layer.Parts.Reveal.IsMouseOver) { $Layer.Since.Restart() } # It is being read.
    if ($Layer.Since.Elapsed.TotalSeconds -ge $Layer.Limit) { Hide-StudioDisplayGuide; return }
    try { & $Layer.Look } catch { Write-Verbose "The guide goes on: $($_.Exception.Message)" } # An error would stop its clock.
}

function Set-GuideView {
    param([hashtable]$Layer)

    $model = $Layer.Model
    $fresh = Set-LookLanguage $Layer $model.lang
    $parts = $Layer.Parts
    foreach ($pair in @($parts.Title, $model.title), @($parts.Text, $model.text)) {
        Set-LookText $pair[0] (Join-LookHangul $pair[1])
        [Windows.Automation.AutomationProperties]::SetName($pair[0], $pair[1]) # without the marks that keep a word on its line
    }
    if ($fresh -or -not $parts.Acts.Children.Count) {
        $parts.Acts.Children.Clear()
        $link = New-StudioDisplayLink $model.act "guide:close" $false
        $link.Focusable = $false # A click would take the focus from the window that the user works in.
        [void]$parts.Acts.Children.Add($link)
    }
    $wide = if ($Layer.Words.wide) { 340.0 } else { 312.0 }
    $parts.Sheet.Width = $wide
    $parts.Body.Margin = [Windows.Thickness]::new(52, 11, 21, $(if ((Get-GuideRoom $Layer.Near $wide 0).Straight) { 24 } else { 42 })) # the corner of the line needs room
    $Layer.High = [Math]::Ceiling([StudioDisplayLook.Tree]::High($parts.Sheet, $wide + 120) - 60)
    $parts.Shadow.Height = $Layer.High + 120
    [void](Set-LookSheets $Layer $wide $Layer.High)
    Set-GuidePlace $Layer
    Set-GuideIcon $Layer $model.icon
}

# The icon as it stands in the taskbar, so that the user knows what to look for. It is made of the same shapes, which are worked out
# in whole pixels, but in the colours of the window, which can change while it is there.
function Set-GuideIcon {
    param([hashtable]$Layer, [string]$Key)

    $canvas = $Layer.Parts.Icon
    $canvas.Children.Clear()
    $unit = $Layer.Scale * $Layer.Zoom
    foreach ($shape in Get-StudioDisplayTrayIconShapes -Key $Key -Size ([int][Math]::Round(24 * $unit))) {
        $color, $left, $top, $wide, $high = $shape
        if ($color -eq "cross") {
            $part = New-Object Windows.Shapes.Polygon
            for ($i = 0; $i -lt $studioDisplayIconCross.Count; $i += 2) { $part.Points.Add([Windows.Point]::new($studioDisplayIconCross[$i] * $wide / 8 / $unit, $studioDisplayIconCross[$i + 1] * $wide / 8 / $unit)) }
        }
        else {
            $part = New-Object Windows.Shapes.Rectangle
            $part.Width = $wide / $unit
            $part.Height = $high / $unit
        }
        $part.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $(switch ($color) { "act" { "Act" } "cross" { "Fail" } "paper" { "Paper" } default { "Strong" } }))
        [Windows.Controls.Canvas]::SetLeft($part, $left / $unit)
        [Windows.Controls.Canvas]::SetTop($part, $top / $unit)
        [void]$canvas.Children.Add($part)
    }
}

# Where a guide stands whose sheet has this width, and which is so high with its leg. Right and Floor are in pixels: where the sheet
# ends, and what the leg stands on. Unit is how many pixels a unit of the design has.
function Get-GuideRoom {
    param($Near, [double]$Wide, [double]$High)

    $screen = Get-LookScreen $Near
    $work = $screen.Work
    $large = Get-LookTextScale
    # Large letters make all of it larger, as far as the screen allows.
    $zoom = [Math]::Min($large, ($work.Width / $screen.Scale - 24) / $Wide)
    if ($High) { $zoom = [Math]::Min($zoom, ($work.Height / $screen.Scale - 12) / $High) }
    $unit = $zoom * $screen.Scale
    # The line on the left of the sheet falls straight on the place. Where the screen ends before the sheet does, the sheet stands
    # further to the left, and the line turns the corner. It is never further to the left than it has to be: the setup window stands
    # there, and its buttons are at the lower right.
    $middle = $Near.Left + $Near.Width / 2
    $most = $work.Right - 12 * $screen.Scale
    $right = [Math]::Max([Math]::Min($middle + ($Wide - 25.5) * $unit, $most), $work.Left + $Wide * $unit)
    # A taskbar that hides itself comes up over the lower edge of the screen.
    $floor = if ($work.Bottom -ge [Windows.Forms.Screen]::FromRectangle($Near).Bounds.Bottom) { $work.Bottom - $Near.Height } else { $work.Bottom }
    @{ Screen = $screen; Zoom = $zoom; Unit = $unit; Right = $right; Floor = $floor; Middle = $middle; Straight = $middle + ($Wide - 25.5) * $large * $screen.Scale -le $most }
}

function Set-GuidePlace {
    param([hashtable]$Layer)

    $wide = $Layer.Wide[0]
    $room = Get-GuideRoom $Layer.Near $wide ($Layer.High + $Layer.Leg)
    $foot = 60 + $Layer.High
    Set-LookPlace $Layer $room.Screen ($wide + 120) ($foot + $Layer.Leg) $room.Zoom ($room.Right + 60 * $room.Unit) $room.Floor

    $x = ($room.Middle - $room.Right) / $room.Unit + $wide # on the sheet, the middle of the line
    $x = 60 + [Math]::Max(25.5, [Math]::Min($wide - 25.5, $x))
    foreach ($line in (Get-GuideLines $x $foot $Layer.Leg $room.Screen.Scale).GetEnumerator()) {
        $part = $Layer.Parts[$line.Key]
        $left, $top, $part.Width, $part.Height = $line.Value
        $part.Margin = [Windows.Thickness]::new($left, $top, 0, 0)
    }
}

# Left, top, width and height of the leg and of the parts of the line, in the window. X is the middle of the line above the place,
# Foot the lower edge of the sheet. All of them begin and end on whole pixels of a screen with this scale: WPF rounds each part by
# itself, and then they would not meet at the corners.
function Get-GuideLines {
    param([double]$X, [double]$Foot, [double]$Leg, [double]$Scale)

    $snap = { param([double]$Value) [Math]::Round($Value * $Scale) / $Scale }
    $thick = & $snap 3
    $from = & $snap 84
    $top = & $snap 60
    $corner = & $snap ($Foot - 24)
    $drop = & $snap ($X - $thick / 2)
    $end = & $snap ($Foot + $Leg)
    $block = & $snap 15
    $wide = & $snap 29
    if ([Math]::Round(($block - $thick) * $Scale) % 2) { $block += 1 / $Scale } # The line then meets the middle of the square,
    if ([Math]::Round(($wide - $thick) * $Scale) % 2) { $wide += 1 / $Scale }   # and both stand in the middle of the leg.
    $edge = & $snap ($Foot - 1)
    $low = $end - $block - (& $snap 7)
    @{
        Leg = ($drop - ($wide - $thick) / 2), $edge, $wide, ($end - $edge)
        Down = $from, $top, $thick, ($corner + $thick - $top)
        Across = $from, $corner, ($drop + $thick - $from), $thick
        Drop = $drop, $corner, $thick, ($low - $corner)
        Square = ($drop - ($block - $thick) / 2), $low, $block, $block
    }
}
