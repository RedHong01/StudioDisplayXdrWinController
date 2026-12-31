# The repair window: the five steps of a repair, how it went or what to do now. Like the panel it decides nothing: it
# draws a model of Get-StudioDisplayRepairWindowModel and reports what the user does as -Invoke {param($Do, $Value)}.
# Space held for two seconds reports "hold". Needs StudioDisplayTheme.ps1 and StudioDisplayPanel.ps1.

$studioDisplayRepairView = $null

function Initialize-StudioDisplayRepairWindow {
    param([Parameter(Mandatory = $true)][scriptblock]$Invoke)

    $templates = Read-LookTemplates "StudioDisplayRepairWindow.xaml"
    $layer = New-LookLayer -Name "RepairWindow" -Templates $templates -Invoke $Invoke -Draw { param($Layer) Set-RepairView $Layer $Layer.Model $true }
    $parts = $layer.Parts
    $window = $layer.Window
    $window.ShowInTaskbar = $true
    $window.Topmost = $false
    $window.ResizeMode = "CanMinimize" # the user can put it aside while the repair goes on
    $icon = Join-Path $studioDisplayTheme.Root "StudioDisplay.ico"
    if ([IO.File]::Exists($icon)) { $window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icon) }
    Add-LookShadow $layer $parts.Shadow 584 $true
    [void](Set-LookSheets $layer 680)

    # Five steps, and below them a part without a name, which takes the line to the button when everything is done.
    $layer.Rows = @(foreach ($index in 0..5) {
        $root = $templates["Step"].LoadContent()
        [void]$parts.Steps.Children.Add($root)
        $named = [StudioDisplayLook.Tree]::Named($root)
        $row = @{ State = ""; Cut = ""; Far = 0.0; High = 0.0; Sum = ""; Current = $false; Parts = $named; Key = ""; Acts = @() }
        if ($index -eq 4) {
            foreach ($line in $named.Line, $named.Dash) { $line.Margin = [Windows.Thickness]::new($line.Margin.Left, 24, 0, 0) }
        }
        if ($index -eq 5) {
            foreach ($part in $named.Head, $named.Dash, $named.Thin, $named.Mark, $named.Car, $named.SumBox) { $part.Visibility = "Collapsed" }
            $named.Line.Margin = [Windows.Thickness]::new(36, 0, 0, 0)
            $named.More.Margin = [Windows.Thickness]::new(70, 14, 34, 0)
        }
        $row
    })
    [StudioDisplayLook.Motion]::Size($parts.Turn).ScaleX = 0
    $layer.CloseDo = "win:close"
    $layer.At = -1
    $layer.Tall = 584
    $layer.StageKey = ""
    $layer.FootKey = $null
    $layer.LinksKey = $null
    $layer.Drawn = [Diagnostics.Stopwatch]::StartNew()
    $layer.Aside = "" # "going" down to the taskbar, or "there"

    Add-LookKeys $layer
    $parts.Aside.add_Click({ Set-RepairAside $studioDisplayRepairView }) # the tray has nothing to do with it
    [StudioDisplayLook.Native]::WatchMinimising($window, { Set-RepairAside $studioDisplayRepairView })
    $parts.Caption.add_MouseLeftButtonDown({ if ($_.ButtonState -eq "Pressed") { $studioDisplayRepairView.Window.DragMove() } })
    [StudioDisplayLook.Native]::WatchScreens($window, { if ($studioDisplayRepairView.Shown) { Test-RepairPlace $studioDisplayRepairView } })
    # While it was put aside, it could take neither another size nor another place.
    $window.add_StateChanged({
        $layer = $this.DataContext
        if ($this.WindowState -ne "Normal" -or -not $layer.Shown) { return }
        Set-RepairSize $layer
        Test-RepairPlace $layer
        if ($layer.Aside -ne "there") { return } # Windows itself has minimised it and still has its picture
        $layer.Aside = ""
        Start-LookReveal $layer.Parts.Reveal "Bottom" $layer.Tall 300
        Start-LookSlide $layer.Parts.Reveal 16.0 300
    })
    [Windows.Forms.Integration.ElementHost]::EnableModelessKeyboardInterop($window)
    $script:studioDisplayRepairView = $layer
}

