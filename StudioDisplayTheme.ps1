# The look that the panel, the menu, the brightness hint and the repair window share: colours, type, controls, movements
# and what their windows have in common. The controls are described in StudioDisplayTheme.xaml.
#
# Initialize-StudioDisplayTheme comes first, after WPF has been loaded and the process has been declared aware of the
# scale of each screen (Initialize-StudioDisplayShell). Everything runs on the thread that calls it. The words that a
# model does not carry, such as those for screen readers, come from Get-PanelWords in StudioDisplayPanelState.ps1, and so
# does how a language is written: cjk (the word on the band hangs down character by character), wide (long words need more
# room beside it), unit (the percent sign), comma and join (what stands after a name, and between two sentences).
# Set-StudioDisplayTheme changes the colours, Close-StudioDisplayWindows ends all windows before the program leaves.

$studioDisplayTheme = @{
    Root = ""; Dark = $false; HighContrast = $false
    Dictionary = $null      # the brushes and the controls, the same object for every window
    Types = @{}             # the text styles for a script and a scale
    Faces = $null
    TextScale = 0.0         # the text size that the user has set in Windows; 0: ask Windows
    Layers = New-Object Collections.Generic.List[object]
}

# Light, dark, and the colour of Windows that replaces them when high contrast is on.
$studioDisplayColors = @{
    Paper = "#F8F7F5", "#001122", "Window"
    Soft = "#EFEDE9", "#0D2033", "Window"
    Ink = "#454545", "#D9D7D2", "WindowText"
    Strong = "#001122", "#F8F7F5", "WindowText"
    Muted = "#A8001122", "#ADF8F7F5", "WindowText"
    Faint = "#42001122", "#4DF8F7F5", "WindowText"
    Rule = "#001122", "#D1F8F7F5", "WindowText"
    Fill = "#001122", "#F8F7F5", "Highlight"
    FillText = "#F8F7F5", "#001122", "HighlightText"
    Ring = "#47001122", "#47F8F7F5", "Highlight"
    LinkText = "#001122", "#F8F7F5", "HotTrack"
    Off = "#A8001122", "#ADF8F7F5", "GrayText"
    Act = "#F4A000", "#F4A000", "Highlight"
    Fail = "#FF514D", "#FF514D", "Highlight"
    "Band.run" = "#001122", "#000000", "Window"
    "Band.run.Text" = "#F8F7F5", "#F8F7F5", "WindowText"
    "Band.act" = "#F4A000", "#F4A000", "Highlight"
    "Band.act.Text" = "#001122", "#001122", "HighlightText"
    "Band.fail" = "#FF514D", "#FF514D", "Highlight"
    "Band.fail.Text" = "#001122", "#001122", "HighlightText"
    "Band.done" = "#1ED860", "#1ED860", "Highlight"
    "Band.done.Text" = "#001122", "#001122", "HighlightText"
    "Band.calm" = "#EFEDE9", "#0D2033", "Window"
    "Band.calm.Text" = "#001122", "#F8F7F5", "WindowText"
    "Band.off" = "#F8F7F5", "#001122", "Window"
    "Band.off.Text" = "#A8001122", "#ADF8F7F5", "WindowText"
}

# Every text: the face, then size, line height and where the baseline is below the top of the line, first in Chinese,
# Japanese and Korean and then in a language with Latin letters, and the colour (none: that of the band). WPF would put the
# baselines elsewhere than the prototype has them, and at another height for every font.
$studioDisplayTexts = @{
    Row = "Display", 17, 24, 17, 17, 24, 17, "Strong"
    Value = "Mono", 12.5, 16, 11, 12.5, 16, 11, "Muted"
    Title = "Strong", 18, 26, 18, 19, 25, 18, "Strong"
    Body = "Text", 13.5, 21, 14, 15, 20, 15, "Ink"
    Go = "Text", 13.5, 21, 14, 15, 20, 15, "Strong"
    Lead = "Strong", 13.5, 21, 14, 15, 20, 14, "Strong"
    Caption = "Text", 13, 18, 13, 14, 18, 13, "Muted"
    Note = "Text", 13, 20, 14, 14, 19, 14, "Muted"
    NoteLink = "Text", 13, 20, 14, 14, 19, 14, "LinkText"
    Number = "Number", 36, 40, 31, 36, 40, 31, "Strong"
    NumberUnit = "Number", 18, 40, 31, 18, 40, 31, "Strong"
    Small = "Number", 20, 24, 18, 20, 24, 18, "Strong"
    SmallUnit = "Number", 10, 24, 18, 10, 24, 18, "Strong"
    Button = "Text", 14, 20, 14, 15, 20, 15, "FillText"
    Link = "Text", 14, 21, 15, 15, 21, 15, "LinkText"
    LinkSmall = "Text", 14, 21, 15, 14, 21, 15, "LinkText"
    Switch = "Text", 14, 21, 15, 15, 21, 15, "Muted"
    Label = "Text", 14, 21, 15, 15, 21, 15, "Ink"
    Menu = "Text", 14.5, 21, 15, 16, 21, 15, "Strong"
    MenuFirst = "Strong", 14.5, 21, 15, 16, 21, 15, "Strong"
    Machine = "Text", 15, 18, 14, 15, 18, 14, ""
    Percent = "Number", 40, 40, 33, 40, 40, 33, ""
    PercentUnit = "Number", 20, 40, 33, 20, 40, 33, ""
    Word = "Word", 46, 50, 45, 50, 70, 49, ""
    WindowRow = "Display", 20, 28, 20, 20, 28, 20, "Strong"
    WindowTitle = "Strong", 26, 36, 26, 26.5, 36, 26, "Strong"
    WindowBody = "Text", 14.5, 23, 16, 16.5, 23, 16, "Ink"
    WindowGo = "Text", 14.5, 23, 16, 16.5, 23, 16, "Strong"
    WindowLead = "Strong", 14.5, 23, 16, 16.5, 23, 16, "Strong"
    WindowSum = "Text", 14, 20, 14, 15.5, 20, 15, "Muted"
    WindowAct = "Text", 14.5, 21, 15, 16, 21, 15, "Muted"
    WindowActNumber = "Display", 19, 21, 17, 19, 21, 17, "Muted"
    WindowNote = "Text", 14, 21, 15, 15, 21, 15, "Muted"
    WindowMachine = "Text", 18, 22, 17, 18, 22, 17, ""
    WindowPercent = "Number", 60, 56, 47, 60, 56, 47, ""
    WindowPercentUnit = "Number", 30, 56, 47, 30, 56, 47, ""
    WindowWord = "Word", 76, 88, 76, 76, 116, 80, ""
}

# The fonts for characters that are not Latin letters, and the one that is easier to read where a point is large. A
# language that is not here has Latin letters and takes the first ones for the rest. For Korean the program brings its own
# letters along (Get-LookFaces); those of Windows are for what they lack.
$studioDisplayScripts = @{
    "zh-CN" = "Noto Serif SC, Source Han Serif SC, SimSun", "Microsoft YaHei UI"
    "zh-Hant" = "Noto Serif TC, Source Han Serif TC, PMingLiU, Microsoft JhengHei UI", "Microsoft JhengHei UI"
    ja = "Noto Serif JP, Source Han Serif, Yu Mincho, MS PMincho, Yu Gothic UI", "Yu Gothic UI"
    ko = "Noto Serif KR, Source Han Serif K, Batang, Malgun Gothic", "Malgun Gothic"
}

