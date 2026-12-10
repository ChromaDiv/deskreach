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
    const double Bar = 44;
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
        Ui.Setup(this, d.Name, 380, 380 * videoH / videoW * 0.98 + Bar);
        if (AppWindow.Presenter is OverlappedPresenter p) p.IsMaximizable = false; // a phone-shaped window can't fill a screen

        var bar = new Grid { Height = Bar, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() } };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2, Margin = new Thickness(8, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        buttons.Children.Add(BarButton("\uE7E8", "Turn the phone's screen off or on (Ctrl+B)", TogglePhoneScreen));
        buttons.Children.Add(BarButton("\uE70D", "Notifications & Quick Settings (Ctrl+4)", () => Key(Wire.Key.Notifications)));
        buttons.Children.Add(BarButton("\uE72B", "Back (Esc)", () => Key(Wire.Key.Back)));
        buttons.Children.Add(BarButton("\uE80F", "Home (Ctrl+1)", () => Key(Wire.Key.Home)));
        buttons.Children.Add(BarButton("\uE7C4", "Recent apps (Ctrl+2)", () => Key(Wire.Key.Recents)));
        buttons.Children.Add(BarButton("\uF0E2", "App drawer (Ctrl+3)", () => Key(Wire.Key.Apps)));
        bar.Children.Add(buttons);
        var drag = new Grid { Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        Grid.SetColumn(drag, 1);
        bar.Children.Add(drag);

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
        var body = new Grid { Margin = new Thickness(6, 0, 6, 6) };
        body.Children.Add(screen);
        body.Children.Add(overlay);
        body.Children.Add(touch);

        var root = new Grid { RowDefinitions = { new() { Height = GridLength.Auto }, new() } };
        root.Children.Add(bar);
        Grid.SetRow(body, 1);
        root.Children.Add(body);
        Content = root;
        SetTitleBar(drag);
        // The bar sits in the title bar strip, which Windows otherwise keeps for dragging: let clicks through to the buttons.
        buttons.SizeChanged += (_, _) => Passthrough(buttons);
        buttons.LayoutUpdated += (_, _) => Passthrough(buttons);

        touch.PointerPressed += Pressed;
        touch.PointerMoved += Moved;
        touch.PointerReleased += Released;
        touch.PointerCanceled += Released;
        touch.PointerWheelChanged += Wheel;
        touch.CharacterReceived += Typed;
        root.KeyDown += KeyDowned;
        Activated += (_, _) => touch.Focus(FocusState.Programmatic);
        Closed += (_, _) => Stop();
        Say("Connecting…");
        Connect(d);
    }

    Button BarButton(string glyph, string tip, Action a)
    {
        var b = new Button { Content = Ui.Glyph(glyph, 15), Width = 34, Height = 32, Padding = new Thickness(0), CornerRadius = new CornerRadius(8),
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
        ToolTipService.SetToolTip(b, tip);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, tip);
        b.Click += (_, _) => { a(); touch.Focus(FocusState.Programmatic); };
        return b;
    }

    Windows.Graphics.RectInt32 passRect;
    void Passthrough(FrameworkElement e)
    {
        if (e.XamlRoot == null) return;
        var k = e.XamlRoot.RasterizationScale;
        var r = e.TransformToVisual(null).TransformBounds(new Windows.Foundation.Rect(0, 0, e.ActualWidth, e.ActualHeight));
        var rect = new Windows.Graphics.RectInt32((int)(r.X * k), (int)(r.Y * k), (int)(r.Width * k), (int)(r.Height * k));
        if (rect.Equals(passRect)) return;
        passRect = rect;
        InputNonClientPointerSource.GetForWindowId(AppWindow.Id).SetRegionRects(NonClientRegionKind.Passthrough, [rect]);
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
    void ActualSize() => Size((Ui.WorkArea(this).h * 0.78 - Bar) / videoH);

    void Zoom(double f) => Size((touch.ActualHeight > 0 ? touch.ActualHeight : 600) * f / videoH);

    void Size(double k)
    {
        var (aw, ah) = Ui.WorkArea(this);
        // Never narrower than the bar: Android's buttons plus Windows' caption buttons (their real width, from Windows).
        var caption = AppWindow.TitleBar.RightInset / Ui.Scale(this);
        var min = 8 + 6 * 34 + 16 + (caption > 0 ? caption : 138);
        k = Math.Min(Math.Max(k, (min - 12) / videoW), (ah - Bar - 6) / videoH);
        Ui.Resize(this, videoW * k + 12, videoH * k + Bar + 6);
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