function Test-StudioDisplayRepairWindowShown { [bool]($studioDisplayRepairView -and $studioDisplayRepairView.Shown) }

# The window goes down to the taskbar. Windows moves only windows with a frame of its own on their way there.
function Set-RepairAside {
    param([hashtable]$Layer)

    if (-not $Layer.Shown -or $Layer.Window.WindowState -eq "Minimized") { return }
    $Layer.Aside = "going"
    Start-LookSlide $Layer.Parts.Reveal 16.0 240 -Leaving
    Start-LookReveal $Layer.Parts.Reveal "Bottom" $Layer.Tall 240 -Cover -State $Layer -Then {
        param($Layer, $Same)
        if (-not $Same -or -not $Layer.Shown) { return }
        $Layer.Aside = "there"
        $Layer.Window.WindowState = "Minimized"
    }
}

# Returns whether it is open, but only as a button in the taskbar.
function Test-StudioDisplayRepairWindowAside { (Test-StudioDisplayRepairWindowShown) -and $studioDisplayRepairView.Window.WindowState -eq "Minimized" }

function Show-StudioDisplayRepairWindow {
    param([Parameter(Mandatory = $true)][hashtable]$Model, [switch]$ByKeyboard)

    $layer = $studioDisplayRepairView
    if ($layer.Shown) {
        Update-StudioDisplayRepairWindow -Model $Model
        if ($layer.Aside -eq "going") { $layer.Aside = ""; $layer.Parts.Reveal.Clip = $null }
        $layer.Window.WindowState = "Normal"
        [void]$layer.Window.Activate()
        return
    }
    $layer.Aside = ""
    Set-RepairPlace $layer (Get-LookScreen)
    $size = "$($layer.Wide) $($layer.Tall)"
    Set-RepairView $layer $Model $true
    if ("$($layer.Wide) $($layer.Tall)" -ne $size) { Set-RepairPlace $layer (Get-LookScreen) }
    $layer.Parts.Reveal.Clip = $null
    Show-LookLayer $layer $ByKeyboard -Place {
        param($Layer)
        $Layer.Window.WindowState = "Normal" # it may have been closed while it was put aside, and WPF only restores a window that is there
        Set-RepairPlace $Layer (Get-LookScreen)
    }
    Send-LookGreeting $layer $Model.say
    # Not on a button: Enter by mistake does nothing, and Space held down arrives here.
    Set-LookFocus $layer $(if ($Model.asking) { [StudioDisplayLook.Tree]::Find($layer.Parts.Acts, $Model.second.do) }) # not the close box, which can do the same
    Start-RepairOpening $layer
}

function Update-StudioDisplayRepairWindow {
    param([Parameter(Mandatory = $true)][hashtable]$Model)

    $layer = $studioDisplayRepairView
    if (-not $layer.Shown) { Set-RepairView $layer $Model $true; return }
    $before = $layer.Model
    $focused = Get-LookFocus $layer
    # It looks at the displays because they are changing, often before Windows has told the window.
    if ($Model.name -ceq "look" -and $before.name -cne "look") { [StudioDisplayLook.Motion]::Rest(0.5) }
    Set-RepairView $layer $Model $false
    $sheet = $layer.Parts.Sheet
    if ($Model.asking -and (-not $before.asking -or $before.title -cne $Model.title)) {
        if (-not $before.asking) { $layer.AskedBy = $focused }
        Set-LookFocus $layer ([StudioDisplayLook.Tree]::Find($layer.Parts.Acts, $Model.second.do))
    }
    elseif (-not (Get-LookFocus $layer)) {
        $stop = if ($focused) { [StudioDisplayLook.Tree]::Find($sheet, $focused) }
        if (-not $stop -and $before.asking -and -not $Model.asking -and $layer.AskedBy) { $stop = [StudioDisplayLook.Tree]::Find($sheet, $layer.AskedBy) }
        Set-LookFocus $layer $stop
    }
}