$studioDisplayLookCode = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace StudioDisplayLook {
    // Movements. A movement first sets the end, so that everything is right even if it never runs, and then shows the way
    // there. One that starts while another moves the same thing takes over.
    public static class Motion {
        public static bool Still; // Windows shows no animations: everything is at its end at once
        // Come is for what happens inside of a window. It is half way after a tenth of its time, so a whole window that comes
        // with it, or leaves with something like it, is there or gone in a single picture. Open and Leave can be seen.
        public static readonly KeySpline Come = new KeySpline(.16, 1, .3, 1), Open = new KeySpline(.3, .3, .2, 1), Leave = new KeySpline(.4, 0, .6, 1), Even = new KeySpline(0, 0, 1, 1);
        class Run { public DependencyObject Target; public DependencyProperty Property; public Action<object> Then; public object State; }
        static readonly List<Run> Moving = new List<Run>(); // one that has been overtaken is not here any more
        static void Forget(DependencyObject target, DependencyProperty property) { Moving.RemoveAll(delegate(Run run) { return run.Target == target && run.Property == property; }); }

        // While the displays change, nothing moves, and what moves is at its end at once. Windows can stop drawing a window for
        // seconds then, and its picture must not stop half way.
        static long restUntil;
        public static bool Resting { get { return System.Diagnostics.Stopwatch.GetTimestamp() < restUntil; } }
        public static void Rest(double seconds) {
            restUntil = System.Diagnostics.Stopwatch.GetTimestamp() + (long)(seconds * System.Diagnostics.Stopwatch.Frequency);
            foreach (Run run in Moving.ToArray()) if (Moving.Remove(run)) { ((IAnimatable)run.Target).BeginAnimation(run.Property, null); if (run.Then != null) run.Then(run.State); }
        }

        // from: null for where it is now. ease: Come, Open, Leave or Even. rate: frames per second, 0 for all of them.
        public static void Go(DependencyObject target, DependencyProperty property, object from, object to, double wait, double time, string ease, int rate, Action<object> then, object state) {
            Forget(target, property); IAnimatable animatable = (IAnimatable)target; object end = to is Rect ? to : Convert.ToDouble(to);
            if (Still || Resting || wait + time <= 0) { animatable.BeginAnimation(property, null); target.SetValue(property, end); if (then != null) then(state); return; }
            object start = from ?? target.GetValue(property);
            KeySpline spline = ease == "Open" ? Open : ease == "Leave" ? Leave : ease == "Even" ? Even : Come; TimeSpan begin = TimeSpan.FromMilliseconds(wait), stop = TimeSpan.FromMilliseconds(wait + time);
            AnimationTimeline line;
            if (to is Rect) {
                RectAnimationUsingKeyFrames frames = new RectAnimationUsingKeyFrames(); line = frames;
                frames.KeyFrames.Add(new DiscreteRectKeyFrame((Rect)start, TimeSpan.Zero)); frames.KeyFrames.Add(new DiscreteRectKeyFrame((Rect)start, begin)); frames.KeyFrames.Add(new SplineRectKeyFrame((Rect)end, stop, spline));
            } else {
                DoubleAnimationUsingKeyFrames frames = new DoubleAnimationUsingKeyFrames(); line = frames; double a = Convert.ToDouble(start);
                frames.KeyFrames.Add(new DiscreteDoubleKeyFrame(a, TimeSpan.Zero)); frames.KeyFrames.Add(new DiscreteDoubleKeyFrame(a, begin)); frames.KeyFrames.Add(new SplineDoubleKeyFrame((double)end, stop, spline));
            }
            line.FillBehavior = FillBehavior.Stop; if (rate > 0) Timeline.SetDesiredFrameRate(line, rate);
            Run now = new Run { Target = target, Property = property, Then = then, State = state }; Moving.Add(now);
            line.Completed += delegate { if (Moving.Remove(now) && then != null) then(state); };
            target.SetValue(property, end); animatable.BeginAnimation(property, line);
        }

        public static void Stop(DependencyObject target, DependencyProperty property) { Forget(target, property); ((IAnimatable)target).BeginAnimation(property, null); }

        public static TranslateTransform Shift(UIElement element) {
            TranslateTransform t = element.RenderTransform as TranslateTransform; if (t == null || t.IsFrozen) { t = new TranslateTransform(); element.RenderTransform = t; } return t;
        }
        public static ScaleTransform Size(UIElement element) {
            ScaleTransform t = element.RenderTransform as ScaleTransform; if (t == null || t.IsFrozen) { t = new ScaleTransform(); element.RenderTransform = t; } return t;
        }
    }

    // Buttons and links next to each other with 20 in between. What does not fit goes on in the next line, 10 below. One
    // that is marked with End stands at the right edge of its line.
    public class ActsPanel : Panel {
        public static readonly DependencyProperty EndProperty = DependencyProperty.RegisterAttached("End", typeof(bool), typeof(ActsPanel));
        const double Gap = 20, Below = 10;

        double Lay(double width, double spare, bool place) {
            double y = 0; int n = InternalChildren.Count, lines = 0;
            for (int first = 0; first < n; ) {
                double used = 0, high = 0; int next = first;
                for (; next < n; next++) {
                    Size size = InternalChildren[next].DesiredSize; double more = (next > first ? Gap : 0) + size.Width;
                    if (next > first && used + more > width + .01) break;
                    used += more; high = Math.Max(high, size.Height);
                }
                if (lines++ > 0) y += Below;
                high += spare;
                for (double x = 0; place && first < next; first++) {
                    UIElement child = InternalChildren[first]; Size size = child.DesiredSize;
                    if ((bool)child.GetValue(EndProperty)) x += width - used;
                    child.Arrange(new Rect(x, y + Math.Floor((high - size.Height + 1) / 2), size.Width, size.Height)); x += size.Width + Gap;
                }
                first = next; y += high;
            }
            return y;
        }
        protected override Size MeasureOverride(Size available) {
            double wide = 0; foreach (UIElement child in InternalChildren) { child.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity)); wide += child.DesiredSize.Width + Gap; }
            double width = double.IsInfinity(available.Width) ? Math.Max(0, wide - Gap) : available.Width; return new Size(width, Lay(width, 0, false));
        }
        protected override Geometry GetLayoutClip(Size slot) { return null; } // links reach a little beyond it
        protected override Size ArrangeOverride(Size size) { Lay(size.Width, Math.Max(0, size.Height - Lay(size.Width, 0, false)), true); return size; }
    }

    // A slider that tells a screen reader "62%", not only 62. Unit is how the language writes the percent sign.
    public class LevelSlider : Slider {
        public string Unit;
        protected override AutomationPeer OnCreateAutomationPeer() { return new LevelPeer(this); }
    }
    public class LevelPeer : SliderAutomationPeer, IValueProvider {
        public LevelPeer(Slider owner) : base(owner) { }
        public override object GetPattern(PatternInterface pattern) { return pattern == PatternInterface.Value ? this : base.GetPattern(pattern); }
        public string Text { get { return Math.Round(((Slider)Owner).Value) + ((LevelSlider)Owner).Unit; } }
        string IValueProvider.Value { get { return Text; } }
        bool IValueProvider.IsReadOnly { get { return false; } }
        void IValueProvider.SetValue(string value) { double number; if (double.TryParse(value.TrimEnd('%', ' ', '\u00A0'), out number)) ((Slider)Owner).Value = Math.Max(0, Math.Min(100, number)); }
    }

    // A line of the menu. A screen reader hears a menu item, with its check mark or its second page.
    public class MenuEntry : Button {
        public static readonly DependencyProperty MarkProperty = DependencyProperty.Register("Mark", typeof(string), typeof(MenuEntry));
        public static readonly DependencyProperty HeldProperty = DependencyProperty.Register("Held", typeof(bool), typeof(MenuEntry));
        public static readonly DependencyProperty OffProperty = DependencyProperty.Register("Off", typeof(bool), typeof(MenuEntry));
        bool? on;
        public string Mark { get { return (string)GetValue(MarkProperty); } set { SetValue(MarkProperty, value); } }
        public bool Held { get { return (bool)GetValue(HeldProperty); } set { SetValue(HeldProperty, value); } } // its second page is open
        public bool Off { get { return (bool)GetValue(OffProperty); } set { SetValue(OffProperty, value); } }    // cannot be used now
        public bool Leads { get; set; }                                                                          // it has a second page
        public bool? On {                                                                                        // null: it has no check mark
            get { return on; }
            set {
                bool? was = on; on = value; AutomationPeer peer = UIElementAutomationPeer.FromElement(this);
                if (peer != null && was.HasValue && value.HasValue && was != value) peer.RaisePropertyChangedEvent(TogglePatternIdentifiers.ToggleStateProperty, was.Value ? ToggleState.On : ToggleState.Off, value.Value ? ToggleState.On : ToggleState.Off);
            }
        }
        protected override AutomationPeer OnCreateAutomationPeer() { return new MenuEntryPeer(this); }
        internal void Press() { OnClick(); }
    }
    public class MenuEntryPeer : ButtonAutomationPeer, IToggleProvider, IExpandCollapseProvider {
        public MenuEntryPeer(MenuEntry owner) : base(owner) { }
        MenuEntry Entry { get { return (MenuEntry)Owner; } }
        protected override AutomationControlType GetAutomationControlTypeCore() { return AutomationControlType.MenuItem; }
        protected override string GetClassNameCore() { return "MenuItem"; }
        protected override bool IsEnabledCore() { return !Entry.Off; }
        public override object GetPattern(PatternInterface pattern) {
            if (pattern == PatternInterface.Toggle) return Entry.On.HasValue ? this : null;
            if (pattern == PatternInterface.ExpandCollapse) return Entry.Leads ? this : null;
            return base.GetPattern(pattern);
        }
        void Press() { if (!Entry.Off) Entry.Press(); }
        void IToggleProvider.Toggle() { Press(); }
        ToggleState IToggleProvider.ToggleState { get { return Entry.On == true ? ToggleState.On : ToggleState.Off; } }
        void IExpandCollapseProvider.Expand() { if (!Entry.Held) Press(); }
        void IExpandCollapseProvider.Collapse() { if (Entry.Held) Press(); }
        ExpandCollapseState IExpandCollapseProvider.ExpandCollapseState { get { return Entry.Held ? ExpandCollapseState.Expanded : ExpandCollapseState.Collapsed; } }
    }

    public static class Tree {
        // The named parts of what a template has made.
        public static Dictionary<string, FrameworkElement> Named(FrameworkElement root) { Dictionary<string, FrameworkElement> all = new Dictionary<string, FrameworkElement>(); Collect(root, all); return all; }
        static void Collect(DependencyObject at, Dictionary<string, FrameworkElement> all) {
            FrameworkElement element = at as FrameworkElement; if (element != null && !string.IsNullOrEmpty(element.Name)) all[element.Name] = element;
            foreach (object child in LogicalTreeHelper.GetChildren(at)) { DependencyObject next = child as DependencyObject; if (next != null) Collect(next, all); }
        }

        // The control around an element that can be pressed, or null.
        public static FrameworkElement Around(DependencyObject at) {
            for (; at != null; at = at is Visual ? VisualTreeHelper.GetParent(at) : LogicalTreeHelper.GetParent(at)) { FrameworkElement element = at as FrameworkElement; if (element is Control && element.Focusable && !string.IsNullOrEmpty(element.Uid)) return element; }
            return null;
        }

        // What the keyboard can reach inside of root, in the order of the Tab key.
        public static List<FrameworkElement> Stops(DependencyObject root) { List<FrameworkElement> list = new List<FrameworkElement>(); Walk(root, list); return list; }
        static void Walk(DependencyObject at, List<FrameworkElement> list) {
            for (int i = 0, n = VisualTreeHelper.GetChildrenCount(at); i < n; i++) {
                DependencyObject next = VisualTreeHelper.GetChild(at, i); FrameworkElement child = next as FrameworkElement; // what stands in a text has something else around it
                if (child != null && (child.Visibility != Visibility.Visible || !child.IsEnabled)) continue;
                if (child is Control && child.Focusable && !string.IsNullOrEmpty(child.Uid)) list.Add(child); else Walk(next, list);
            }
        }
        public static FrameworkElement Find(DependencyObject root, string uid) { foreach (FrameworkElement e in Stops(root)) if (e.Uid == uid) return e; return null; }

        // Whether an element, such as the one that was clicked, belongs to another one. In a text it can be a part of a line, which is not a visual.
        public static bool Inside(DependencyObject outer, object element) {
            for (DependencyObject at = element as DependencyObject; at != null; at = at is Visual ? VisualTreeHelper.GetParent(at) : LogicalTreeHelper.GetParent(at)) if (at == outer) return true;
            return false;
        }

        // How high an element wants to be. What is in it has just changed, and WPF only notices that later.
        public static double High(UIElement element, double width) { Renew(element); element.Measure(new Size(width, double.PositiveInfinity)); return element.DesiredSize.Height; }
        public static double Wide(UIElement element) { Renew(element); element.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity)); return element.DesiredSize.Width; }
        static void Renew(DependencyObject at) {
            UIElement element = at as UIElement; if (element != null) element.InvalidateMeasure();
            for (int i = 0, n = VisualTreeHelper.GetChildrenCount(at); i < n; i++) Renew(VisualTreeHelper.GetChild(at, i));
        }

        // Heading in as few lines as before, but all about as long: the narrowest width that needs no further line. It is
        // never narrower than the longest word, because WPF does not say that a word has been cut.
        public static void Balance(TextBlock block, double width) {
            Func<double, double> high = delegate(double w) { block.Measure(new Size(w, double.PositiveInfinity)); return block.DesiredSize.Height; };
            block.TextWrapping = TextWrapping.WrapWithOverflow; block.MaxWidth = double.PositiveInfinity;
            double full = high(width); if (full <= block.LineHeight * 1.5) return;
            FormattedText words = new FormattedText(block.Text, System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(block.FontFamily, block.FontStyle, block.FontWeight, block.FontStretch), block.FontSize, Brushes.Black, null, TextOptions.GetTextFormattingMode(block), VisualTreeHelper.GetDpi(block).PixelsPerDip);
            double low = Math.Min(width, Math.Ceiling(words.MinWidth) + 1), wide = width;
            if (high(low) <= full) wide = low;
            while (wide - low > 1) { double middle = (low + wide) / 2; if (high(middle) <= full) wide = middle; else low = middle; }
            block.MaxWidth = Math.Ceiling(wide); block.InvalidateMeasure();
        }
    }

    // Windows in pixels, because each screen has a scale of its own.
    public static class Native {
        [StructLayout(LayoutKind.Sequential)] struct Spot { public int X, Y; }
        [StructLayout(LayoutKind.Sequential)] public struct Edges { public int Left, Top, Right, Bottom; }
        [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(Spot point, uint flags);
        [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr monitor, int kind, out uint x, out uint y);
        [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Edges edges);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetLong(IntPtr window, int index);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetLong(IntPtr window, int index, IntPtr value);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr window, int how);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);

        // Whether the last key was already down before. WPF (IsRepeat) only compares it with the key that this program saw last,
        // and one can be held down in another window while ours opens.
        public static bool Repeats;
        static Native() { ComponentDispatcher.ThreadFilterMessage += delegate(ref MSG m, ref bool handled) { if (m.message == 0x100) Repeats = (m.lParam.ToInt64() & 0x40000000) != 0; }; }

        static IntPtr Handle(Window window) { return new WindowInteropHelper(window).EnsureHandle(); }
        public static double ScaleAt(int x, int y) {
            Spot spot; spot.X = x; spot.Y = y; uint a, b; return GetDpiForMonitor(MonitorFromPoint(spot, 2), 0, out a, out b) == 0 ? a / 96.0 : 1;
        }
        public static void Place(Window window, int x, int y, int width, int height) { SetWindowPos(Handle(window), IntPtr.Zero, x, y, width, height, 0x14); } // no change of the order, no focus
        public static Edges Where(Window window) { Edges edges; GetWindowRect(Handle(window), out edges); return edges; }
        public static void AddStyle(Window window, long style) { IntPtr h = Handle(window); SetLong(h, -20, new IntPtr(GetLong(h, -20).ToInt64() | style)); }
        public static void ToFront(Window window) { SetForegroundWindow(Handle(window)); }
        // Whether a click brings the window to the front. Its buttons work all the same.
        public static void Raises(Window window, bool raises) { HwndSource source = HwndSource.FromHwnd(Handle(window)); source.RemoveHook(Behind); if (!raises) source.AddHook(Behind); }
        static IntPtr Behind(IntPtr h, int message, IntPtr w, IntPtr l, ref bool handled) { if (message != 0x21) return IntPtr.Zero; handled = true; return new IntPtr(3); } // MA_NOACTIVATE
        // The screens with their places and scales. Windows says that they have changed for lesser reasons, too.
        delegate bool Found(IntPtr monitor, IntPtr dc, ref Edges edges, IntPtr data); public static string Known;
        [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr dc, IntPtr clip, Found found, IntPtr data);
        static string Screens() {
            string all = "";
            EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr monitor, IntPtr dc, ref Edges e, IntPtr data) {
                uint x, y; GetDpiForMonitor(monitor, 0, out x, out y); all += monitor + ":" + e.Left + "," + e.Top + "," + e.Right + "," + e.Bottom + "," + x + " "; return true;
            }, IntPtr.Zero);
            return all;
        }
        // Calls back when the user minimises the window with the taskbar or the keyboard, and leaves it to that call.
        public static void WatchMinimising(Window window, Action asked) {
            HwndSource.FromHwnd(Handle(window)).AddHook(delegate(IntPtr h, int message, IntPtr w, IntPtr l, ref bool handled) {
                if (message == 0x112 && (w.ToInt64() & 0xFFF0) == 0xF020) { handled = true; asked(); } return IntPtr.Zero;
            });
        }
        public static void Hide(Window window) { ShowWindow(Handle(window), 0); } // without WPF
        // Whether a button of the mouse is pressed, anywhere, or has been since the last call.
        public static bool Pressed() { return (GetAsyncKeyState(1) | GetAsyncKeyState(2)) != 0; }
        // Calls back when the screens or the space that the taskbar leaves have changed, half a second after the last message of
        // that. Until then the taskbar and .NET may not have followed, and WPF can wait for ever for a picture when a window gets
        // another size while the screen is just going.
        public static void WatchScreens(Window window, Action changed) {
            Known = Screens(); System.Windows.Threading.DispatcherTimer wait = new System.Windows.Threading.DispatcherTimer();
            wait.Interval = TimeSpan.FromMilliseconds(500);
            wait.Tick += delegate { wait.Stop(); changed(); };
            HwndSource.FromHwnd(Handle(window)).AddHook(delegate(IntPtr h, int message, IntPtr w, IntPtr l, ref bool handled) {
                if (message == 0x7E && Screens() != Known) { Known = Screens(); Motion.Rest(3); }
                if (message == 0x7E || (message == 0x1A && w.ToInt64() == 0x2F)) { wait.Stop(); wait.Start(); } return IntPtr.Zero;
            });
        }
    }
}
'@

