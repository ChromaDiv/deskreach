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
    readonly Grid overlay = new() { Background = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0x15, 0x18, 0x1D)) };
    VideoSource? video;
    MirrorConnection? conn;
    Process? server;
    string? token; // set while connecting straight over Wi-Fi
    (string host, int port)? endpoint;
    int session;
    bool phoneScreenOff, sized, closed;
    double videoW = 1080, videoH = 2400;

    public MirrorWindow(PickerWindow picker, Device d)
    {
        this.picker = picker;
        device = d;
        Ui.Setup(this, d.Name, 340, 340 * videoH / videoW);
        // Just the phone: no system title bar (its buttons would always show and catch taps), but a resizable border.
        ExtendsContentIntoTitleBar = false;
        if (AppWindow.Presenter is OverlappedPresenter p) { p.IsMaximizable = false; p.SetBorderAndTitleBar(true, false); }

        // Like the Mac app: the chrome stays hidden, and appears over the phone's edges when the pointer is at the top or left.
        var clear = new SolidColorBrush(Microsoft.UI.Colors.Transparent); // the window's Mica shows through
        title = new Grid { Height = TitleH, VerticalAlignment = VerticalAlignment.Top, Background = clear,
            ColumnDefinitions = { new(), new() { Width = GridLength.Auto } } };
        var name = Ui.Text(d.Name, 12, opacity: 0.85);
        name.VerticalAlignment = VerticalAlignment.Center;
        name.Margin = new Thickness(16, 0, 0, 0);
        title.Children.Add(name);
        windowButtons = new StackPanel { Orientation = Orientation.Horizontal };
        windowButtons.Children.Add(CaptionButton("\uE921", "Minimize", () => (AppWindow.Presenter as OverlappedPresenter)?.Minimize(), false));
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
        var power = RailButton("\uE7E8", "Turn the phone's screen off or on (Ctrl+B)", TogglePhoneScreen);
        power.VerticalAlignment = VerticalAlignment.Bottom;
        rail = new Grid { Padding = new Thickness(0, 2, 0, 8), Background = clear };
        rail.Children.Add(nav);
        rail.Children.Add(power);

        var screen = new MediaPlayerElement { Stretch = Stretch.Uniform, AreTransportControlsEnabled = false, IsHitTestVisible = false };
        screen.SetMediaPlayer(player);
        var ring = new ProgressRing { IsActive = true, Width = 28, Height = 28 };
        var center = new StackPanel { Spacing = 14, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(24) };
        center.Children.Add(ring);
        center.Children.Add(Ui.Text(d.Name, 18, Microsoft.UI.Text.FontWeights.SemiBold));
        center.Children.Add(status);
        foreach (FrameworkElement e in center.Children) e.HorizontalAlignment = HorizontalAlignment.Center;
        status.TextAlignment = TextAlignment.Center;
        overlay.Children.Add(center);
        var body = new Grid();
        body.Children.Add(screen);
        body.Children.Add(overlay);
        body.Children.Add(touch);

        // The phone fills the bottom-right cell; the bar's row and the rail's column are 0 until the pointer reaches an edge.
        titleRow = new RowDefinition { Height = new GridLength(0) };
        railCol = new ColumnDefinition { Width = new GridLength(0) };
        var root = new Grid { RowDefinitions = { titleRow, new() }, ColumnDefinitions = { railCol, new() } };
        body.Background = new SolidColorBrush(Microsoft.UI.Colors.Black);
        Grid.SetColumnSpan(title, 2);
        root.Children.Add(title);
        Grid.SetRow(rail, 1);
        root.Children.Add(rail);
        Grid.SetRow(body, 1);
        Grid.SetColumn(body, 1);
        root.Children.Add(body);
        Content = root;
        foreach (var e in new FrameworkElement[] { title, rail }) { e.Opacity = 0; e.IsHitTestVisible = false; }
        root.AddHandler(UIElement.PointerMovedEvent, new PointerEventHandler((_, e) => Hover(e.GetCurrentPoint(root).Position)), true);
        // PointerExited also arrives (bubbled) when the pointer moves between the chrome's buttons, and over the bar's drag
        // area Windows sends no pointer events at all: so whether the pointer has left is judged from the real cursor.
        root.PointerExited += (_, _) => { if (!CursorInWindow()) ShowChrome(false); };
        watch = DispatcherQueue.CreateTimer(); // a field: a timer only a local holds can be collected and stop
        watch!.Interval = TimeSpan.FromMilliseconds(150);
        watch.Tick += (_, _) => { if (chromeShown && !down && !CursorInWindow()) ShowChrome(false); };
        watch.Start();
        title.SizeChanged += (_, _) => DragRegion();


        touch.PointerPressed += Pressed;
        touch.PointerMoved += Moved;
        touch.PointerReleased += Released;
        touch.PointerCanceled += Released;
        touch.PointerWheelChanged += Wheel;
        touch.CharacterReceived += Typed;
        root.KeyDown += KeyDowned;
        Activated += (_, _) => touch.Focus(FocusState.Programmatic);
        Closed += (_, _) => Stop();
        // Resizing keeps the phone's proportions, from every edge and corner.
        KeepShape.Attach(WinRT.Interop.WindowNative.GetWindowHandle(this), () => videoW / videoH,
            () => (touch.ActualWidth * Ui.Scale(this), touch.ActualHeight * Ui.Scale(this)),
            () => (int)(MinWidth() * Ui.Scale(this)));
        Say("Connecting…");
        Connect(d);
    }

    Grid title = null!, rail = null!;
    StackPanel windowButtons = null!;
    bool chromeShown;

    RowDefinition titleRow = null!;
    ColumnDefinition railCol = null!;
    double grow; // 0 just the phone … 1 bar and rail fully out
    int growDx, growDy;
    Windows.Graphics.RectInt32 baseRect; // the phone-only window
    bool animating;
    long lastTick;
    (int x, int y) shift; // how far the grown window was nudged to stay on screen
    Microsoft.UI.Dispatching.DispatcherQueueTimer? watch;
    bool grown; // the window currently includes the bar's row and the rail's column

    /// The chrome appears when the pointer reaches the phone's top or left edge, and goes when it moves onto the phone
    /// or off the window. Never mid-swipe: a drag on the phone is a swipe, not a reach for the buttons.
    void Hover(Windows.Foundation.Point p)
    {
        if (down) return;
        double top = chromeShown ? TitleH : 0, left = chromeShown ? Rail : 0; // where the phone starts once settled (layout lags a move)
        if (p.Y < top + 10 || p.X < left + 10) ShowChrome(true);
        else if (p.Y > top + 28 && p.X > left + 28) ShowChrome(false);
    }

    /// Like the Mac: the window grows outward around the phone (up for the bar, left for the rail) so the phone stays
    /// exactly where it is and nothing covers it, and the chrome fades in; hiding fades it, then shrinks back.
    void ShowChrome(bool show)
    {
        if (show == chromeShown) return;
        chromeShown = show;
        title.IsHitTestVisible = rail.IsHitTestVisible = show;
        DragRegion();
        var k = Ui.Scale(this);
        int dx = (int)Math.Round(Rail * k), dy = (int)Math.Round(TitleH * k);
        // Where the phone-only window is: the current window when fully in or out (the user may have moved or resized it).
        if (grow == 0)
        {
            baseRect = new Windows.Graphics.RectInt32(AppWindow.Position.X, AppWindow.Position.Y, AppWindow.Size.Width, AppWindow.Size.Height);
            // Against the screen's left or top edge there's no room outside: shift just enough to keep the bar and rail
            // on screen; the phone goes back where it was as they hide.
            var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Nearest).WorkArea;
            shift = (Math.Max(0, work.X - (baseRect.X - dx)), Math.Max(0, work.Y - (baseRect.Y - dy)));
        }
        else if (grow == 1)
            baseRect = new Windows.Graphics.RectInt32(AppWindow.Position.X + dx - shift.x, AppWindow.Position.Y + dy - shift.y, AppWindow.Size.Width - dx, AppWindow.Size.Height - dy);
        growDx = dx; growDy = dy;
        if (!animating) { animating = true; lastTick = Stopwatch.GetTimestamp(); Microsoft.UI.Xaml.Media.CompositionTarget.Rendering += Animate; }
    }

    /// One frame of the chrome growing in or shrinking out: the window grows outward from the phone (which stays put)
    /// as the bar and rail fade in. 320 ms in, 280 ms out, eased at both ends; reverses smoothly mid-way.
    void Animate(object? _, object __)
    {
        long now = Stopwatch.GetTimestamp();
        double dt = (now - lastTick) / (double)Stopwatch.Frequency;
        lastTick = now;
        grow = chromeShown ? Math.Min(1, grow + dt / 0.320) : Math.Max(0, grow - dt / 0.280);
        double e = 0.5 - 0.5 * Math.Cos(Math.PI * grow); // ease in and out: soft start and soft landing, both ways
        var k = Ui.Scale(this);
        int ox = (int)Math.Round(growDx * e), oy = (int)Math.Round(growDy * e);
        int sx = (int)Math.Round(shift.x * e), sy = (int)Math.Round(shift.y * e);
        railCol.Width = new GridLength(ox / k);
        titleRow.Height = new GridLength(oy / k);
        AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(baseRect.X - ox + sx, baseRect.Y - oy + sy, baseRect.Width + ox, baseRect.Height + oy));
        title.Opacity = rail.Opacity = e;
        grown = grow > 0;
        if (grow is 0 or 1) { animating = false; Microsoft.UI.Xaml.Media.CompositionTarget.Rendering -= Animate; }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool GetCursorPos(out Windows.Graphics.PointInt32 p);

    bool CursorInWindow()
    {
        if (!GetCursorPos(out var c)) return true;
        var (pos, size) = (AppWindow.Position, AppWindow.Size);
        return c.X >= pos.X && c.Y >= pos.Y && c.X < pos.X + size.Width && c.Y < pos.Y + size.Height;
    }

    /// While the bar shows, it drags the window (except its buttons); hidden, nothing catches the phone's touches.
    void DragRegion()
    {
        var src = InputNonClientPointerSource.GetForWindowId(AppWindow.Id);
        if (!chromeShown || title.XamlRoot == null) { src.ClearRegionRects(NonClientRegionKind.Caption); return; }
        var k = title.XamlRoot.RasterizationScale;
        var w = title.ActualWidth - windowButtons.ActualWidth;
        src.SetRegionRects(NonClientRegionKind.Caption, [new Windows.Graphics.RectInt32(0, 0, (int)(Math.Max(w, 0) * k), (int)(TitleH * k))]);
    }

    /// Minimize and close, drawn like Windows' own caption buttons (close turns red).
    Button CaptionButton(string glyph, string tip, Action a, bool close)
    {
        var b = new Button { Content = Ui.Glyph(glyph, 10), Width = 46, Height = TitleH, Padding = new Thickness(0), CornerRadius = new CornerRadius(0),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
        b.Resources["ButtonBackgroundPointerOver"] = close ? new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xC4, 0x2B, 0x1C)) : Application.Current.Resources["SubtleFillColorSecondaryBrush"];
        b.Resources["ButtonBackgroundPressed"] = close ? new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xA8, 0x25, 0x18)) : Application.Current.Resources["SubtleFillColorTertiaryBrush"];
        if (close) b.Resources["ButtonForegroundPointerOver"] = b.Resources["ButtonForegroundPressed"] = new SolidColorBrush(Microsoft.UI.Colors.White);
        b.Resources["ButtonBorderBrushPointerOver"] = b.Resources["ButtonBorderBrushPressed"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        ToolTipService.SetToolTip(b, tip);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => a();
        return b;
    }

    /// A Windows 11 navigation-rail button: square-ish, rounded, subtle hover.
    Button RailButton(string glyph, string tip, Action a)
    {
        var b = new Button { Content = Ui.Glyph(glyph, 16), Width = 40, Height = 40, Padding = new Thickness(0), CornerRadius = new CornerRadius(6),
            HorizontalAlignment = HorizontalAlignment.Center, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
        foreach (var (key, res) in new[] { ("ButtonBackgroundPointerOver", "SubtleFillColorSecondaryBrush"), ("ButtonBackgroundPressed", "SubtleFillColorTertiaryBrush") })
            b.Resources[key] = Application.Current.Resources[res];
        b.Resources["ButtonBorderBrushPointerOver"] = b.Resources["ButtonBorderBrushPressed"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        ToolTipService.SetToolTip(b, tip);
        ToolTipService.SetPlacement(b, Microsoft.UI.Xaml.Controls.Primitives.PlacementMode.Right);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => { a(); touch.Focus(FocusState.Programmatic); };
        return b;
    }

    void Say(string s) { status.Text = s; overlay.Visibility = Visibility.Visible; }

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
    void ActualSize() => Size(Ui.WorkArea(this).h * 0.78 / videoH);

    void Zoom(double f) => Size((touch.ActualHeight > 0 ? touch.ActualHeight : 600) * f / videoH);

    /// Never narrower than the bar needs: the rail, the phone's name, minimize and close.
    static double MinWidth() => 180; // with the rail beside it, room for the name, minimize and close

    void Size(double k)
    {
        if (chromeShown || grow > 0) { chromeShown = false; grow = 0; if (animating) { animating = false; Microsoft.UI.Xaml.Media.CompositionTarget.Rendering -= Animate; } title.Opacity = rail.Opacity = 0; title.IsHitTestVisible = rail.IsHitTestVisible = false; titleRow.Height = new GridLength(0); railCol.Width = new GridLength(0); grown = false; DragRegion(); }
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
    }
}