function Hide-StudioDisplayRepairWindow {
    Hide-LookLayer $studioDisplayRepairView {
        param($Layer, $Gone, $State)
        Start-LookReveal $Layer.Parts.Reveal "Top" $Layer.Tall 280 -Cover -Then $Gone -State $State
    }
}

# In the middle of a screen.
function Set-RepairPlace {
    param([hashtable]$Layer, [hashtable]$Screen)

    $work = $Screen.Work
    $wide = $Layer.Wide[0]
    $high = $Layer.Tall
    $zoom = [Math]::Min((Get-LookTextScale), [Math]::Min($work.Height / $high, $work.Width / $wide) / $Screen.Scale)
    $unit = $zoom * $Screen.Scale
    Set-LookPlace $Layer $Screen ($wide + 120) ($high + 120) $zoom ($work.Left + $work.Width / 2 + ($wide / 2 + 60) * $unit) ($work.Top + $work.Height / 2 + ($high / 2 + 60) * $unit) -Middle
}

# Gives an open window another size. It stays where the user has put it, unless its right or its lower edge would leave
# the screen.
function Set-RepairSize {
    param([hashtable]$Layer)

    if ($Layer.Window.WindowState -eq "Minimized") { return }
    $edges = [StudioDisplayLook.Native]::Where($Layer.Window)
    $unit = $Layer.Zoom * $Layer.Scale
    $margin = 60 * $unit
    $wide = [int][Math]::Ceiling(($Layer.Wide[0] + 120) * $unit)
    $high = [int][Math]::Ceiling(($Layer.Tall + 120) * $unit)
    $work = [Windows.Forms.Screen]::FromPoint([Drawing.Point]::new(($edges.Left + $edges.Right) / 2, $edges.Top + $margin)).WorkingArea
    if ($high -gt $work.Height -or $wide - 2 * $margin -gt $work.Width) { Set-RepairPlace $Layer (Get-LookScreen $work); return }
    $left = $edges.Left
    if ($wide -gt $edges.Right - $left) { $left = [Math]::Max($work.Left - $margin, [Math]::Min($left, $work.Right - $wide + $margin)) }
    $top = [Math]::Max($work.Top - $margin, [Math]::Min($edges.Top, $work.Bottom - $high + $margin))
    [StudioDisplayLook.Native]::Place($Layer.Window, [int]$left, [int]$top, $wide, $high)
}

# During a repair the screen that it stands on can go away. It must not stay where nobody sees it.
function Test-RepairPlace {
    param([hashtable]$Layer)

    if ($Layer.Window.WindowState -eq "Minimized") { return }
    $edges = [StudioDisplayLook.Native]::Where($Layer.Window)
    $margin = [int](60 * $Layer.Zoom * $Layer.Scale)
    $sheet = [Drawing.Rectangle]::FromLTRB($edges.Left + $margin, $edges.Top + $margin, $edges.Right - $margin, $edges.Bottom - $margin)
    # Asks Windows, as in Get-LookScreen.
    if ([Windows.Forms.Screen]::FromRectangle($sheet).Bounds.Contains($sheet) -and [StudioDisplayLook.Native]::ScaleAt($sheet.Left + 1, $sheet.Top + 1) -eq $Layer.Scale) { return }
    Set-RepairPlace $Layer (Get-LookScreen $sheet)
}

# --- drawing