# --- colours and type

# Loads the look. Root is the folder with the .xaml files and, if they are there, the fonts. Failed {param($Exception)}
# gets every error that happens while Windows calls a window, so that a mistake in a window does not end the program.
function Initialize-StudioDisplayTheme {
    param([Parameter(Mandatory = $true)][string]$Root, [bool]$Dark, [bool]$HighContrast, [scriptblock]$Failed)

    $theme = $studioDisplayTheme
    $theme.Root = $Root
    if (-not ("StudioDisplayLook.Motion" -as [type])) {
        Add-Type -TypeDefinition $studioDisplayLookCode -ReferencedAssemblies PresentationCore, PresentationFramework, WindowsBase, System.Xaml, UIAutomationProvider, UIAutomationTypes
    }
    [StudioDisplayLook.Motion]::Still = -not [Windows.SystemParameters]::ClientAreaAnimation
    $theme.Faces = Get-LookFaces -Folder (Join-Path $Root "fonts")
    $theme.Dictionary = Read-LookXaml "StudioDisplayTheme.xaml"
    Set-StudioDisplayTheme -Dark $Dark -HighContrast $HighContrast
    if ($Failed) {
        $theme.Failed = $Failed
        [Windows.Threading.Dispatcher]::CurrentDispatcher.add_UnhandledException({ $_.Handled = $true; & $studioDisplayTheme.Failed $_.Exception })
    }
}

# Changes the colours of everything that is open. Call it too when Windows has switched its animations on or off.
function Set-StudioDisplayTheme {
    param([bool]$Dark, [bool]$HighContrast)

    $theme = $studioDisplayTheme
    $theme.Dark = $Dark
    $theme.HighContrast = $HighContrast
    # All brushes change at once: WPF looks through its windows for every change of a dictionary.
    $palette = New-Object Windows.ResourceDictionary
    foreach ($name in $studioDisplayColors.Keys) {
        $light, $night, $system = $studioDisplayColors[$name]
        $color = if ($HighContrast) { [Windows.SystemColors]::"$($system)Color" }
        else { [Windows.Media.ColorConverter]::ConvertFromString($(if ($Dark) { $night } else { $light })) }
        $brush = New-Object Windows.Media.SolidColorBrush $color
        $brush.Freeze()
        $palette.Add($name, $brush.PSObject.BaseObject)
    }
    $merged = $theme.Dictionary.MergedDictionaries
    if ($merged.Count) { $merged[0] = $palette } else { $merged.Add($palette) }
    $still = -not [Windows.SystemParameters]::ClientAreaAnimation
    if ($still -ne [StudioDisplayLook.Motion]::Still) {
        [StudioDisplayLook.Motion]::Still = $still
        # The movements that belong to the controls are part of their description.
        $fresh = Read-LookXaml "StudioDisplayTheme.xaml"
        foreach ($key in @($fresh.Keys)) { $theme.Dictionary[$key] = $fresh[$key] }
    }
    foreach ($layer in $theme.Layers) { if ($layer.ShadowKey -ne "$Dark $HighContrast") { Set-LookShadow $layer } }
}

function Read-LookXaml {
    param([string]$Name)

    $text = [IO.File]::ReadAllText((Join-Path $studioDisplayTheme.Root $Name))
    if ([StudioDisplayLook.Motion]::Still) { $text = $text -replace '0:0:0\.\d+', '0:0:0' }
    [Windows.Markup.XamlReader]::Parse($text)
}

# The Latin faces: a font and how large it is drawn, compared with the size of the text; and Own, the letters of a language
# that the program brings along, in the normal and in the strong weight. The fonts of the design are used as soon as they
# lie in the folder. WPF does not see fonts that were installed for one user only, so they are named by file.
function Get-LookFaces {
    param([string]$Folder)

    $files = @{}
    foreach ($name in "EBGaramond-Regular", "EBGaramond-SemiBold", "CourierPrime-Regular", "NotoSerifKR-Regular", "NotoSerifKR-SemiBold") {
        $path = Join-Path $Folder "$name.ttf"
        if ([IO.File]::Exists($path)) { $files[$name] = ([Uri]$path).AbsoluteUri.Replace(",", "%2C") } # a comma begins the next font
    }
    $faces = @{
        Text = "Sitka Text", 0.93; Strong = "Sitka Text", 0.93; Display = "Sitka Subheading", 0.99; Number = "Sitka Banner", 1.1
        Word = "Sitka Banner", 1.08; Mono = "Courier New", 1.0; Own = @{}
    }
    if ($files.Count -ge 2 -and $files["EBGaramond-Regular"] -and $files["EBGaramond-SemiBold"]) {
        $regular = "$($files['EBGaramond-Regular'])#EB Garamond"
        $strong = "$($files['EBGaramond-SemiBold'])#EB Garamond SemiBold"
        $faces.Text = $faces.Display = $faces.Number = $regular, 1.07
        $faces.Strong = $strong, 1.04
        $faces.Word = $strong, 1.0
    }
    if ($files["CourierPrime-Regular"]) { $faces.Mono = "$($files['CourierPrime-Regular'])#Courier Prime", 1.0 }
    if ($files["NotoSerifKR-Regular"] -and $files["NotoSerifKR-SemiBold"]) {
        $faces.Own.ko = "$($files['NotoSerifKR-Regular'])#Noto Serif KR", "$($files['NotoSerifKR-SemiBold'])#Noto Serif KR SemiBold"
    }
    $faces
}

