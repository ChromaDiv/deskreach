using System.Diagnostics;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.Media.Playback;
using Windows.System;
using Windows.UI.Core;

namespace DeskReach;

/// One phone in a window: Android's buttons in the title bar, the phone's screen below, input sent back as touches.
/// Port of the Mac's MirrorWindow connection logic: Wi-Fi goes straight to the phone, the cable through adb forward,
/// and the window follows the phone when the cable is plugged in or pulled.
sealed class MirrorWindow : Window
{
    const double TitleH = 36, Rail = 52; // the bar above the phone and the rail to its left, shown on hover
    readonly PickerWindow picker;
    Device device;
    readonly MediaPlayer player = new() { RealTimePlayback = true, AutoPlay = true, IsMuted = true };
    readonly Border touch = new() { Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), IsTabStop = true };
    readonly TextBlock status = Ui.Text("", 14, opacity: 0.8);
    readonly Grid overlay = new();
    ConnectingView connecting = null!;
    VideoSource? video;
    MirrorConnection? conn;
    Process? server;
    string? token; // set while connecting straight over Wi-Fi
    (string host, int port)? endpoint;
    int session;
    bool phoneScreenOff, sized, closed;
    double? phoneWidthMM;
    double videoW = 1080, videoH = 2400;

    public MirrorWindow(PickerWindow picker, Device d)
    {
        this.picker = picker;
        device = d;
        Ui.Setup(this, d.Name, 340, 340 * videoH / videoW);
        // Just the phone: no system title bar (its buttons would always show and catch taps), but a resizable border.
        ExtendsContentIntoTitleBar = false;
        if (AppWindow.Presenter is OverlappedPresenter p) { p.IsMaximizable = false; p.SetBorderAndTitleBar(true, false); }

        // Like the Mac app: the bar and rail live in a frame window behind the phone, which grows out around it on hover.
        // A separate window, so the phone's own window never moves or relays out while the frame animates.
        frame = new Window();
        Ui.Setup(frame, d.Name, 340, 340 * videoH / videoW);
        frame.ExtendsContentIntoTitleBar = false;
        frame.SystemBackdrop = new ClearGlass(); // translucent glass: the desktop shows through the bar and rail
        if (frame.AppWindow.Presenter is OverlappedPresenter fp) { fp.IsMaximizable = false; fp.IsResizable = false; fp.SetBorderAndTitleBar(true, false); }
        title = new Grid { Height = TitleH, VerticalAlignment = VerticalAlignment.Top, ColumnDefinitions = { new(), new() { Width = GridLength.Auto } } };
        var name = Ui.Text(d.Name, 12, opacity: 0.85);
        name.VerticalAlignment = VerticalAlignment.Center;
        name.Margin = new Thickness(16, 0, 0, 0);
        title.Children.Add(name);
        windowButtons = new StackPanel { Orientation = Orientation.Horizontal };
        var more = CaptionButton("\uE712", "Phone commands", () => { }, false);
        more.Flyout = Commands();
        windowButtons.Children.Add(more);
        windowButtons.Children.Add(CaptionButton("\uE921", "Minimize", () => (frame.AppWindow.Presenter as OverlappedPresenter)?.Minimize(), false));
        windowButtons.Children.Add(CaptionButton("\uE8BB", "Close", Close, true));
        Grid.SetColumn(windowButtons, 1);
        title.Children.Add(windowButtons);

        var nav = new StackPanel { Spacing = 4 };
        nav.Children.Add(RailButton("\uE72B", "Back (Esc)", () => Key(Wire.Key.Back)));
        nav.Children.Add(RailButton("\uE80F", "Home (Ctrl+1)", () => Key(Wire.Key.Home)));
        nav.Children.Add(RailButton("\uE7C4", "Recent apps (Ctrl+2)", () => Key(Wire.Key.Recents)));
        nav.Children.Add(new Border { Height = 1, Width = 20, Margin = new Thickness(0, 4, 0, 4), Background = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"] });
        nav.Children.Add(RailButton("\uF0E2", "App drawer (Ctrl+3)", () => Key(Wire.Key.Apps)));
        nav.Children.Add(RailButton("\uE70D", "Notifications & Quick Settings (Ctrl+4)", () => Key(Wire.Key.Notifications)));
        var power = powerButton = RailButton("\uE7E8", "Turn the phone's screen off (Ctrl+B)", TogglePhoneScreen);
        power.VerticalAlignment = VerticalAlignment.Bottom;
        nav.Margin = new Thickness(0, TitleH + 2, 0, 0);
        nav.VerticalAlignment = VerticalAlignment.Top;
        power.Margin = new Thickness(0, 0, 0, 8);
        var rail = new Grid { Width = Rail, HorizontalAlignment = HorizontalAlignment.Left };
        rail.Children.Add(Brand(nav, power));
        rail.Children.Add(nav);
        rail.Children.Add(power);
        // Pinned to the frame's top and left: the edges that grow, so the bar and rail ride them without relayout.
        frameRoot = new Grid { Opacity = 0 }; // follows Windows' light or dark mode
        frameRoot.Children.Add(rail);
        frameRoot.Children.Add(title);
        frame.Content = frameRoot;
        title.SizeChanged += (_, _) => DragRegion();
        frameRoot.AddHandler(UIElement.PointerMovedEvent, new PointerEventHandler((_, _) => ShowChrome(true)), true);

        var screen = new MediaPlayerElement { Stretch = Stretch.Uniform, AreTransportControlsEnabled = false, IsHitTestVisible = false };
        screen.SetMediaPlayer(player);
        // Until the first frame: the silk connecting screen, with any problem written under it.
        overlay.Children.Add(connecting = new ConnectingView(d.Name));
        status.TextAlignment = TextAlignment.Center;
        status.Foreground = new SolidColorBrush(Microsoft.UI.Colors.White);
        status.VerticalAlignment = VerticalAlignment.Bottom;
        status.Margin = new Thickness(24, 0, 24, 40);
        overlay.Children.Add(status);
        var body = new Grid();
        body.Children.Add(screen);
        body.Children.Add(overlay);
        body.Children.Add(touch);

        var root = new Grid();
        body.Background = new SolidColorBrush(Microsoft.UI.Colors.Black);
        root.Children.Add(body);
        Content = root;
        root.AddHandler(UIElement.PointerMovedEvent, new PointerEventHandler((_, e) => Hover(e.GetCurrentPoint(root).Position)), true);
        // PointerExited also arrives (bubbled) when the pointer moves between the chrome's buttons, and over the bar's drag
        // area Windows sends no pointer events at all: so whether the pointer has left is judged from the real cursor.
        root.PointerExited += (_, _) => { if (!CursorInWindow()) ShowChrome(false); };
        watch = DispatcherQueue.CreateTimer(); // a field: a timer only a local holds can be collected and stop
        watch!.Interval = TimeSpan.FromMilliseconds(150);
        watch.Tick += (_, _) => { if (chromeShown && !down && !CursorInWindow()) ShowChrome(false); };
        watch.Start();

        touch.PointerPressed += Pressed;
        touch.PointerMoved += Moved;
        touch.PointerReleased += Released;
        touch.PointerCanceled += Released;
        touch.PointerWheelChanged += Wheel;
        touch.CharacterReceived += Typed;
        root.KeyDown += KeyDowned;
        Activated += (_, _) => touch.Focus(FocusState.Programmatic);
        Closed += (_, _) => { Stop(); frame.Close(); };
        frame.Closed += (_, _) => { if (!closed) Close(); };
        // The phone window is owned by the frame: always just above it, minimized and restored with it, one taskbar button.
        var phoneHwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        SetWindowLongPtr(phoneHwnd, -8 /* GWLP_HWNDPARENT */, WinRT.Interop.WindowNative.GetWindowHandle(frame));
        AppWindow.Changed += (_, a) => { if (a.DidPositionChange || a.DidSizeChange) FollowPhone(); };
        frame.AppWindow.Changed += (_, a) => { if (a.DidPositionChange) FollowFrame(); };
        KeepShape.OnMoveLoop(WinRT.Interop.WindowNative.GetWindowHandle(frame), moving =>
        {
            dragStart = moving ? (frame.AppWindow.Position, AppWindow.Position) : null;
            if (moving) shift = (0, 0); // put down somewhere new: the phone stays there when the bar hides
        });
        FollowPhone();
        frame.AppWindow.Show(false);
        // Resizing keeps the phone's proportions, from every edge and corner.
        KeepShape.Attach(WinRT.Interop.WindowNative.GetWindowHandle(this), () => videoW / videoH,
            () => (touch.ActualWidth * Ui.Scale(this), touch.ActualHeight * Ui.Scale(this)),
            () => (int)(MinWidth() * Ui.Scale(this)));
        Say("Connecting…");
        Connect(d);
    }

    readonly Window frame;
    Button powerButton = null!;
    Grid frameRoot = null!, title = null!;
    StackPanel windowButtons = null!;
    bool chromeShown;
    double grow; // 0 frame hidden behind the phone … 1 bar and rail fully out
    bool animating, syncing;
    (Windows.Graphics.PointInt32 frame, Windows.Graphics.PointInt32 phone)? dragStart; // set while the user drags the bar
    long lastTick;
    (int x, int y) shift, phoneBase; // near the screen's top/left edge the phone moves aside this much; where it was
    Microsoft.UI.Dispatching.DispatcherQueueTimer? watch;

    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern nint SetWindowLongPtr(nint hwnd, int index, nint value);
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool GetCursorPos(out Windows.Graphics.PointInt32 p);

    (int dx, int dy) Grown => ((int)Math.Round(Rail * Ui.Scale(this)), (int)Math.Round(TitleH * Ui.Scale(this)));

    /// The chrome appears when the pointer reaches the phone's top or left edge, and goes when it moves onto the phone
    /// or off both windows. Never mid-swipe: a drag on the phone is a swipe, not a reach for the buttons.
    void Hover(Windows.Foundation.Point p)
    {
        if (down) return;
        if (p.Y < 10 || p.X < 10) ShowChrome(true);
        else if (p.Y > 28 && p.X > 28) ShowChrome(false);
    }

    void ShowChrome(bool show)
    {
        if (show == chromeShown) return;
        chromeShown = show;
        frameRoot.IsHitTestVisible = show;
        DragRegion();
        if (show && grow == 0)
        {
            // Against the screen's left or top edge there's no room outside: move the phone aside just enough.
            var (dx, dy) = Grown;
            var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Nearest).WorkArea;
            phoneBase = (AppWindow.Position.X, AppWindow.Position.Y);
            shift = (Math.Max(0, work.X - (phoneBase.x - dx)), Math.Max(0, work.Y - (phoneBase.y - dy)));
        }
        if (!animating) { animating = true; lastTick = Stopwatch.GetTimestamp(); Microsoft.UI.Xaml.Media.CompositionTarget.Rendering += Animate; }
    }

    /// One frame: the frame window grows out from behind the phone (up for the bar, left for the rail) as they fade in.
    /// 320 ms in, 280 ms out, eased at both ends; reverses smoothly mid-way. The phone's window doesn't move.
    void Animate(object? _, object __)
    {
        long now = Stopwatch.GetTimestamp();
        double dt = (now - lastTick) / (double)Stopwatch.Frequency;
        lastTick = now;
        grow = chromeShown ? Math.Min(1, grow + dt / 0.320) : Math.Max(0, grow - dt / 0.280);
        double e = 0.5 - 0.5 * Math.Cos(Math.PI * grow);
        if (shift != (0, 0))
        {
            syncing = true;
            AppWindow.Move(new Windows.Graphics.PointInt32(phoneBase.x + (int)Math.Round(shift.x * e), phoneBase.y + (int)Math.Round(shift.y * e)));
            syncing = false;
        }
        PlaceFrame(e);
        frameRoot.Opacity = e;
        if (grow is 0 or 1) { animating = false; Microsoft.UI.Xaml.Media.CompositionTarget.Rendering -= Animate; }
    }

    /// The frame: the phone's window, grown by the bar's height and the rail's width times e.
    void PlaceFrame(double e)
    {
        var (dx, dy) = Grown;
        int ox = (int)Math.Round(dx * e), oy = (int)Math.Round(dy * e);
        var (pos, size) = (AppWindow.Position, AppWindow.Size);
        syncing = true;
        frame.AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(pos.X - ox, pos.Y - oy, size.Width + ox, size.Height + oy));
        syncing = false;
    }

    /// The phone was resized or moved (not by the animation): the frame follows.
    void FollowPhone() { if (!syncing && !animating) PlaceFrame(grow); }

    /// The frame is being dragged by its bar (only between Windows' start-drag and end-drag signals, so the app's own
    /// placements, and Windows' small adjustments to them, never count): the phone comes along by the same amount.
    void FollowFrame()
    {
        if (dragStart is not { } d) return;
        var f = frame.AppWindow.Position;
        syncing = true;
        AppWindow.Move(new Windows.Graphics.PointInt32(d.phone.X + f.X - d.frame.X, d.phone.Y + f.Y - d.frame.Y));
        syncing = false;
    }

    bool CursorInWindow()
    {
        if (!GetCursorPos(out var c)) return true;
        var w = grow > 0 ? frame.AppWindow : AppWindow; // the frame, when out, surrounds the phone
        var (pos, size) = (w.Position, w.Size);
        return c.X >= pos.X && c.Y >= pos.Y && c.X < pos.X + size.Width && c.Y < pos.Y + size.Height;
    }

    /// The bar drags the frame (and the phone with it), except over its buttons.
    void DragRegion()
    {
        if (title.XamlRoot == null) return;
        var k = title.XamlRoot.RasterizationScale;
        var w = title.ActualWidth - windowButtons.ActualWidth;
        InputNonClientPointerSource.GetForWindowId(frame.AppWindow.Id).SetRegionRects(NonClientRegionKind.Caption,
            [new Windows.Graphics.RectInt32(0, 0, (int)(Math.Max(w, 0) * k), (int)(TitleH * k))]);
    }

    /// Every phone command with its shortcut, like the Mac's View menu (Windows windows have no menu bar).
    MenuFlyout Commands()
    {
        // Its own popup window: drawn inside the frame, it would sit behind the phone.
        var m = new MenuFlyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedRight, ShouldConstrainToRootBounds = false };
        void Add(string glyph, string text, string keys, Action a)
        {
            var i = new MenuFlyoutItem { Text = text, KeyboardAcceleratorTextOverride = keys };
            if (glyph != "") i.Icon = new FontIcon { Glyph = glyph };
            i.Click += (_, _) => { a(); Activate(); touch.Focus(FocusState.Programmatic); };
            m.Items.Add(i);
        }
        Add("\uE80F", "Home Screen", "Ctrl+1", () => Key(Wire.Key.Home));
        Add("\uE7C4", "Recent Apps", "Ctrl+2", () => Key(Wire.Key.Recents));
        Add("\uF0E2", "App Drawer", "Ctrl+3", () => Key(Wire.Key.Apps));
        Add("\uE70D", "Notifications & Quick Settings", "Ctrl+4", () => Key(Wire.Key.Notifications));
        Add("\uE72B", "Back", "Esc", () => Key(Wire.Key.Back));
        m.Items.Add(new MenuFlyoutSeparator());
        Add("\uE72E", "Lock Phone", "Ctrl+L", () => Key(Wire.Key.Lock));
        Add("\uE7E8", "Turn Phone Screen Off or On", "Ctrl+B", TogglePhoneScreen);
        m.Items.Add(new MenuFlyoutSeparator());
        Add("", "Phone Size", "Ctrl+9", PhoneSize);
        Add("", "Actual Size", "Ctrl+0", ActualSize);
        Add("", "Zoom In", "Ctrl++", () => Zoom(1.1));
        Add("", "Zoom Out", "Ctrl+−", () => Zoom(1 / 1.1));
        m.Items.Add(new MenuFlyoutSeparator());
        Add("", "Devices", "Ctrl+D", () => picker.Activate());
        return m;
    }

    /// Minimize and close, drawn like Windows' own caption buttons (close turns red).
    Button CaptionButton(string glyph, string tip, Action a, bool close)
    {
        var b = new Button { Content = Ui.Glyph(glyph, 10), Width = 46, Height = TitleH, Padding = new Thickness(0), CornerRadius = new CornerRadius(0),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
        if (close) Hover(b, 0xFFC42B1C, 0xFFA82518, 0xFFC42B1C, 0xFFA82518, white: true); // red, like Windows' close
        else Hover(b, 0x1FFFFFFF, 0x14FFFFFF, 0x12000000, 0x0B000000);
        ToolTipService.SetToolTip(b, tip);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => a();
        return b;
    }

    /// The rail's lower part: a deep jade panel cut on a diagonal below the buttons, with "DeskReach by ChromaDiv"
    /// running up it. Redrawn as the window's height changes; the name hides when there isn't room for it.
    static Grid Brand(FrameworkElement above, Control onPanel)
    {
        const double Cut = Rail; // the join rises 45° to the right
        var jade = Windows.UI.Color.FromArgb(255, 0x17, 0xC9, 0x8B);
        // The jade panel deepens from soft jade at the join to near-black jade at the bottom.
        var fill = new LinearGradientBrush
        {
            MappingMode = BrushMappingMode.Absolute,
            GradientStops = { new GradientStop { Offset = 0 }, new GradientStop { Offset = 0.35 }, new GradientStop { Offset = 0.7 }, new GradientStop { Offset = 1 } },
        };
        // Layered sheets: a lighter, translucent jade sheet peeks out above the main panel, which casts a soft shadow on it.
        const double Peek = 12;
        var sheetBrush = new SolidColorBrush();
        var sheet = new Microsoft.UI.Xaml.Shapes.Polygon { Fill = sheetBrush };
        var shadeTop = new GradientStop { Offset = 1 };
        var shadeEdge = new GradientStop { Offset = 0 };
        var shade = new Microsoft.UI.Xaml.Shapes.Polygon
        {
            Fill = new LinearGradientBrush { StartPoint = new Windows.Foundation.Point(0, 1), EndPoint = new Windows.Foundation.Point(0, 0), GradientStops = { shadeEdge, shadeTop } },
        };
        var panel = new Microsoft.UI.Xaml.Shapes.Polygon { Fill = fill };
        var name = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        var title = new TextBlock { Text = "DeskReach", FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, CharacterSpacing = 20 };
        var by = new TextBlock { Text = "by ChromaDiv", FontSize = 10.5, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(0, 0, 0, 1.5) };
        name.Children.Add(title);
        name.Children.Add(by);
        name.RenderTransform = new RotateTransform { Angle = -90 }; // reads bottom to top
        var canvas = new Canvas();
        canvas.Children.Add(sheet);
        canvas.Children.Add(shade);
        canvas.Children.Add(panel);
        canvas.Children.Add(name);
        var g = new Grid { IsHitTestVisible = false };
        g.Children.Add(canvas);
        void Lay()
        {
            double w = g.ActualWidth, h = g.ActualHeight;
            if (w <= 0 || h <= 0) return;
            double top = TitleH + 2 + above.ActualHeight + 18; // below the last button
            Windows.Foundation.Point[] Band(double y0, double y1) => [new(0, top + Cut - y1), new(w, top - y1), new(w, top - y0), new(0, top + Cut - y0)];
            sheet.Points = [.. Band(0, Peek)];
            shade.Points = [.. Band(0, 5)]; // just above the panel's edge, darkest where it meets it
            panel.Points = [new(0, top + Cut), new(w, top), new(w, h), new(0, h)];
            // The panel's gradient runs straight down from the join (a shape's gradient is placed from its own top-left).
            fill.StartPoint = new Windows.Foundation.Point(0, 0);
            fill.EndPoint = new Windows.Foundation.Point(0, h - top);
            // (The panel's top-left is the curve's top: y = top.)
            name.Measure(new Windows.Foundation.Size(double.PositiveInfinity, double.PositiveInfinity));
            var (len, thick) = (name.DesiredSize.Width, name.DesiredSize.Height);
            double bottom = h - 60; // above the power button
            name.Visibility = bottom - len > top + Cut + 16 ? Visibility.Visible : Visibility.Collapsed;
            Canvas.SetLeft(name, (w - thick) / 2);
            Canvas.SetTop(name, bottom);
        }
        // Dark mode: deep jade under white text. Light mode: fresh mint under deep-jade text. Both keep the jade identity.
        static Windows.UI.Color C(uint argb) => Windows.UI.Color.FromArgb((byte)(argb >> 24), (byte)(argb >> 16), (byte)(argb >> 8), (byte)argb);
        void Paint()
        {
            bool dark = g.ActualTheme == ElementTheme.Dark;
            uint[] stops = dark ? [0xE61B7A5E, 0xE0145C48, 0xD90E3B30, 0xD90B2620] : [0xE68FD9BD, 0xE0B5E7D3, 0xD9D3F1E5, 0xD9E6F7F0]; // a little of the glass shows through
            for (int i = 0; i < 4; i++) fill.GradientStops[i].Color = C(stops[i]);
            sheetBrush.Color = dark ? C(0x962E9C7A) : C(0x8C5FC9A3);
            shadeEdge.Color = dark ? C(0x8C061410) : C(0x400B4A37);
            shadeTop.Color = dark ? C(0x00061410) : C(0x000B4A37);
            var text = dark ? C(0xFFFFFFFF) : C(0xFF0C4535);
            title.Foreground = new SolidColorBrush(text);
            by.Foreground = new SolidColorBrush(dark ? C(0xFFA9E6CF) : C(0xFF1F7D60));
            onPanel.Foreground = new SolidColorBrush(text);
        }
        g.ActualThemeChanged += (_, _) => Paint();
        g.Loaded += (_, _) => Paint();
        g.SizeChanged += (_, _) => Lay();
        above.SizeChanged += (_, _) => Lay();
        return g;
    }

    /// Hover and press backgrounds for each mode (ARGB): kept per button in theme dictionaries, so Windows switches them
    /// with light/dark mode. The app-wide defaults are too faint on the frame's glass and fixed to the theme at start.
    static void Hover(Button b, uint darkHover, uint darkPress, uint lightHover, uint lightPress, bool white = false)
    {
        static SolidColorBrush B(uint c) => new(Windows.UI.Color.FromArgb((byte)(c >> 24), (byte)(c >> 16), (byte)(c >> 8), (byte)c));
        foreach (var (theme, hover, press) in new[] { ("Dark", darkHover, darkPress), ("Light", lightHover, lightPress) })
        {
            var d = new ResourceDictionary
            {
                ["ButtonBackgroundPointerOver"] = B(hover), ["ButtonBackgroundPressed"] = B(press),
                ["ButtonBorderBrushPointerOver"] = B(0), ["ButtonBorderBrushPressed"] = B(0),
            };
            if (white) d["ButtonForegroundPointerOver"] = d["ButtonForegroundPressed"] = B(0xFFFFFFFF);
            b.Resources.ThemeDictionaries[theme] = d;
        }
    }

    /// A Windows 11 navigation-rail button: square-ish, rounded, subtle hover.
    Button RailButton(string glyph, string tip, Action a)
    {
        var b = new Button { Content = Ui.Glyph(glyph, 16), Width = 40, Height = 40, Padding = new Thickness(0), CornerRadius = new CornerRadius(6),
            HorizontalAlignment = HorizontalAlignment.Center, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
        Hover(b, 0x24FFFFFF, 0x18FFFFFF, 0x14000000, 0x0C000000); // a clear tint on the frame's glass, in either mode
        ToolTipService.SetToolTip(b, tip);
        ToolTipService.SetPlacement(b, Microsoft.UI.Xaml.Controls.Primitives.PlacementMode.Right);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => { a(); Activate(); touch.Focus(FocusState.Programmatic); };
        return b;
    }

    /// Back to the connecting screen; anything but "Connecting…" is a problem, written under the phone's name.
    void Say(string s)
    {
        status.Text = s == "Connecting…" ? "" : s;
        connecting.Caption = s.StartsWith("Waiting") ? "Waiting for" : s == "Connecting…" ? "Connecting to" : "";
        overlay.Visibility = Visibility.Visible;
    }

    // MARK: Connection

    void Connect(Device d)
    {
        if (closed) return;
        device = d;
        Title = d.Name;
        int gen = ++session;
        conn?.Close(); conn = null;
        KillServer();
        var serial = d.Serial;
        bool wireless = d.Wireless;
        Task.Run(() =>
        {
            Adb.EnsureInstalled(serial);
            Adb.StopServer(serial);
            var mm = Adb.ScreenWidthMM(serial);
            DispatcherQueue.TryEnqueue(() => phoneWidthMM = mm ?? phoneWidthMM);
            // Over Wi-Fi, video goes straight from the phone to this PC: adb's tunnel delivers it in bursts.
            var ip = wireless ? Adb.WifiIP(serial) : null;
            DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != session) return;
                if (ip == null) { UseTunnel(); return; }
                token = new string(Enumerable.Range(0, 6).Select(_ => "abcdefghjkmnpqrstuvwxyz23456789"[Random.Shared.Next(31)]).ToArray());
                endpoint = (ip, Wire.ServerPort);
                Attempt(DateTime.Now.AddSeconds(6));
            });
        });
    }

    /// Through `adb forward`: the cable, or a Wi-Fi network that blocks direct connections.
    void UseTunnel()
    {
        token = null;
        int gen = session;
        var serial = device.Serial;
        Task.Run(() =>
        {
            Adb.StopServer(serial);
            var port = Adb.Forward(serial);
            DispatcherQueue.TryEnqueue(() =>
            {
                if (gen != session) return;
                if (port == null) { Say("Couldn't reach the phone. Check the cable or Wireless debugging, and allow debugging on the phone."); return; }
                KillServer();
                endpoint = ("127.0.0.1", port.Value);
                Attempt(DateTime.Now.AddSeconds(15));
            });
        });
    }

    /// Starts the server on the phone and connects, retrying while it starts.
    void Attempt(DateTime deadline)
    {
        if (closed || endpoint is not { } ep) return;
        int gen = session;
        if (server == null || server.HasExited) server = Adb.StartServer(device.Serial, token, avc: !App.HevcDecoder);
        var c = new MirrorConnection(ep.host, ep.port, token ?? "000000");
        var rate = new RateControl();
        bool wireless = device.Wireless, first = true;
        var clock = Stopwatch.StartNew();
        c.OnPacket = (t, pts, p) =>
        {
            if (t == Wire.In.Config) { NewVideo(p, c); return; }
            video?.Push(p, pts, t == Wire.In.Keyframe);
            if (first) // a new connection: put the phone's screen back the way it was chosen
            {
                first = false;
                if (phoneScreenOff) c.Send(Out.Key(Wire.Key.ScreenOff));
            }
            // Keyframes are big by nature, and the cable has room for full quality: only judge Wi-Fi by normal frames.
            if (t == Wire.In.Frame && wireless && rate.Frame(pts, clock.Elapsed.TotalSeconds) is { } q) c.Send(Out.Quality(q));
        };
        c.OnEnd = (started, why) => DispatcherQueue.TryEnqueue(() =>
        {
            if (gen != session) return;
            if (started) Reconnect();
            else if (DateTime.Now < deadline) { var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromMilliseconds(300); t.IsRepeating = false; t.Tick += (_, _) => { if (gen == session) Attempt(deadline); }; t.Start(); }
            else if (token != null) UseTunnel();
            else Say($"Couldn't connect: {why}\nClose this window and try again.");
        });
        conn = c;
        c.Start();
    }

    /// A config packet: a new video stream (a new connection, or the phone rotated). Network thread.
    void NewVideo(byte[] config, MirrorConnection c)
    {
        if (config.Length <= 4) return;
        var v = new VideoSource(config) { NeedKeyframe = () => c.Send(Out.Keyframe) };
        v.OnFirstFrame = () => DispatcherQueue.TryEnqueue(() => overlay.Visibility = Visibility.Collapsed);
        video = v;
        player.Source = Windows.Media.Core.MediaSource.CreateFromMediaStreamSource(v.Mss);
        DispatcherQueue.TryEnqueue(() =>
        {
            bool changed = v.Width / (double)v.Height != videoW / videoH;
            videoW = v.Width; videoH = v.Height;
            if (!sized || changed) { sized = true; ActualSize(); }
        });
    }

    /// The connection dropped (e.g. the cable was pulled): carry on over whatever connection is left,
    /// or wait for the phone to come back.
    void Reconnect()
    {
        int gen = session;
        picker.Poll(() =>
        {
            if (gen != session || closed) return;
            if (picker.Find(device.Id) is { } d) { Connect(d); return; }
            Say($"Waiting for {device.Name}…");
            var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromSeconds(1); t.IsRepeating = false;
            t.Tick += (_, _) => { if (gen == session) Reconnect(); };
            t.Start();
        });
    }

    /// The picker found a change: move to the cable as soon as it's plugged in.
    public void DevicesChanged(List<Device> phones)
    {
        if (phones.FirstOrDefault(p => p.Id == device.Id) is { } d && d.Serial != device.Serial && !d.Wireless && conn?.Started == true) Connect(d);
    }

    void KillServer()
    {
        try { if (server is { HasExited: false }) server.Kill(); } catch { }
        server = null;
    }

    void Stop()
    {
        closed = true;
        session++;
        conn?.Close();
        KillServer();
        player.Dispose();
    }

    // MARK: Size

    /// The size the window opens at: the phone at three-quarters of the screen's height.
    /// The phone at its real physical size on this display (Ctrl+9), from the phone's screen width in mm and the
    /// display's (from its EDID, via Windows).
    void PhoneSize()
    {
        if (phoneWidthMM is not { } mm || Ui.PixelsPerMM(this) is not { } ppm) return;
        Size(mm * ppm / Ui.Scale(this) / videoW);
    }

    void ActualSize() => Size(Ui.WorkArea(this).h * 0.78 / videoH);

    void Zoom(double f) => Size((touch.ActualHeight > 0 ? touch.ActualHeight : 600) * f / videoH);

    /// Never narrower than the bar needs: the rail, the phone's name, minimize and close.
    static double MinWidth() => 180; // with the rail beside it, room for the bar's name, minimize and close

    void Size(double k)
    {
        if (chromeShown || grow > 0) { chromeShown = false; grow = 0; shift = (0, 0); if (animating) { animating = false; Microsoft.UI.Xaml.Media.CompositionTarget.Rendering -= Animate; } frameRoot.Opacity = 0; frameRoot.IsHitTestVisible = false; }
        var (aw, ah) = Ui.WorkArea(this);
        k = Math.Min(Math.Max(k, MinWidth() / videoW), ah / videoH);
        Ui.Resize(this, videoW * k, videoH * k);
        // Window frames differ between Windows versions and scales: once laid out, measure the picture area and
        // correct the height so it matches the phone's shape exactly.
        void Fix(object? _, object __)
        {
            touch.LayoutUpdated -= Fix;
            double want = touch.ActualWidth * videoH / videoW, off = (want - touch.ActualHeight) * Ui.Scale(this);
            Log($"size video={videoW}x{videoH} area={touch.ActualWidth:0.0}x{touch.ActualHeight:0.0} off={off:0.0}");
            if (Math.Abs(off) < 1) return;
            var c = AppWindow.Size;
            AppWindow.Resize(new Windows.Graphics.SizeInt32(c.Width, c.Height + (int)Math.Round(off)));
        }
        touch.LayoutUpdated += Fix;
    }

    // MARK: Input

    /// Where the phone picture sits inside the touch area (letterboxed when the window isn't phone-shaped).
    (float x, float y) Point(PointerRoutedEventArgs e)
    {
        var p = e.GetCurrentPoint(touch).Position;
        double w = touch.ActualWidth, h = touch.ActualHeight, k = Math.Min(w / videoW, h / videoH);
        double pw = videoW * k, ph = videoH * k, x0 = (w - pw) / 2, y0 = (h - ph) / 2;
        return ((float)Math.Clamp((p.X - x0) / pw, 0, 1), (float)Math.Clamp((p.Y - y0) / ph, 0, 1));
    }

    bool down;
    void Pressed(object s, PointerRoutedEventArgs e)
    {
        var pt = e.GetCurrentPoint(touch).Properties;
        touch.Focus(FocusState.Pointer);
        if (pt.IsRightButtonPressed) { Key(Wire.Key.Back); return; }
        if (!pt.IsLeftButtonPressed && e.Pointer.PointerDeviceType == Microsoft.UI.Input.PointerDeviceType.Mouse) return;
        touch.CapturePointer(e.Pointer);
        down = true;
        var (x, y) = Point(e);
        Log($"down {x:0.00},{y:0.00}");
        conn?.Send(Out.Touch(Wire.Touch.Down, x, y));
        e.Handled = true;
    }

    void Moved(object s, PointerRoutedEventArgs e)
    {
        if (!down) return;
        var (x, y) = Point(e);
        Log($"move {x:0.00},{y:0.00}");
        conn?.Send(Out.Touch(Wire.Touch.Move, x, y));
    }

    void Released(object s, PointerRoutedEventArgs e)
    {
        if (!down) return;
        down = false;
        var (x, y) = Point(e);
        Log("up");
        conn?.Send(Out.Touch(Wire.Touch.Up, x, y));
        touch.ReleasePointerCapture(e.Pointer);
    }

    void Wheel(object s, PointerRoutedEventArgs e)
    {
        var pt = e.GetCurrentPoint(touch);
        var (x, y) = Point(e);
        double w = touch.ActualWidth, h = touch.ActualHeight, k = Math.Min(w / videoW, h / videoH);
        // One wheel notch (120) scrolls 40 points, like a Mac mouse wheel line; touchpads report finer steps.
        float d = (float)(pt.Properties.MouseWheelDelta / 120.0 * 40);
        bool sideways = pt.Properties.IsHorizontalMouseWheel || Ctrl(VirtualKey.Shift);
        conn?.Send(sideways ? Out.Scroll(x, y, (float)(-d / (videoW * k)), 0) : Out.Scroll(x, y, 0, (float)(d / (videoH * k))));
        e.Handled = true;
    }

    static bool Ctrl(VirtualKey k = VirtualKey.Control) =>
        InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(CoreVirtualKeyStates.Down);

    void Typed(UIElement s, CharacterReceivedRoutedEventArgs e)
    {
        if (e.Character < ' ' || Ctrl()) return;
        conn?.Send(Out.Text(e.Character.ToString()));
        e.Handled = true;
    }

    async void KeyDowned(object s, KeyRoutedEventArgs e)
    {
        if (Ctrl())
        {
            switch (e.Key)
            {
                case VirtualKey.Number1: Key(Wire.Key.Home); break;
                case VirtualKey.Number2: Key(Wire.Key.Recents); break;
                case VirtualKey.Number3: Key(Wire.Key.Apps); break;
                case VirtualKey.Number4: Key(Wire.Key.Notifications); break;
                case (VirtualKey)219: Key(Wire.Key.Back); break; // Ctrl+[
                case VirtualKey.L: Key(Wire.Key.Lock); break;
                case VirtualKey.B: TogglePhoneScreen(); break;
                case VirtualKey.Number0: ActualSize(); break;
                case VirtualKey.Number9: PhoneSize(); break;
                case VirtualKey.D: picker.Activate(); break;
                case (VirtualKey)187: case VirtualKey.Add: Zoom(1.1); break; // Ctrl+=/+
                case (VirtualKey)189: case VirtualKey.Subtract: Zoom(1 / 1.1); break; // Ctrl+-
                case VirtualKey.V:
                    var data = Clipboard.GetContent();
                    if (data.Contains(StandardDataFormats.Text) && await data.GetTextAsync() is { Length: > 0 } t) conn?.Send(Out.Text(t));
                    break;
                default: return;
            }
            e.Handled = true;
            return;
        }
        switch (e.Key)
        {
            case VirtualKey.Back: Key(Wire.Key.Backspace); break;
            case VirtualKey.Enter: Key(Wire.Key.Enter); break;
            case VirtualKey.Escape: Key(Wire.Key.Back); break;
            default: return;
        }
        e.Handled = true;
    }

    void Key(Wire.Key k) { Log($"key {k}"); conn?.Send(Out.Key(k)); }

    /// DR_DEBUG_INPUT=1: log input as it's sent (%LOCALAPPDATA%\DeskReach\input.log), as the Mac app does.
    static readonly bool debugInput = Environment.GetEnvironmentVariable("DR_DEBUG_INPUT") == "1";
    void Log(string what)
    {
        if (!debugInput) return;
        var dir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DeskReach");
        Directory.CreateDirectory(dir);
        File.AppendAllText(System.IO.Path.Combine(dir, "input.log"), $"{what} {Environment.TickCount64} conn={(conn?.Started == true)}\n");
    }

    /// Turns the phone's own screen off (mirroring carries on) or back on.
    void TogglePhoneScreen()
    {
        phoneScreenOff = !phoneScreenOff;
        Key(phoneScreenOff ? Wire.Key.ScreenOff : Wire.Key.ScreenOn);
        // While the phone's screen is off, the button stays lit in jade, so the state is visible at a glance.
        powerButton.Background = new SolidColorBrush(phoneScreenOff ? Windows.UI.Color.FromArgb(0x59, 0x17, 0xC9, 0x8B) : Microsoft.UI.Colors.Transparent);
        var tip = phoneScreenOff ? "The phone's screen is off: turn it back on (Ctrl+B)" : "Turn the phone's screen off (Ctrl+B)";
        ToolTipService.SetToolTip(powerButton, tip);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(powerButton, tip);
    }
}