function Set-RepairView {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    $parts = $Layer.Parts
    $fresh = Set-LookLanguage $Layer $Model.lang
    $words = $Layer.Words
    if ($fresh) {
        $Layer.FootKey = $Layer.LinksKey = $null
        foreach ($row in $Layer.Rows) { $row.Key = "" }
        # What the band leaves of the window is wider where the panel is wider, too.
        if ((Set-LookSheets $Layer $(if ($words.wide) { 704 } else { 680 })) -and $Layer.Shown) { Set-RepairSize $Layer }
        $Layer.Side = $Layer.Wide[0] - 154
        # A word with Latin letters is longer than four characters, so the name below it stands a little lower.
        $parts.Tail.Margin = [Windows.Thickness]::new(0, 0, 0, $(if ($words.cjk) { 21.5 } else { 19.5 }))
    }
    $Layer.Window.Title = $Model.label
    [Windows.Automation.AutomationProperties]::SetName($parts.Sheet, $Model.label)
    foreach ($pair in @($parts.Aside, $Model.aside), @($parts.Close, $Model.shut)) {
        [Windows.Automation.AutomationProperties]::SetName($pair[0], $pair[1])
        $pair[0].ToolTip = $pair[1]
    }
    Set-LookBand $Layer @{ tone = $Model.tone; word = $Model.word; bar = $Model.bar; pct = $(if ($Model.kind -eq "running") { $Model.pct }) } $words $true $Still

    # Read out once for every step, and when the screen goes black and comes back. Only a repair that is at work knows that.
    $key = "$($Model.lang)|$($Model.kind)|$($Model.name)|$($Model.act)"
    $said = @(
        if ($Model.kind -eq "running" -and $Model.name -notin "ending", "softing" -and [bool]$Model.black -ne [bool]$Layer.Black) { $words.black[[int](-not $Model.black)] }
        if ($key -cne $Layer.StageKey) { $Model.say }
    ) -join $words.join
    if ($said) { Set-LookSaid $Layer $said }
    $Layer.Black = [bool]$Model.black
    $Layer.StageKey = $key

    Set-RepairSteps $Layer $Model $Still
    Set-RepairFoot $Layer $Model $Still
    $Layer.Model = $Model
    $ways = @($Model.links; $Model.primary; $Model.second) | Where-Object { $_ }
    $Layer.CanHold = [bool]($ways | Where-Object { $_.do -in "win:stop", "win:soft", "stop:go", "soft:go" })
}