# The styles of all texts for a language and a scale. Texts are taken by name, as in {DynamicResource Text.Body}, so a
# window that changes its language only gets another set.
function Get-LookTypes {
    param([string]$Language, [bool]$Cjk, [double]$Scale)

    $theme = $studioDisplayTheme
    $script = if ($studioDisplayScripts[$Language]) { $Language } else { "zh-CN" }
    # On a screen without a high resolution, small letters with thin strokes are hard to read, and Windows' own way to put
    # them on whole pixels helps.
    $coarse = $Scale -lt 1.25
    $key = "$script $Cjk $coarse"
    if ($theme.Types[$key]) { return $theme.Types[$key] }

    $own = $theme.Faces.Own[$script]
    $latin = "0020-007E,00A0-00FF,0152-0153,2013"
    # In a language with Latin letters the quotation marks and dashes are theirs. In Chinese they are as wide as a character.
    $marks = if (-not $Cjk) { "2010-2015,2018-201F,2026" }
    $types = New-Object Windows.ResourceDictionary
    foreach ($name in $studioDisplayTexts.Keys) {
        $face = $studioDisplayTexts[$name][0]
        $size, $line, $base = $studioDisplayTexts[$name][$(if ($Cjk) { 1, 2, 3 } else { 4, 5, 6 })]
        $color = $studioDisplayTexts[$name][7]
        $strong = $face -in "Strong", "Word"
        $plain = $coarse -and $size -lt 14
        $other = $studioDisplayScripts[$script][[int]$plain]
        # They lack the check mark and the arrow of the menu. The Chinese font has the same ones as in the other languages.
        if ($own -and -not $plain) { $other = "$($own[[int]$strong]), Noto Serif SC, $other" }
        $target, $large = $theme.Faces[$face]

        $family = New-Object Windows.Media.FontFamily
        $family.LineSpacing = $line / $size
        $family.Baseline = $base / $size
        foreach ($map in @(@($latin, $target, $large), @($marks, $target, $large), @("", $other, 1.0))) {
            if ($null -eq $map[0]) { continue }
            $entry = New-Object Windows.Media.FontFamilyMap
            if ($map[0]) { $entry.Unicode = $map[0] }
            $entry.Target = $map[1]
            $entry.Scale = $map[2]
            $family.FamilyMaps.Add($entry)
        }
        $style = New-Object Windows.Style ([Windows.Controls.TextBlock])
        $setters = $style.Setters
        $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::FontFamilyProperty, $family.PSObject.BaseObject))
        $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::FontSizeProperty, [double]$size))
        $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::LineHeightProperty, [double]$line))
        $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::LineStackingStrategyProperty, [Windows.LineStackingStrategy]::BlockLineHeight))
        $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::FontWeightProperty, $(if ($strong) { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal })))
        $setters.Add([Windows.Setter]::new([Windows.Documents.Typography]::NumeralStyleProperty, [Windows.FontNumeralStyle]::Lining))
        $setters.Add([Windows.Setter]::new([Windows.Documents.Typography]::NumeralAlignmentProperty, [Windows.FontNumeralAlignment]::Tabular))
        if ($color) { $setters.Add([Windows.Setter]::new([Windows.Controls.TextBlock]::ForegroundProperty, [Windows.DynamicResourceExtension]::new($color))) }
        $types.Add("Text.$name", $style.PSObject.BaseObject)
        $types.Add("Family.$name", $family.PSObject.BaseObject)
    }
    $theme.Types[$key] = $types
    $types
}

# --- controls

# Uid says what a control stands for, Tag what a click on it reports. One that waits stays in its place, so that the
# focus stays on it, but it is paler and reports nothing.
function Set-LookCommand {
    param($Control, [string]$Do, [bool]$Wait)

    $Control.Uid = $Do
    $Control.Tag = if ($Wait) { $null } else { $Do }
    $Control.Opacity = if ($Wait) { 0.45 } else { 1.0 }
    if ($Wait) { $Control.Cursor = [Windows.Input.Cursors]::Arrow } else { $Control.ClearValue([Windows.FrameworkElement]::CursorProperty) }
}

function New-StudioDisplayText {
    param([string]$Style, [string]$Text)

    $block = New-Object Windows.Controls.TextBlock
    $block.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Text.$Style")
    $block.TextWrapping = "Wrap"
    $block.HorizontalAlignment = "Left"
    $block.Text = $Text
    $block
}

function New-StudioDisplayButton {
    param([string]$Label, [string]$Do, [bool]$Wait)

    $button = New-Object Windows.Controls.Button
    $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Primary")
    Set-LookLabel $button $Label
    Set-LookCommand $button $Do $Wait
    $button
}

function New-StudioDisplayLink {
    param([string]$Label, [string]$Do, [bool]$Wait, [string]$Style = "Link")

    $link = New-Object Windows.Controls.Button
    $link.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Link")
    $link.Content = New-Object Windows.Controls.TextBlock
    $link.Content.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Text.$Style")
    Set-LookLabel $link $Label
    Set-LookCommand $link $Do $Wait
    $link
}

function Set-LookText {
    param($Block, [string]$Text)
    if ($Block.Text -cne $Text) { $Block.Text = $Text }
}

function Set-LookLabel {
    param($Control, [string]$Label)

    if ($Control.Content -is [Windows.Controls.TextBlock]) { $Control.Content.Text = $Label } else { $Control.Content = $Label }
    [Windows.Automation.AutomationProperties]::SetName($Control, $Label)
}

# One of several values next to each other. The last one ends where the words of the switches end.
function New-StudioDisplayPick {
    param([object[]]$Picks)

    $all = New-Object Windows.Controls.StackPanel
    $all.Orientation = "Horizontal"
    $all.VerticalAlignment = "Center"
    foreach ($pick in $Picks) {
        $one = New-Object Windows.Controls.RadioButton
        $one.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Pick")
        $one.IsChecked = [bool]$pick.on
        if ($all.Children.Count) { $one.Margin = [Windows.Thickness]::new(13, 0, 0, 0) }
        Set-LookCommand $one $pick.do $false
        [void]$all.Children.Add($one)
    }
    $one.HorizontalContentAlignment = "Right"
    $all
}

function New-StudioDisplaySwitch {
    param([string]$Label, [string[]]$Words, [string]$Do, [bool]$On, [bool]$Wait)

    $switch = New-Object Windows.Controls.Primitives.ToggleButton
    $switch.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Switch")
    $switch.IsChecked = $On
    $switch.Content = $Words
    [Windows.Automation.AutomationProperties]::SetName($switch, $Label)
    Set-LookCommand $switch $Do $Wait
    $switch
}

# Makes the lines of a heading about as long as each other. A browser does that, WPF would leave one word alone in the
# last line. The text must be in its window, because its size comes from there.
function Set-BalancedText {
    param([Parameter(Mandatory = $true)]$Block, [Parameter(Mandatory = $true)][double]$Width)
    [StudioDisplayLook.Tree]::Balance($Block, $Width)
}

# Prepares a text for its lines, as a browser would break and set them. A last word that would fill less than a third of a
# line takes the one before it along; the lines of the repair window (Large) are twice as long. Chinese and Japanese have no
# words between spaces, there it is the last two characters. Where a corner bracket and another mark meet, half a character
# between them is empty; the bracket that is half as wide closes the hole. In Chinese a line can end before an opening
# quotation mark and after a closing one; WPF does not know that. Only next to a character: it must not end before a full
# stop.
function Get-LookProse {
    param([string]$Text, [switch]$Large)

    if ($Text -match '[\u3040-\u30FF\u3400-\u9FFF]') {
        $Text = [regex]::Replace($Text, '(?<=\w)(?=\W?\w\W*$)', [string][char]0x2060)
        $Text = [regex]::Replace($Text, '(?<=[\u3001\u3002\uFF1A])\u300C', [string][char]0xFF62)
        $Text = [regex]::Replace($Text, '\u300D(?=[\u3001\u3002\uFF0C\uFF1B])', [string][char]0xFF63)
        return [regex]::Replace($Text, '(?<=[\u3040-\u30FF\u3400-\u9FFF])(?=[\u2018\u201C])|(?<=[\u2019\u201D])(?=[\u3040-\u30FF\u3400-\u9FFF])', [string][char]0x200B)
    }
    $Text = $Text -replace '-(?=\w\S*$)', "-$([char]0x2060)" # nor does a part of the last word stand there alone
    $Text = $Text -replace '\u2019(?=\u00E0)', "$([char]0x2019)$([char]0x2060)" # or the two marks melt into one
    $short = if ($Text -match '[\uAC00-\uD7A3]') { 5 } else { 10 }
    if ($Large) { $short *= 2 }
    $at = $Text.LastIndexOf(" ")
    if ($at -gt $Text.IndexOf(" ") -and $Text.Length - $at - 1 -le $short) { $Text = $Text.Remove($at, 1).Insert($at, [string][char]0xA0) }
    Join-LookHangul $Text
}

# WPF would end a line in the middle of a Korean word. A word joiner between its letters keeps it whole. And it takes digits
# for a part of the Korean before them, for which Sitka only has figures that hang below the line.
function Join-LookHangul {
    param([string]$Text)

    if ($Text -notmatch '[\uAC00-\uD7A3]') { return $Text }
    $Text = [regex]::Replace($Text, '(?<= )(?=\d)', [string][char]0x200B)
    [regex]::Replace($Text, '(?<=[\uAC00-\uD7A3])(?=\S)|(?<=\S)(?=[\uAC00-\uD7A3])', [string][char]0x2060)
}

# Links beside each other that come too close, because their font is wider than that of the design, get smaller letters.
function Set-LookCrowded {
    param([object[]]$Links, [bool]$Crowded)

    foreach ($link in $Links) {
        $link.Content.SetResourceReference([Windows.FrameworkElement]::StyleProperty, $(if ($Crowded) { "Text.LinkSmall" } else { "Text.Link" }))
        [void][StudioDisplayLook.Tree]::Wide($link) # at once: while the scale of the screen changes, it would keep its old width
    }
}

# These show a text that goes over several lines. A screen reader gets it without the characters that only the lines need.
function Set-LookProse {
    param($Block, [string]$Text, [switch]$Large)

    $Block.Text = Get-LookProse $Text -Large:$Large
    [Windows.Automation.AutomationProperties]::SetName($Block, $Text)
}

function Set-LookTitle {
    param($Block, [string]$Text, [bool]$Cjk, [double]$Width)

    $Block.Text = Join-LookHangul $Text
    if (-not $Cjk) { Set-BalancedText $Block $Width }
    else {
        # It may have been balanced in the language before.
        $Block.ClearValue([Windows.FrameworkElement]::MaxWidthProperty)
        $Block.TextWrapping = "Wrap"
    }
    [Windows.Automation.AutomationProperties]::SetName($Block, $Text)
}

# Whose turn it is, in heavy letters, and what to do.
function Set-LookLead {
    param($Block, [string]$Who, [string]$Text, [string]$Style, [switch]$Large)

    $lead = New-Object Windows.Documents.Run $Who
    $lead.SetResourceReference([Windows.Documents.TextElement]::FontFamilyProperty, "Family.$Style")
    $lead.FontWeight = "SemiBold"
    $prose = Get-LookProse $Text -Large:$Large
    if ($Who.EndsWith([string][char]0xFF1A)) { $prose = $prose -replace '^\u300C', [string][char]0xFF62 } # these two marks meet as well
    $Block.Inlines.Clear()
    $Block.Inlines.Add($lead)
    $Block.Inlines.Add((New-Object Windows.Documents.Run $prose))
    [Windows.Automation.AutomationProperties]::SetName($Block, $Who + $Text)
}

# --- movements

function Start-LookMotion {
    param($Target, $Property, $From, $To, [double]$Wait, [double]$Time, [string]$Ease = "Come", [int]$Rate, [scriptblock]$Then, $State)
    [StudioDisplayLook.Motion]::Go($Target, $Property, $From, $To, $Wait, $Time, $Ease, $Rate, $Then, $State)
}

function Test-LookStill { [StudioDisplayLook.Motion]::Still -or [StudioDisplayLook.Motion]::Resting }

# Shows another text in a cell that cuts off what leaves it: the old one falls out, the new one falls in. A text in which
# only a number has changed is just replaced, or it would turn over every second.
function Set-LookFalling {
    param($Cell, [string]$Text, [string]$Style, [double]$High, [double]$Wait, [double]$Time, [bool]$Still, [scriptblock]$Build, [string]$OldColor)

    $now = $Cell.Tag
    if ($now -and $now.Text -ceq $Text) { return }
    if ($now -and $Text -match '\d' -and ($now.Text -replace '\d+', '#') -ceq ($Text -replace '\d+', '#')) {
        $now.Block.Text = $Text
        $now.Text = $Text
        return
    }
    $block = New-Object Windows.Controls.TextBlock
    $block.SetResourceReference([Windows.FrameworkElement]::StyleProperty, "Text.$Style")
    $block.Text = $Text
    if ($Build) { & $Build $block }
    $old = if ($now) { $now.Block }
    $Cell.Tag = @{ Text = $Text; Block = $block }
    if (-not $old -or $Still -or (Test-LookStill)) {
        $Cell.Children.Clear()
        [void]$Cell.Children.Add($block)
        return
    }
    while ($Cell.Children.Count -gt 1) { $Cell.Children.RemoveAt(0) } # a text that was still on its way out
    if ($OldColor) { $old.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $OldColor) }
    [void]$Cell.Children.Add($block)
    $y = [Windows.Media.TranslateTransform]::YProperty
    Start-LookMotion ([StudioDisplayLook.Motion]::Shift($block)) $y (-1.02 * $High) 0.0 $Wait $Time
    Start-LookMotion ([StudioDisplayLook.Motion]::Shift($old)) $y 0.0 (1.02 * $High) $Wait $Time -State @{ Cell = $Cell; Old = $old } -Then {
        param($State)
        $State.Cell.Children.Remove($State.Old)
    }
}

# --- the band on the left

# Draws the word on the band. Chinese, Japanese and Korean hang down character by character; a word with Latin letters is
# turned as a whole, like the title on the spine of a book, because there are no upright letters below each other in WPF.
# One that is longer than its place is drawn smaller. In the repair window 16 of it stay free: the machine's name begins
# right below, and the two would look like one. Low: the panel of a PC without a built-in one is 62 lower.
function Set-StudioDisplayBandWord {
    param([Parameter(Mandatory = $true)]$Holder, [string]$Word, [bool]$Cjk, [bool]$Large, [bool]$Still, [string]$OldColor, [bool]$Low)

    $bits = @(if ($Cjk) { $Word.ToCharArray() | ForEach-Object { [string]$_ } } else { $Word })
    $most = if ($Large) { 356 } elseif ($Low) { 200 } else { 256 } # what is longer gets smaller, so that it does not come close to the name below it
    $kind = "$(if ($Cjk) { $Word -replace "\S", "#" } else { "turned" }) $most" # words with their spaces at the same places share the cells
    $style = if ($Large) { "WindowWord" } else { "Word" }
    $wide, $high = if ($Cjk) { if ($Large) { 84, 88 } else { 52, 50 } } elseif ($Large) { 116, 372 } else { 70, 256 }
    if ($Holder.Tag -ne $kind) {
        $before = $Holder.Children.Count
        $Holder.Children.Clear()
        $stack = New-Object Windows.Controls.StackPanel
        foreach ($bit in $bits) {
            $cell = New-Object Windows.Controls.Grid
            $cell.Width = $wide
            $cell.Height = if ($bit -eq " ") { 14 } else { $high } # between two words of Korean
            $cell.ClipToBounds = $true
            # The first word of a new kind falls into empty cells, and that of a space stays empty.
            if ($before -or $bit -eq " ") { $cell.Tag = @{ Text = ""; Block = (New-Object Windows.Controls.TextBlock) } }
            [void]$stack.Children.Add($cell)
        }
        $needs = ($stack.Children | Measure-Object Height -Sum).Sum
        if ($Cjk -and $needs -gt $most) { $stack.LayoutTransform = New-Object Windows.Media.ScaleTransform ($most / $needs), ($most / $needs) }
        [void]$Holder.Children.Add($stack)
        $Holder.Tag = $kind
    }
    $build = {
        param($Block)
        $Block.HorizontalAlignment = "Center"
        $Block.VerticalAlignment = "Top"
    }
    $index = 0
    foreach ($cell in $Holder.Children[0].Children) {
        if ($bits[$index] -ne " ") { Set-LookFalling -Cell $cell -Text $bits[$index] -Style $style -High $high -Wait ($index * 45) -Time $(if ($Cjk) { 400 } else { 460 }) -Still $Still -Build $build -OldColor $OldColor }
        $index++
    }
    if ($Cjk -or $cell.Tag.Turned) { return }
    $cell.Tag.Turned = $true
    $block = $cell.Tag.Block
    [Windows.Media.TextOptions]::SetTextFormattingMode($block, "Ideal")
    $block.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
    $size = [Math]::Min(1.0, $most / $block.DesiredSize.Width)
    $block.LayoutTransform = New-Object Windows.Media.MatrixTransform 0, $size, (-$size), 0, 0, 0
}

# Shows the tone, the word and the percentage on a band. Parts are the named elements of the window.
function Set-LookBand {
    param($Layer, $Model, $Words, [bool]$Large, [bool]$Still)

    $parts = $Layer.Parts
    $leaving = ""
    $tone = if ($Model.tone -eq "none") { "run" } else { $Model.tone }
    if ($Layer.Tone -ne $tone) {
        $was = $Layer.Tone
        $Layer.Tone = $tone
        $parts.Band.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty, "Band.$tone")
        if ($was -and -not $Still -and -not (Test-LookStill)) {
            # The old colour goes down and out; the word that leaves with it keeps its own.
            $leaving = "Band.$was.Text"
            $parts.Wash.SetResourceReference([Windows.Shapes.Shape]::FillProperty, "Band.$was")
            $parts.Wash.Visibility = "Visible"
            Start-LookMotion ([StudioDisplayLook.Motion]::Size($parts.Wash)) ([Windows.Media.ScaleTransform]::ScaleYProperty) 1.0 0.0 0 420 -State $parts.Wash -Then { param($Wash) $Wash.Visibility = "Collapsed" }
        }
        $parts.Band.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, "Band.$tone.Text")
    }
    Set-StudioDisplayBandWord -Holder $parts.Word -Word $Model.word -Cjk $Words.cjk -Large $Large -Still $Still -OldColor $leaving -Low ($Model.inner -and -not $Model.inner.exists)

    # The percentage takes the place of the machine's name. It follows the repair, and where it jumps it counts up.
    # Nobody reads it out by itself, but a screen reader finds it in a progress bar that cannot be seen.
    Set-LookText $parts.PercentUnit $Words.unit
    $bar = $parts.Progress
    $shown = $null -ne $Model.pct
    if ($shown -ne $Layer.Counting) {
        $first = $null -eq $Layer.Counting
        $Layer.Counting = $shown
        $bar.Visibility = if ($shown) { "Visible" } else { "Collapsed" }
        $time = if ($first -or $Still) { 0 } else { 240 }
        # What is only clear as glass would still be read out.
        if ($shown) { $parts.Percent.Visibility = "Visible" }
        Start-LookMotion $parts.Percent ([Windows.UIElement]::OpacityProperty) $null $(if ($shown) { 1.0 } else { 0.0 }) 0 $time -State $parts.Percent -Then { param($Percent) if (-not $Percent.Opacity) { $Percent.Visibility = "Hidden" } }
        Start-LookMotion $parts.Machine ([Windows.UIElement]::OpacityProperty) $null $(if ($shown) { 0.0 } else { 1.0 }) 0 $time
        if ($shown) { [StudioDisplayLook.Motion]::Stop($bar, [Windows.Controls.Primitives.RangeBase]::ValueProperty); $bar.Value = $Model.pct; $Layer.Percent = $Model.pct }
    }
    if ($shown -and $Model.pct -ne $Layer.Percent) {
        $jump = [Math]::Floor($Model.pct + 0.5) - $bar.Value -ge 4
        $Layer.Percent = $Model.pct
        Start-LookMotion $bar ([Windows.Controls.Primitives.RangeBase]::ValueProperty) $null ([double]$Model.pct) 0 $(if ($jump -and -not $Still) { 500 } else { 0 })
    }
    [Windows.Automation.AutomationProperties]::SetName($bar, $(if ($Model.bar) { $Model.bar } else { $Words.btn.repair }))
}

# --- a brightness

# Returns a slider with everything around it: what it reports, its number and whether it is being dragged. Do is
# bright:external or bright:internal. While it moves it reports Do and the percentage, then Do:end; if the user takes the
# drag back with Esc, Do:cancel and the percentage before it. When the slider goes away during a drag, Do:cancel comes
# without a percentage: nothing must be written any more.
function New-StudioDisplaySlider {
    param($Layer, [string]$Do, [string]$Style, [double]$Width, $Holder, $Number, $Unit)

    $slider = New-Object StudioDisplayLook.LevelSlider
    $slider.SetResourceReference([Windows.FrameworkElement]::StyleProperty, $Style)
    $slider.Maximum = 100
    $slider.Width = $Width
    $slider.HorizontalAlignment = "Left"
    $slider.VerticalAlignment = "Top"
    $slider.Visibility = "Collapsed"
    $slider.Uid = $Do
    $handle, $rail = if ($Style -eq "Level") { 16, 18 } else { 12, 15 }
    $dots = $studioDisplayTheme.Dictionary["Dots"].LoadContent()
    $dots.Width = $Width
    $dots.Margin = [Windows.Thickness]::new(0, $rail, 0, 0)
    [void]$Holder.Children.Add($slider)
    [void]$Holder.Children.Add($dots)
    $level = @{
        Layer = $Layer; Do = $Do; Slider = $slider; Dots = $dots; Width = $Width; Handle = $handle; Number = $Number; Unit = $Unit
        On = $false; Percent = $null; Levels = $null; Drag = $false; From = 0; Offset = 0.0; Silent = $false; Turned = 0; TurnedAt = 0
    }
    $slider.Tag = $level
    $slider.add_Loaded({ Show-LookLevel $this.Tag })
    $slider.add_ValueChanged({ if ($this.Tag.On -and -not $this.Tag.Silent) { Set-LookLevelByUser $this.Tag $this.Value; Send-LookDo $this.Tag.Layer "$($this.Tag.Do):end" } }) # from a screen reader
    $slider.add_PreviewKeyDown({ Invoke-LookLevelKey $this.Tag $_ })
    $slider.add_PreviewMouseWheel({ Step-LookWheel $this.Tag $_.Delta $_.Timestamp; $_.Handled = $true })
    $slider.add_PreviewMouseLeftButtonDown({ Start-LookLevelDrag $this.Tag $_.GetPosition($this).X; $_.Handled = $true })
    $slider.add_PreviewMouseMove({
        $level = $this.Tag
        if ($level.Drag) { Set-LookLevelByUser $level ((Get-LookLevelAt $level $_.GetPosition($this).X) + $level.Offset); $_.Handled = $true }
    })
    $slider.add_PreviewMouseLeftButtonUp({ if ($this.Tag.Drag) { Stop-LookLevelDrag $this.Tag "end"; $_.Handled = $true } })
    $slider.add_LostMouseCapture({ if ($this.Tag.Drag) { Stop-LookLevelDrag $this.Tag "end" } })
    $level
}