function Set-RepairSteps {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    $done = $Model.kind -eq "done"
    $at = if ($done) { 5 } else { [int]$Model.step }
    $moved = $Layer.At -ne $at
    # The model comes once a second. In between the line goes on evenly, with few pictures: nobody sees the difference,
    # but the processor does.
    $passed = [Math]::Max(200, [Math]::Min(1500, $Layer.Drawn.ElapsedMilliseconds))
    $Layer.Drawn.Restart()

    $sums = @(foreach ($index in 0..5) { if ($index -lt $at -and $Model.sums) { [string]@($Model.sums)[$index] } else { "" } })
    foreach ($index in 0..5) { Set-RepairBody $Layer $index $Model ($index -eq $at) $moved $Still }

    # The present step gets what the others leave. If its texts need more, the whole window gets higher; nothing is cut off.
    $row = $Layer.Rows[$at]
    $closed = 0
    foreach ($index in 0..4) { if ($index -ne $at) { $closed += 48 + $(if ($sums[$index]) { 16 } else { 0 }) } }
    $needs = $closed + $(if ($done) { 14 } else { 48 }) + [StudioDisplayLook.Tree]::High($row.Parts.Body, $Layer.Side - 104) + 12
    $room = [Math]::Max(482, [Math]::Ceiling($needs))
    if ($Layer.Tall -ne $room + 102) {
        $Layer.Tall = $room + 102
        $Layer.Parts.Sheet.Height = $Layer.Tall
        if ($Layer.Shown) { Set-RepairSize $Layer }
    }

    foreach ($index in 0..5) {
        $row = $Layer.Rows[$index]
        $named = $row.Parts
        $state = if ($index -lt $at) { "ok" } elseif ($index -gt $at) { "todo" } elseif ($Model.kind -eq "running") { "now" } elseif ($done) { "ok" } else { "cut" }
        $far = if ($state -eq "ok") { 1.0 } elseif ($state -eq "now") { [double]$Model.f } else { 0.0 }
        $high = if ($index -eq $at) { $room - $closed } elseif ($index -eq 5) { 0 } elseif ($sums[$index]) { 64 } else { 48 }
        $live = $state -eq "now" -and $row.State -eq "now" -and [Math]::Abs($far - $row.Far) -lt 0.25

        if ($row.High -ne $high) {
            Start-LookMotion $named.Step ([Windows.FrameworkElement]::HeightProperty) $null ([double]$high) 0 $(if ($Still) { 0 } else { 460 })
        }
        if ($row.Far -ne $far -or $row.High -ne $high -or -not $row.State) {
            $time = if ($Still) { 0 } elseif ($live) { $passed } else { 420 }
            $ease = if ($live) { "Even" } else { "Come" }
            $rate = if ($live) { 10 } else { 0 }
            Start-LookMotion ([StudioDisplayLook.Motion]::Size($named.Line)) ([Windows.Media.ScaleTransform]::ScaleYProperty) $null $far 0 $time $ease $rate
            Start-LookMotion ([StudioDisplayLook.Motion]::Shift($named.Car)) ([Windows.Media.TranslateTransform]::YProperty) $null ($far * $high) 0 $time $ease $rate
        }
        $row.Far = $far
        $row.High = $high
        if ($index -eq 5) { $row.State = $state; continue } # it has a line and nothing else
        Set-RepairStepState $row $state $Model.tone $Still

        Set-LookText $named.Label $Model.steps[$index]
        $value = if ($index -lt $at) { [string]@($Model.times)[$index] } elseif ($index -eq $at) { [string]$Model.meta } else { "" }
        Set-LookFalling -Cell $named.Value -Text $value -Style "Value" -High 16 -Time 300 -Still $Still -Build { param($Block) $Block.HorizontalAlignment = "Right" }
        if ($sums[$index]) {
            Set-LookText $named.Sum (Join-LookHangul $sums[$index])
            [Windows.Automation.AutomationProperties]::SetName($named.Sum, $sums[$index])
        }
        if ([bool]$sums[$index] -ne [bool]$row.Sum) {
            $box = $named.SumBox
            $from = if ($box.IsVisible) { $box.ActualHeight } else { 0.0 }
            $box.Visibility = "Visible"
            Start-LookMotion $box ([Windows.FrameworkElement]::HeightProperty) $from $(if ($sums[$index]) { 20.0 } else { 0.0 }) 0 $(if ($Still) { 0 } else { 420 }) -State $box -Then { param($Box) if (-not $Box.Height) { $Box.Visibility = "Collapsed" } }
        }
        $row.Sum = $sums[$index]
    }
    $turn = [StudioDisplayLook.Motion]::Size($Layer.Parts.Turn)
    if ([bool]$Layer.Done -ne $done) {
        $Layer.Done = $done
        # The line turns the corner at the end and goes on to the button.
        Start-LookMotion $turn ([Windows.Media.ScaleTransform]::ScaleXProperty) $null $(if ($done) { 1.0 } else { 0.0 }) $(if ($done -and -not $Still) { 300 } else { 0 }) $(if ($Still) { 0 } else { 420 })
    }
    $Layer.At = $at
}