function Set-LookLevelWidth {
    param([hashtable]$Level, [double]$Width)

    $Level.Width = $Level.Slider.Width = $Level.Dots.Width = $Width
    Show-LookLevel $Level
}

function Get-LookLevelAt {
    param([hashtable]$Level, [double]$X)
    ($X - $Level.Handle / 2) / ($Level.Width - $Level.Handle) * 100
}

function Start-LookLevelDrag {
    param([hashtable]$Level, [double]$X)

    $at = Get-LookLevelAt $Level $X
    $from = $Level.Percent / 100 * ($Level.Width - $Level.Handle)
    # Taken by the handle, it does not jump. Anywhere else, it comes to the mouse.
    $Level.Offset = if ($X -ge $from -and $X -le $from + $Level.Handle) { $Level.Percent - $at } else { 0 }
    $Level.From = $Level.Percent
    $Level.Drag = $true
    [void]$Level.Slider.Focus()
    [void]$Level.Slider.CaptureMouse()
    Set-LookLevelByUser $Level ($at + $Level.Offset)
}

function Stop-LookLevelDrag {
    param([hashtable]$Level, [string]$How, [switch]$Void)

    $Level.Drag = $false
    $Level.Slider.ReleaseMouseCapture()
    if ($Void) { Send-LookDo $Level.Layer "$($Level.Do):cancel" $null; return }
    if ($How -eq "cancel") { Set-LookLevel $Level $Level.From $true; Send-LookDo $Level.Layer "$($Level.Do):cancel" $Level.From }
    else { Send-LookDo $Level.Layer "$($Level.Do):end" }
}

function Test-LookShift { [bool]([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift) }

function Invoke-LookLevelKey {
    param([hashtable]$Level, $KeyEvent)

    $small = if (Test-LookShift) { 1 } else { 5 }
    switch ([string]$KeyEvent.Key) {
        { $_ -in "Right", "Up" } { Step-LookLevel $Level $small }
        { $_ -in "Left", "Down" } { Step-LookLevel $Level (-$small) }
        { $_ -in "PageUp", "Prior" } { Step-LookLevel $Level 10 }
        { $_ -in "PageDown", "Next" } { Step-LookLevel $Level -10 }
        "Home" { Step-LookLevel $Level -100 }
        "End" { Step-LookLevel $Level 100 }
        default { return }
    }
    $KeyEvent.Handled = $true
}

# A notch of a mouse wheel is 120 and moves by 5 %. A touchpad and a fine wheel send small parts of it, which add up. What is
# left of them is forgotten when the direction changes and after a second without any.
function Step-LookWheel {
    param([hashtable]$Level, [int]$Delta, [double]$At)

    if ($Level.Turned * $Delta -lt 0 -or [Math]::Abs($At - $Level.TurnedAt) -gt 1000) { $Level.Turned = 0 }
    $Level.TurnedAt = $At
    $Level.Turned += $Delta
    $way = [Math]::Sign($Level.Turned)
    while ($Level.Turned * $way -ge 120) {
        $Level.Turned -= 120 * $way
        Step-LookLevel $Level (5 * $way)
    }
}

# Moves by some percent, but at least to the next level of a panel that has only a few.
function Step-LookLevel {
    param([hashtable]$Level, [int]$By)

    if (-not $Level.On -or $Level.Drag) { return }
    $to = $Level.Percent + $By
    if ($Level.Levels -and (Get-LookLevel $Level $to) -eq $Level.Percent) {
        $further = @($Level.Levels | Where-Object { ($_ - $Level.Percent) * $By -gt 0 } | Sort-Object { [Math]::Abs($_ - $Level.Percent) })
        if ($further.Count) { $to = $further[0] } # it can be 0
    }
    Set-LookLevelByUser $Level $to
    Send-LookDo $Level.Layer "$($Level.Do):end"
}

function Get-LookLevel {
    param([hashtable]$Level, [double]$Percent)

    $value = [int][Math]::Floor([Math]::Max(0, [Math]::Min(100, $Percent)) + 0.5)
    if (-not $Level.Levels) { return $value }
    $best = $null
    foreach ($known in $Level.Levels) { if ($null -eq $best -or [Math]::Abs($known - $value) -lt [Math]::Abs($best - $value)) { $best = $known } }
    $best
}

function Set-LookLevelByUser {
    param([hashtable]$Level, [double]$Percent)

    $value = Get-LookLevel $Level $Percent
    if ($value -eq $Level.Percent) { return }
    Set-LookLevel $Level $value (-not $Level.Drag)
    Send-LookDo $Level.Layer $Level.Do $value
}

# Puts a slider and its number to a percentage. Without one the number is a dash. The slider is there only while it can be
# used (On); in its place there is a dotted line, and the number, if it is known, is paler.
function Set-LookLevel {
    param([hashtable]$Level, $Percent, [bool]$Glide, [bool]$On = $true)

    if ($null -ne $Percent) { $Percent = [int][Math]::Floor($Percent + 0.5) }
    $usable = $On -and $null -ne $Percent
    if ($Level.Drag -and -not $usable) { Stop-LookLevelDrag $Level -Void }
    $was = if ($Level.On) { $Level.Percent }
    $Level.On = $usable
    $Level.Percent = $Percent
    if ($null -ne $Percent) {
        $Level.Silent = $true
        $Level.Slider.Value = $Percent
        $Level.Silent = $false
    }
    $Level.Slider.Visibility = if ($usable) { "Visible" } else { "Collapsed" }
    $Level.Dots.Visibility = if ($usable) { "Collapsed" } else { "Visible" }
    $text = if ($null -ne $Percent) { "$Percent" } else { [string][char]0x2014 }
    Set-LookText $Level.Number $text
    $words = $Level.Layer.Words
    Set-LookText $Level.Unit $words.unit
    $Level.Slider.Unit = $words.unit
    $Level.Unit.Visibility = if ($null -ne $Percent) { "Visible" } else { "Collapsed" }
    # A dash is drawn a little higher or lower than a number, so that it stands where the middle of a number is. That of
    # the Chinese font is lower than that of the Latin one.
    $Level.Number.Margin = if ($null -ne $Percent) { [Windows.Thickness]::new(0) }
    elseif ($Level.Handle -eq 16) { [Windows.Thickness]::new(0, $(if ($words.cjk) { -2 } else { 2 }), $(if ($words.cjk) { 1.5 } else { 0 }), 0) }
    else { [Windows.Thickness]::new(0, $(if ($words.cjk) { -2 } else { 0 }), $(if ($words.cjk) { 1 } else { 0 }), 0) }
    $color = if ($usable) { "Strong" } else { "Muted" }
    if ($Level.Color -ne $color) {
        $Level.Color = $color
        foreach ($block in $Level.Number, $Level.Unit) { $block.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $color) }
    }
    if ($usable) { Show-LookLevel $Level -Glide:($Glide -and $null -ne $was) }
}

function Show-LookLevel {
    param([hashtable]$Level, [switch]$Glide)

    $slider = $Level.Slider
    if ($null -eq $Level.Percent) { return }
    [void]$slider.ApplyTemplate()
    if (-not $slider.Template) { return } # not in its window yet
    $handle = $slider.Template.FindName("Handle", $slider)
    if (-not $handle) { return }
    $bar = $slider.Template.FindName("Bar", $slider)
    $x = $Level.Percent / 100 * ($Level.Width - $Level.Handle)
    $time = if ($Glide) { 160 } else { 0 }
    Start-LookMotion ([StudioDisplayLook.Motion]::Shift($handle)) ([Windows.Media.TranslateTransform]::XProperty) $null $x 0 $time
    Start-LookMotion ([StudioDisplayLook.Motion]::Size($bar)) ([Windows.Media.ScaleTransform]::ScaleXProperty) $null (($x + 3) / $Level.Width) 0 $time
}

# The line turns the corner and pushes the handle to where the brightness is.
function Start-LookReach {
    param([hashtable]$Level, [double]$Wait, [double]$Time)

    if ($null -eq $Level.Percent -or (Test-LookStill)) { return }
    $slider = $Level.Slider
    [void]$slider.ApplyTemplate()
    $handle = $slider.Template.FindName("Handle", $slider)
    $x = $Level.Percent / 100 * ($Level.Width - $Level.Handle)
    Start-LookMotion ([StudioDisplayLook.Motion]::Shift($handle)) ([Windows.Media.TranslateTransform]::XProperty) 0.0 $x $Wait $Time
    Start-LookMotion ([StudioDisplayLook.Motion]::Size($slider.Template.FindName("Bar", $slider))) ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.0 (($x + 3) / $Level.Width) $Wait $Time
    Start-LookMotion $handle ([Windows.UIElement]::OpacityProperty) 0.0 1.0 $Wait ($Time * 0.08) "Even"
}

# --- what the four windows have in common

# Makes a window without a frame of Windows around a template of a .xaml file. A layer holds the window, its named parts,
# where its reports go, what is drawn, and Draw, which draws it again.
function New-LookLayer {
    param([string]$Name, $Templates, [scriptblock]$Invoke, [scriptblock]$Draw)

    $window = New-Object Windows.Window
    $window.WindowStyle = "None"
    $window.ResizeMode = "NoResize"
    $window.AllowsTransparency = $true
    $window.Background = [Windows.Media.Brushes]::Transparent
    $window.ShowInTaskbar = $false
    $window.Topmost = $true
    $window.WindowStartupLocation = "Manual"
    $window.UseLayoutRounding = $true
    $window.SnapsToDevicePixels = $true
    $window.Title = "Studio Display XDR"
    $window.Tag = ""
    $window.Resources.MergedDictionaries.Add($studioDisplayTheme.Dictionary)
    $window.Resources.MergedDictionaries.Add((New-Object Windows.ResourceDictionary))
    $stage = $Templates[$Name].LoadContent()
    $window.Content = $stage
    $layer = @{
        Name = $Name; Window = $window; Stage = $stage; Parts = [StudioDisplayLook.Tree]::Named($stage); Invoke = $Invoke; Draw = $Draw
        Shown = $false; Turn = 0; CloseDo = "away"; Model = $null; Language = ""; Scale = 0.0; Zoom = 1.0; Words = $null; Silent = $false
        Tone = ""; Counting = $null; Percent = $null; Shadows = @(); AskedAt = 0
    }
    $window.DataContext = $layer
    $window.add_PreviewKeyDown({ $this.Tag = "keys" })
    $window.add_PreviewMouseDown({ $this.Tag = "" })
    $window.add_DpiChanged({ Set-LookScale $this.DataContext $_.NewDpi.PixelsPerInchX })
    # Alt+F4 only asks for it. Close-StudioDisplayWindows really closes the windows, and WPF does not allow that in the middle of
    # this event. So whoever is asked learns it after the event.
    $window.add_Closing({
        if ($this.DataContext.Ended) { return }
        $_.Cancel = $true
        [void]$this.Dispatcher.BeginInvoke([Action[object]] { param($Layer) Send-LookDo $Layer $Layer.CloseDo }, $this.DataContext)
    })
    $stage.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler] {
        param($Source, $Click)
        $control = $Click.OriginalSource
        if ($control -isnot [Windows.Controls.Primitives.ToggleButton] -and $control.Tag -is [string]) { Send-LookDo $Source.DataContext $control.Tag }
    })
    $stage.add_PreviewMouseLeftButtonDown({
        $spot = $this.PointToScreen($_.GetPosition($this))
        if (Test-LookStrayPress $this.DataContext $_.OriginalSource $spot.X $spot.Y $_.Timestamp) { $_.Handled = $true }
    })
    $turned = [Windows.RoutedEventHandler] {
        param($Source, $Change)
        # Not only a click turns a switch, a screen reader does it too.
        $layer = $Source.DataContext
        $switch = $Change.OriginalSource
        if ($layer.Silent -or ($switch -is [Windows.Controls.RadioButton] -and -not $switch.IsChecked)) { return } # another one was chosen
        if ($switch.Tag -is [string]) { Send-LookDo $layer $switch.Tag; return }
        $layer.Silent = $true
        $switch.IsChecked = -not $switch.IsChecked
        $layer.Silent = $false
    }
    $stage.AddHandler([Windows.Controls.Primitives.ToggleButton]::CheckedEvent, $turned)
    $stage.AddHandler([Windows.Controls.Primitives.ToggleButton]::UncheckedEvent, $turned)
    $studioDisplayTheme.Layers.Add($layer)
    $layer
}

# Takes everything off the screen when WPF can no longer draw. It would only say so again, so Windows does it.
function Clear-StudioDisplayWindows {
    foreach ($layer in $studioDisplayTheme.Layers) {
        $layer.Shown = $false
        [StudioDisplayLook.Native]::Hide($layer.Window)
    }
}

# Ends every window for good, for example before the tray leaves.
function Close-StudioDisplayWindows {
    $open = @($studioDisplayTheme.Layers | Where-Object { $_.Shown -and $_.Window.WindowState -eq "Normal" })
    if ($open.Count -and -not (Test-LookStill)) {
        # "Quit" or "Close" was in one of them. It fades as the others do, and the program waits for it.
        foreach ($layer in $open) {
            $layer.Shown = $false # from now on it takes neither clicks nor keys
            $layer.Stage.IsHitTestVisible = $false
            Start-LookMotion $layer.Stage ([Windows.UIElement]::OpacityProperty) $null 0.0 0 180 "Leave"
        }
        $clock = New-Object Windows.Threading.DispatcherTimer
        $clock.Interval = [TimeSpan]::FromMilliseconds(220)
        $clock.Tag = New-Object Windows.Threading.DispatcherFrame
        $clock.add_Tick({ $this.Stop(); $this.Tag.Continue = $false })
        $clock.Start()
        [Windows.Threading.Dispatcher]::PushFrame($clock.Tag)
    }
    foreach ($layer in $studioDisplayTheme.Layers) {
        $layer.Shown = $false
        $layer.Ended = $true
        $layer.Window.Close()
    }
    $studioDisplayTheme.Layers.Clear()
}

# Returns whether a press is the second half of a double click that meets something else than the first one did: what stood
# there has made room for another button, or one of our windows has opened under the mouse. At is in milliseconds.
function Test-LookStrayPress {
    param([hashtable]$Layer, $Source, [double]$X, [double]$Y, [double]$At)

    $control = [StudioDisplayLook.Tree]::Around($Source)
    $what = if ($control) { "$($Layer.Name) $($control.Uid)" }
    $last = $studioDisplayTheme.Press
    $time = [Math]::Max(700, [Windows.Forms.SystemInformation]::DoubleClickTime)
    if ($last -and $last.What -ne $what -and [Math]::Abs($At - $last.At) -lt $time -and [Math]::Abs($X - $last.X) -le 12 -and [Math]::Abs($Y - $last.Y) -le 12) { return $true }
    # A press beside everything has changed nothing, so the next one is meant.
    $studioDisplayTheme.Press = if ($what) { @{ What = $what; X = $X; Y = $Y; At = $At } }
    $false
}

# Reports what the user does. A window that is on its way out takes nothing any more.
function Send-LookDo {
    param([hashtable]$Layer, [string]$Do, $Value)
    if ($Layer.Shown) { [void](& $Layer.Invoke $Do $Value) }
}

# The panel and the menu close when another window gets the focus. One of ours that opens in their place is none.
function Add-LookAway {
    param([hashtable]$Layer)

    $Layer.Window.add_Deactivated({
        $layer = $this.DataContext
        if (-not $layer.Shown) { return }
        [void]$this.Dispatcher.BeginInvoke([Action[object]] {
            param($Layer)
            foreach ($other in $studioDisplayTheme.Layers) { if ($other.Name -in "Panel", "Menu" -and $other.Shown -and $other.Window.IsActive) { return } }
            Send-LookDo $Layer "away"
        }, [object[]]@(, $layer))
    })
}

# The texts of a window follow its language and the scale of its screen. Returns whether they have changed: then lines can
# break elsewhere, and everything that was measured has to be drawn again.
function Set-LookLanguage {
    param([hashtable]$Layer, [string]$Language)

    $scale = if ($Layer.Scale) { $Layer.Scale } else { 2.0 }
    if ($Layer.Language -eq $Language -and $Layer.Typed -eq $scale * $Layer.Zoom) { return $false }
    if ($Layer.Language -ne $Language) { $Layer.Words = Get-PanelWords @{ lang = $Language } }
    $Layer.Language = $Language
    $Layer.Typed = $scale * $Layer.Zoom
    $types = Get-LookTypes -Language $Language -Cjk $Layer.Words.cjk -Scale $Layer.Typed
    if (-not [object]::ReferenceEquals($Layer.Window.Resources.MergedDictionaries[1], $types)) { $Layer.Window.Resources.MergedDictionaries[1] = $types }
    [Windows.Media.TextOptions]::SetTextFormattingMode($Layer.Stage, $(if ($scale -le 1.25) { "Display" } else { "Ideal" }))
    $Layer.Stage.Language = [Windows.Markup.XmlLanguage]::GetLanguage($Layer.Words.tag)
    $true
}

function Set-LookScale {
    param([hashtable]$Layer, [double]$Dpi)

    $Layer.Scale = $Dpi / 96
    if ($Layer.Model) { & $Layer.Draw $Layer }
}

# --- the shadow

# A blurred rectangle that is 12 smaller on every side and 18 lower, drawn once. DropShadowEffect cannot make it smaller,
# and it would draw it again for every picture of a movement. One that has to grow is cut in three, and only the middle
# is stretched.
function Add-LookShadow {
    param([hashtable]$Layer, $Holder, [double]$Height, [bool]$Grows)

    $Layer.Shadows += @{ Holder = $Holder; Width = 0.0; Height = $Height; Grows = $Grows }
}

# Sets how wide the sheets of a window are, in the order of their shadows, and how high, if that is not left to what is on
# them. Returns whether one of them had another size before.
function Set-LookSheets {
    param([hashtable]$Layer, [double[]]$Wide, [double[]]$High)

    $changed = $false
    for ($index = 0; $index -lt $Wide.Count; $index++) {
        $shadow = $Layer.Shadows[$index]
        $height = if ($High) { $High[$index] } else { $shadow.Height }
        if ($shadow.Width -eq $Wide[$index] -and $shadow.Height -eq $height) { continue }
        $changed = $true
        $shadow.Width = $Wide[$index]
        $shadow.Height = $height
        $shadow.Holder.Parent.Width = $Wide[$index] + 120
    }
    if ($changed) {
        $Layer.Wide = $Wide
        Set-LookShadow $Layer
    }
    $changed
}

function Set-LookShadow {
    param([hashtable]$Layer)

    $Layer.ShadowKey = "$($studioDisplayTheme.Dark) $($studioDisplayTheme.HighContrast)"
    foreach ($shadow in $Layer.Shadows) {
        $holder = $shadow.Holder
        $holder.Children.Clear()
        if ($studioDisplayTheme.HighContrast) { continue }
        $image = New-LookShadowImage $shadow.Width $shadow.Height
        $pieces = , $image
        if ($shadow.Grows) {
            if (-not $holder.RowDefinitions.Count) {
                foreach ($size in 200, 0, 200) {
                    $row = New-Object Windows.Controls.RowDefinition
                    $row.Height = if ($size) { [Windows.GridLength]::new($size) } else { [Windows.GridLength]::new(1, "Star") }
                    $holder.RowDefinitions.Add($row)
                }
            }
            $pieces = foreach ($part in @(0, 100), @(([int]($image.PixelHeight / 2) - 2), 4), @(($image.PixelHeight - 100), 100)) {
                New-Object Windows.Media.Imaging.CroppedBitmap $image, ([Windows.Int32Rect]::new(0, $part[0], $image.PixelWidth, $part[1]))
            }
        }
        $index = 0
        foreach ($piece in $pieces) {
            # An image would ask for its own size; a rectangle takes that of the sheet.
            $picture = New-Object Windows.Shapes.Rectangle
            $picture.Fill = New-Object Windows.Media.ImageBrush $piece
            [Windows.Controls.Grid]::SetRow($picture, $index)
            [void]$holder.Children.Add($picture)
            $index++
        }
    }
}

function New-LookShadowImage {
    param([double]$Width, [double]$Height)

    $around = 60
    $rectangle = New-Object Windows.Shapes.Rectangle
    $rectangle.Width = $Width - 24
    $rectangle.Height = $Height - 24
    $rectangle.Fill = if ($studioDisplayTheme.Dark) { "#000000" } else { "#001122" }
    $rectangle.Opacity = if ($studioDisplayTheme.Dark) { 0.7 } else { 0.34 }
    $canvas = New-Object Windows.Controls.Canvas
    $canvas.Width = $Width + 2 * $around
    $canvas.Height = $Height + 2 * $around
    [Windows.Controls.Canvas]::SetLeft($rectangle, $around + 12)
    [Windows.Controls.Canvas]::SetTop($rectangle, $around + 12 + 18)
    [void]$canvas.Children.Add($rectangle)
    $canvas.Effect = New-Object Windows.Media.Effects.BlurEffect -Property @{ Radius = 60; KernelType = "Gaussian" }
    $canvas.Measure([Windows.Size]::new($canvas.Width, $canvas.Height))
    $canvas.Arrange([Windows.Rect]::new(0, 0, $canvas.Width, $canvas.Height))
    # Half the resolution is enough for something without an edge.
    $image = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]($canvas.Width / 2)), ([int]($canvas.Height / 2)), 48, 48, ([Windows.Media.PixelFormats]::Pbgra32)
    $image.Render($canvas)
    $image.Freeze()
    $image
}

# --- showing and hiding

# The text size that the user has set in Windows, as a factor.
function Get-LookTextScale {
    if ($studioDisplayTheme.TextScale) { return $studioDisplayTheme.TextScale }
    try { ([Windows.UI.ViewManagement.UISettings, Windows.UI.ViewManagement, ContentType = WindowsRuntime]::new()).TextScaleFactor } catch { 1.0 }
}