function Set-RepairStepState {
    param([hashtable]$Row, [string]$State, [string]$Tone, [bool]$Still)

    $named = $Row.Parts
    $cut = if ($State -eq "cut") { $Tone } else { "" }
    if ($Row.State -eq $State -and $Row.Cut -eq $cut) { return }
    $was = $Row.State
    $Row.State = $State
    $Row.Cut = $cut
    $quick = if ($Still) { 0 } else { 1 }
    $square = $State -in "now", "cut"
    if ($square) {
        $named.Gap.Visibility = if ($State -eq "cut") { "Visible" } else { "Collapsed" }
        $fill = if ($State -eq "now") { "Strong" } elseif ($cut -eq "act") { "Act" } elseif ($cut -eq "fail") { "Fail" } else { "Paper" }
        $named.Box.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $fill)
    }
    if ($was -eq $State) { return }
    $x = [Windows.Media.ScaleTransform]::ScaleXProperty
    $y = [Windows.Media.ScaleTransform]::ScaleYProperty
    $size = [StudioDisplayLook.Motion]::Size($named.Square)
    foreach ($property in $x, $y) { Start-LookMotion $size $property $(if ($was) { $null } else { 0.0 }) $(if ($square) { 1.0 } else { 0.0 }) 0 (280 * $quick) }
    Start-LookMotion ([StudioDisplayLook.Motion]::Size($named.Mark)) $x $(if ($was) { $null } else { 0.0 }) $(if ($State -eq "ok") { 1.0 } else { 0.0 }) 0 (300 * $quick)
    $named.Thin.Visibility = if ($State -eq "todo") { "Visible" } else { "Hidden" }
    $named.Label.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($State -eq "todo") { "Muted" } else { "Strong" }))
}

# Heading, text and what to do, in the step where the repair is or where it stopped.
function Set-RepairBody {
    param([hashtable]$Layer, [int]$Index, [hashtable]$Model, [bool]$Current, [bool]$Moved, [bool]$Still)

    $row = $Layer.Rows[$Index]
    $named = $row.Parts
    $faint = [Windows.UIElement]::OpacityProperty
    if (-not $Current) {
        if ($row.Current) {
            # It fades and is gone then, or a screen reader would find what is over.
            $row.Current = $false
            Start-LookMotion $named.More $faint $null 0.0 0 $(if ($Still) { 0 } else { 160 }) -State $named.More -Then { param($More) $More.Visibility = "Collapsed" }
        }
        return
    }
    $named.More.Visibility = "Visible"
    if (-not $row.Current) { $row.Current = $true; [StudioDisplayLook.Motion]::Stop($named.More, $faint); $named.More.Opacity = 1 }

    $acts = @($Model.acts | Where-Object { $_ })
    $key = "$($Model.title)|$($Model.desc)|$($Model.next -join '')|$($acts -join '|')"
    if ($row.Key -cne $key) {
        $row.Key = $key
        Set-LookTitle $named.Title $Model.title $Layer.Words.cjk ($Layer.Side - 116)
        Set-LookProse $named.Desc $Model.desc -Large
        $named.Desc.Visibility = if ($Model.desc) { "Visible" } else { "Collapsed" }
        # Right below the heading, its own space below is part of the distance.
        $near = if ($Model.desc) { 0 } else { 4 }
        $named.Next.Margin = [Windows.Thickness]::new(0, 6 - $near, 0, 0)
        $named.List.Margin = [Windows.Thickness]::new(0, 10 - $near, 0, 0)
        $named.Next.Visibility = if ($Model.next) { "Visible" } else { "Collapsed" }
        if ($Model.next) { Set-LookLead $named.Next $Model.next[0] $Model.next[1] "WindowLead" -Large }
        $named.List.Children.Clear()
        $named.List.Visibility = if ($acts) { "Visible" } else { "Collapsed" }
        $row.Acts = @()
        if ($acts) {
            $rule = New-Object Windows.Shapes.Rectangle
            $rule.Height = 1
            $rule.SetResourceReference([Windows.Shapes.Shape]::FillProperty, "Faint")
            [void]$named.List.Children.Add($rule)
            $number = 0
            $row.Acts = @(foreach ($act in $acts) {
                $line = (Read-LookTemplates "StudioDisplayRepairWindow.xaml")["Act"].LoadContent()
                [void]$named.List.Children.Add($line)
                $all = [StudioDisplayLook.Tree]::Named($line)
                $number++
                $all.Number.Text = "$number"
                $all.Text.Text = Join-LookHangul $act
                [Windows.Automation.AutomationProperties]::SetName($all.Text, $act)
                $all
            })
        }
        if (-not $Still) { Start-LookRise @($named.Title, $named.Desc, $named.Next, $named.List | Where-Object { $_.Visibility -eq "Visible" }) $(if ($Moved) { 140 } else { 0 }) }
    }
    # Who does it: you, or the program. What is done shows when.
    for ($at = 0; $at -lt $row.Acts.Count; $at++) {
        $all = $row.Acts[$at]
        Set-LookText $all.Who $(if ($at -lt $Model.act) { [string]@($Model.ticks)[$at] } else { $Layer.Words.actsWho[$at] })
        $color = if ($at -le $Model.act) { "Strong" } else { "Muted" }
        foreach ($block in $all.Number, $all.Text, $all.Who) { $block.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $color) }
    }
}