# Returns the screen at a rectangle in pixels, or the main screen: the space that the taskbar leaves and the scale.
function Get-LookScreen {
    param($Near)

    # These two ask Windows. The list of .NET (AllScreens) is still the old one while it tells that the screens have changed.
    $screen = $null
    if ($Near -and $Near.Width) { $screen = [Windows.Forms.Screen]::FromRectangle($Near); if (-not $screen.Bounds.IntersectsWith($Near)) { $screen = $null } }
    $found = [bool]$screen
    if (-not $screen) { $screen = [Windows.Forms.Screen]::FromPoint([Drawing.Point]::Empty) } # the main one begins there
    $work = $screen.WorkingArea
    @{ Work = $work; Found = $found; Scale = [StudioDisplayLook.Native]::ScaleAt($work.Left + $work.Width / 2, $work.Top + $work.Height / 2) }
}

# Gives a window its size and its place in pixels. Zoom makes all of it larger with the text size of Windows, and smaller
# where the screen is too low for it. Windows makes no window higher than the screen, so where there is no space for the
# shadow it goes without: at the upper edge, or at both of a window that stands in the middle.
function Set-LookPlace {
    param([hashtable]$Layer, [hashtable]$Screen, [double]$Width, [double]$Height, [double]$Zoom, [double]$Right, [double]$Bottom, [switch]$Middle)

    if ($Zoom -ne $Layer.Zoom) { $Layer.Stage.LayoutTransform = New-Object Windows.Media.ScaleTransform $Zoom, $Zoom }
    $Layer.Zoom = $Zoom
    $Layer.Scale = $Screen.Scale
    $unit = $Zoom * $Screen.Scale
    $over = [Math]::Max(0.0, $Height - $Screen.Work.Height / $unit)
    $below = if ($Middle) { $over / 2 } else { 0 }
    $margin = [Windows.Thickness]::new(0, $below - $over, 0, -$below)
    $sheet = if ($Layer.Parts["Reveal"]) { $Layer.Parts.Reveal } else { $Layer.Parts.Sheet }
    if ($sheet.Margin -ne $margin) { $sheet.Margin = $margin }
    $wide = [int][Math]::Ceiling($Width * $unit)
    $high = [int][Math]::Ceiling(($Height - $over) * $unit)
    $left = [int][Math]::Round($Right) - $wide
    $top = [int][Math]::Round($Bottom - $below * $unit) - $high
    # On its way to a screen with another scale, Windows gives the window another size. The second call sets it right.
    foreach ($time in 1, 2) { [StudioDisplayLook.Native]::Place($Layer.Window, $left, $top, $wide, $high) }
}

function Show-LookLayer {
    param([hashtable]$Layer, [bool]$ByKeyboard, [bool]$Activate = $true, [scriptblock]$Place)

    $Layer.Turn++ # what was still leaving stays
    $Layer.Shown = $true
    $window = $Layer.Window
    $window.Tag = if ($ByKeyboard) { "keys" } else { "" }
    # It may still have been on its way out.
    $Layer.Stage.IsHitTestVisible = $true
    [StudioDisplayLook.Motion]::Stop($Layer.Stage, [Windows.UIElement]::OpacityProperty)
    # The first time, and when the window gets another size, Windows is given a picture before the movement has begun. All of the
    # window would be there, go, and come again.
    $Layer.Stage.Opacity = 0
    try {
        $window.Show()
        # A hidden window may learn the scale of its new screen only now, and change its size.
        if ($Place) { & $Place $Layer }
    }
    finally { $Layer.Stage.Opacity = 1 }
    if ($Activate) {
        [void]$window.Activate()
        [StudioDisplayLook.Native]::ToFront($window)
    }
}

# Uncovers a sheet with its shadow, from its lower or its upper edge. High is that of the sheet, without the shadow; Beyond is
# how much of the shadow on the other side comes with it. Then also learns whether the sheet is still as this has left it: it
# may have been covered or uncovered once more.
function Start-LookReveal {
    param($Sheet, [string]$From, [double]$High, [double]$Time, [switch]$Cover, [double]$Beyond = 60, [scriptblock]$Then, $State)

    if (Test-LookStill) { $Sheet.Clip = $null; if ($Then) { & $Then $State $true }; return }
    $all = [Windows.Rect]::new(0, $(if ($From -eq "Bottom") { 60 - $Beyond } else { 0 }), $Sheet.Width, $High + 60 + $Beyond)
    $edge = if ($From -eq "Bottom") { [Windows.Rect]::new(0, $High + 60, $Sheet.Width, 60) } else { [Windows.Rect]::new(0, 0, $Sheet.Width, 60) }
    $clip = New-Object Windows.Media.RectangleGeometry
    $Sheet.Clip = $clip
    $start, $end, $ease = if ($Cover) { $all, $edge, "Leave" } else { $edge, $all, "Open" }
    Start-LookMotion $clip ([Windows.Media.RectangleGeometry]::RectProperty) $start $end 0 $Time $ease -State @{ Sheet = $Sheet; Clip = $clip; Cover = $Cover; Then = $Then; State = $State } -Then {
        param($State)
        $same = [object]::ReferenceEquals($State.Sheet.Clip, $State.Clip)
        if ($same -and -not $State.Cover) { $State.Sheet.Clip = $null }
        if ($State.Then) { & $State.Then $State.State $same }
    }
}

# A window moves a little on its way in, from Way to its place, and on its way out, back to Way.
function Start-LookSlide {
    param($Sheet, [double]$Way, [double]$Time, [switch]$Leaving)

    $slide = [StudioDisplayLook.Motion]::Shift($Sheet)
    $y = [Windows.Media.TranslateTransform]::YProperty
    if ($Leaving) { Start-LookMotion $slide $y $null $Way 0 $Time "Leave" -State $slide -Then { param($Slide) $Slide.Y = 0 } }
    else { Start-LookMotion $slide $y $Way 0.0 0 $Time "Open" }
}

# Takes a window away. Leave starts the movement and gets what has to be called at its end.
function Hide-LookLayer {
    param([hashtable]$Layer, [scriptblock]$Leave)

    if (-not $Layer -or -not $Layer.Shown) { return }
    foreach ($level in $Layer.Levels) { if ($level.Drag) { Stop-LookLevelDrag $level "end" } }
    $Layer.Shown = $false
    $Layer.Stage.IsHitTestVisible = $false # from now on it takes neither clicks nor keys
    $Layer.Turn++
    $gone = { param($State) if ($State.Layer.Turn -eq $State.Turn) { $State.Layer.Window.Hide() } }
    & $Leave $Layer $gone @{ Layer = $Layer; Turn = $Layer.Turn }
}

# --- the keyboard and the mouse

# Esc is one step back. While a repair runs, Space held for two seconds ends it, whatever has the focus and even with a
# black screen; a short press still belongs to the button that has the focus.
function Add-LookKeys {
    param([hashtable]$Layer)

    $hold = New-Object Windows.Threading.DispatcherTimer
    $hold.Interval = [TimeSpan]::FromSeconds(2)
    $hold.Tag = $Layer
    $hold.add_Tick({
        $this.Stop()
        $layer = $this.Tag
        if (-not $layer.Shown -or -not $layer.CanHold) { return }
        $layer.Held = $true
        Set-LookFocus $layer $null # or letting go of the key would press the button, too
        Send-LookDo $layer "hold"
    })
    $Layer.Hold = $hold
    $Layer.Window.add_PreviewKeyDown({
        $layer = $this.DataContext
        $key = $_
        switch ([string]$key.Key) {
            "Escape" {
                $key.Handled = $true
                foreach ($level in $layer.Levels) { if ($level.Drag) { Stop-LookLevelDrag $level "cancel"; return } }
                Send-LookDo $layer "esc"
            }
            "Space" {
                # Only a press that began in this window counts. If the window has lost the focus meanwhile, the time begins again.
                if (-not [StudioDisplayLook.Native]::Repeats) { $layer.Held = $false; $layer.Began = $true }
                if ($layer.Began -and -not $layer.Held -and $layer.CanHold -and -not $layer.Hold.IsEnabled) { $layer.Hold.Start() }
            }
            "Return" { if ($key.IsRepeat -or [StudioDisplayLook.Native]::Repeats) { $key.Handled = $true } } # held too long, it would answer what it has just asked
        }
    })
    $Layer.Window.add_PreviewKeyUp({
        $layer = $this.DataContext
        if ($_.Key -ne "Space") { return }
        $layer.Began = $false
        $layer.Hold.Stop()
        if ($layer.Held) { $layer.Held = $false; $_.Handled = $true }
    })
    $Layer.Window.add_Deactivated({ $this.DataContext.Hold.Stop(); $this.DataContext.Held = $false })
    # Someone who clicks twice must not do at once what was only asked: for 700 ms the button that does it takes no mouse,
    # and never the second half of a double click.
    $Layer.Stage.add_PreviewMouseLeftButtonDown({
        $layer = $this.DataContext
        if (-not $layer.Yes -or -not [StudioDisplayLook.Tree]::Inside($layer.Yes, $_.OriginalSource)) { return }
        $passed = ([Diagnostics.Stopwatch]::GetTimestamp() - $layer.AskedAt) * 1000 / [Diagnostics.Stopwatch]::Frequency
        if ($passed -lt 700 -or $_.ClickCount -gt 1) { $_.Handled = $true }
    })
}

# Puts the focus on a control. It works in a window that is not in front, too: there the control gets it as soon as the
# window does.
function Set-LookFocus {
    param([hashtable]$Layer, $Control)
    if (-not $Control) { $Control = $Layer.Parts.Sheet }
    # While the user is in another window of ours, this one only remembers it. To focus it would bring it to the front.
    foreach ($other in $studioDisplayTheme.Layers) {
        if ($other.Shown -and $other.Window.IsActive -and -not [object]::ReferenceEquals($other, $Layer)) { [Windows.Input.FocusManager]::SetFocusedElement($Layer.Window, $Control); return }
    }
    [void]$Control.Focus()
}

# What has the focus in a window: what it stands for, "sheet" for the sheet itself, or nothing.
function Get-LookFocus {
    param([hashtable]$Layer)

    $focused = [Windows.Input.FocusManager]::GetFocusedElement($Layer.Window)
    if (-not $focused -or -not $focused.IsVisible -or -not $focused.IsEnabled -or -not $Layer.Stage.IsAncestorOf($focused)) { return "" }
    if ([object]::ReferenceEquals($focused, $Layer.Parts.Sheet)) { "sheet" } else { $focused.Uid }
}

# Has a screen reader read out what a window says that has just opened. As long as it is not there, nobody hears it.
function Send-LookGreeting {
    param([hashtable]$Layer, [string]$Say)

    $Layer.Parts.Say.Text = ""
    [void]$Layer.Window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action[object, object]] {
        param($Layer, $Say)
        if ($Layer.Shown -and -not $Layer.Parts.Say.Text) { Set-LookSaid $Layer $Say }
    }, $Layer, $Say)
}

# Tells screen readers a text that nobody sees.
function Set-LookSaid {
    param([hashtable]$Layer, [string]$Text)

    $block = $Layer.Parts.Say
    if ($block.Text -ceq $Text) { return }
    $block.Text = $Text
    $peer = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($block)
    if ($peer) { $peer.RaiseAutomationEvent("LiveRegionChanged") }
}