# Links on the left, and on the right the buttons or a sentence. The main button hangs on the line and stands at the edge.
# In a question it is the other way round: "no" comes where that button was, so that a second click does not say yes.
function Set-RepairFoot {
    param([hashtable]$Layer, [hashtable]$Model, [bool]$Still)

    $parts = $Layer.Parts
    $faint = [Windows.UIElement]::OpacityProperty
    $links = @($Model.links | Where-Object { $_ })
    $key = @(foreach ($link in $links) { "$($link.do) $($link.label)" }) -join "|"
    $moved = $Layer.LinksKey -cne $key
    if ($moved) {
        $first = $null -eq $Layer.LinksKey
        $Layer.LinksKey = $key
        $parts.Links.Children.Clear()
        foreach ($link in $links) {
            $control = New-StudioDisplayLink $link.label $link.do $false
            $control.Margin = [Windows.Thickness]::new(0, 0, 20, 0)
            [void]$parts.Links.Children.Add($control)
        }
        if (-not $first -and -not $Still) { Start-LookMotion $parts.Links $faint 0.0 1.0 80 300 }
    }

    $primary = $Model.primary
    $second = $Model.second
    $both = @($(if ($Model.asking) { $primary, $second } else { $second, $primary }) | Where-Object { $_ })
    $key = "$([bool]$Model.asking)|$(@(foreach ($act in $both) { "$($act.do) $($act.label) $([bool]$act.plain)" }) -join '|')|$(if (-not $both) { $Model.note })"
    if ($Layer.FootKey -ceq $key) {
        if ($moved) { Set-RepairRoom $Layer }
        if ($Layer.Main) { Set-LookCommand $Layer.Main $primary.do ([bool]$primary.wait) }
        return
    }
    $first = $null -eq $Layer.FootKey
    $Layer.FootKey = $key
    $Layer.Yes = $Layer.Main = $Layer.FootNote = $null
    $acts = New-Object Windows.Controls.StackPanel
    $acts.Orientation = "Horizontal"
    $parts.Acts.Children.Clear()
    [void]$parts.Acts.Children.Add($acts)
    foreach ($act in $both) {
        $gap = if ($acts.Children.Count) { 20 } else { 0 }
        if ($act.plain -or [object]::ReferenceEquals($act, $second)) {
            $control = New-StudioDisplayLink $act.label $act.do $false
            $control.VerticalAlignment = "Top"
            $control.Margin = [Windows.Thickness]::new($gap, 16, 0, 0)
        }
        else {
            $control = New-StudioDisplayButton $act.label $act.do ([bool]$act.wait)
            $control.VerticalAlignment = "Top"
            $control.Padding = [Windows.Thickness]::new(20, 10, 20, 11)
            $control.Margin = [Windows.Thickness]::new($gap, 0, 0, 0)
            $Layer.Main = $control
            if ($Model.asking) { $Layer.Yes = $control }
        }
        if ($Model.asking) { [Windows.Automation.AutomationProperties]::SetHelpText($control, $Model.title + $Layer.Words.join + $Model.desc) }
        [void]$acts.Children.Add($control)
    }
    if ($Model.asking) { $Layer.AskedAt = [Diagnostics.Stopwatch]::GetTimestamp() }
    if (-not $both -and $Model.note) {
        $note = New-StudioDisplayText "WindowNote" (Join-LookHangul $Model.note)
        [Windows.Automation.AutomationProperties]::SetName($note, $Model.note)
        $note.VerticalAlignment = "Center"
        $note.TextAlignment = "Right"
        $note.Margin = [Windows.Thickness]::new(0, 3, 0, 0)
        [void]$acts.Children.Add($note)
        $Layer.FootNote = $note
    }
    Set-RepairRoom $Layer
    if ($first -or $Still -or (Test-LookStill)) { return }
    $wait = if ($Model.kind -eq "done") { 420 } else { 80 }
    if ($primary) {
        $acts.UpdateLayout()
        $wide = $parts.Acts.ActualWidth
        $clip = New-Object Windows.Media.RectangleGeometry
        $acts.Clip = $clip
        Start-LookMotion $clip ([Windows.Media.RectangleGeometry]::RectProperty) ([Windows.Rect]::new(-10, 0, $wide + 20, 0)) ([Windows.Rect]::new(-10, 0, $wide + 20, 70)) $wait 300 -State $acts -Then { param($Acts) $Acts.Clip = $null }
    }
    else { Start-LookMotion $acts $faint 0.0 1.0 $wait 300 }
}

# The two groups at the foot must not look like one. With a font that is wider than that of the design they can come too
# close: then the sentence takes two lines, and the links get smaller letters.
function Set-RepairRoom {
    param([hashtable]$Layer)

    $parts = $Layer.Parts
    $acts = $parts.Acts.Children[0]
    $all = @($parts.Links.Children) + @($acts.Children | Where-Object { $_.Content -is [Windows.Controls.TextBlock] })
    Set-LookCrowded $all $false
    $links = [StudioDisplayLook.Tree]::Wide($parts.Links) # with 36 on their left and 20 behind the last one
    if ($Layer.FootNote) {
        $room = $Layer.Side - 40 - $links
        $Layer.FootNote.MaxWidth = $room
        if (-not $Layer.Words.cjk) { Set-BalancedText $Layer.FootNote $room }
        return
    }
    if ($links - 36 + [StudioDisplayLook.Tree]::Wide($acts) -gt $Layer.Side - 76) { Set-LookCrowded $all $true }
}

# The window is uncovered from its upper edge, the word falls and the steps come in one after the other. The shadow waits,
# because it is the most work to draw.
function Start-RepairOpening {
    param([hashtable]$Layer)

    if (Test-LookStill) { return }
    $parts = $Layer.Parts
    $faint = [Windows.UIElement]::OpacityProperty
    $Layer.Window.UpdateLayout()
    Start-LookReveal $parts.Reveal "Top" $Layer.Tall 360
    Start-LookMotion $parts.Shadow $faint 0.0 1.0 360 220 "Open"
    $index = 0
    foreach ($cell in $parts.Word.Children[0].Children) {
        Start-LookMotion ([StudioDisplayLook.Motion]::Shift($cell.Tag.Block)) ([Windows.Media.TranslateTransform]::YProperty) (-1.02 * $cell.Height) 0.0 (60 + $index * 50) 460
        $index++
    }
    foreach ($index in 0..4) {
        $named = $Layer.Rows[$index].Parts
        $wait = 80 + $index * 45
        Start-LookMotion ([StudioDisplayLook.Motion]::Shift($named.Head)) ([Windows.Media.TranslateTransform]::XProperty) -10.0 0.0 $wait 300
        Start-LookMotion $named.Head $faint 0.0 1.0 $wait 300
        if ($Layer.Rows[$index].State -eq "ok") { Start-LookMotion ([StudioDisplayLook.Motion]::Size($named.Mark)) ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.0 1.0 $wait 240 }
    }
}
