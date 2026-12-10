using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Text;

namespace DeskReach;

/// The first window: phones found over adb, each with an Open button. Polls adb every second.
sealed class PickerWindow : Window
{
    readonly StackPanel list = new() { Spacing = 10 };
    readonly Dictionary<string, MirrorWindow> open = [];
    readonly HashSet<string> switched = []; // cable connections already moved to Wi-Fi
    List<Device> phones = [];
    bool polling, autoOpened;
    readonly List<Action> waiting = []; // callbacks for the poll in progress
    DateTime lastReconnect;

    readonly TextBlock heading = new() { FontSize = 15, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 26, 0, 12) };
    readonly ScrollViewer scroll = new() { HorizontalScrollMode = ScrollMode.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden };

    public PickerWindow()
    {
        Brand.GlassWindow(this, "DeskReach", 420, 560);
        heading.Foreground = Brand.Secondary;
        var page = new Grid
        {
            Padding = new Thickness(26, 38, 26, 22),
            RowDefinitions = { new() { Height = GridLength.Auto }, new() { Height = GridLength.Auto }, new() { Height = new GridLength(1, GridUnitType.Star) }, new() { Height = GridLength.Auto } },
        };
        page.Children.Add(Brand.Header("DeskReach", "by ChromaDiv"));
        Grid.SetRow(heading, 1);
        page.Children.Add(heading);
        scroll.Content = list;
        Grid.SetRow(scroll, 2);
        page.Children.Add(scroll);
        var foot = Footer();
        Grid.SetRow(foot, 3);
        page.Children.Add(foot);
        var root = new Grid();
        root.Children.Add(Brand.Glow());
        root.Children.Add(page);
        // Only this strip along the top drags the window; without it Windows treats the whole window as title bar.
        var drag = new Grid { Height = 36, VerticalAlignment = VerticalAlignment.Top, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        root.Children.Add(drag);
        Content = root;
        SetTitleBar(drag);
        Render();
        var t = DispatcherQueue.CreateTimer();
        t.Interval = TimeSpan.FromSeconds(1);
        t.Tick += (_, _) => Poll();
        t.Start();
        Poll();
        Closed += (_, _) => { foreach (var w in open.Values.ToList()) w.Close(); Application.Current.Exit(); };
    }

    static FrameworkElement Footer()
    {
        var foot = new StackPanel { Spacing = 10, Margin = new Thickness(0, 16, 0, 0) };
        if (Adb.Path == null)
        {
            var warn = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            warn.Children.Add(new FontIcon { Glyph = "\uE7BA", FontSize = 14, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xF7, 0x93, 0x1E)) });
            warn.Children.Add(new TextBlock { Text = "DeskReach needs adb: winget install Google.PlatformTools", FontSize = 12.5, TextWrapping = TextWrapping.Wrap });
            foot.Children.Add(warn);
        }
        var row = new Grid { ColumnDefinitions = { new() { Width = GridLength.Auto }, new() } };
        var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        label.Children.Add(new FontIcon { Glyph = "\uED14", FontSize = 15 }); // QR code
        label.Children.Add(new TextBlock { Text = "Pair over Wi‑Fi" });
        var pair = new Button { Content = label, Padding = new Thickness(14, 8, 14, 9), CornerRadius = new CornerRadius(10) };
        pair.Click += (_, _) => PairingWindow.Show();
        row.Children.Add(pair);
        var note = new TextBlock { Text = "Cable or Wi‑Fi, switched automatically", FontSize = 12, Foreground = Brand.Secondary, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Right, TextAlignment = TextAlignment.Right, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(12, 0, 0, 0) };
        Grid.SetColumn(note, 1);
        row.Children.Add(note);
        foot.Children.Add(row);
        return foot;
    }

    public Device? Find(string id) => phones.FirstOrDefault(p => p.Id == id);

    /// Refreshes the list; `then` runs on the UI thread once it's updated.
    public void Poll(Action? then = null)
    {
        if (then != null) waiting.Add(then);
        if (polling) return;
        polling = true;
        Task.Run(() =>
        {
            var (found, links) = Adb.List();
            foreach (var l in links.Where(l => !l.Wireless))
                lock (switched) if (switched.Add(l.Serial)) Task.Run(() => Adb.MoveToWiFi(l.Serial));
            if (DateTime.Now - lastReconnect > TimeSpan.FromSeconds(8))
            {
                lastReconnect = DateTime.Now;
                foreach (var a in Adb.Known.Where(a => !links.Any(l => l.Serial == a))) Task.Run(() => Adb.Run("connect", a));
            }
            DispatcherQueue.TryEnqueue(() =>
            {
                polling = false;
                if (!found.SequenceEqual(phones)) { phones = found; Render(); }
                // DR_OPEN=1 (testing): open the first phone found.
                if (Environment.GetEnvironmentVariable("DR_OPEN") == "1" && open.Count == 0 && phones.Count > 0 && !autoOpened) { autoOpened = true; Open(phones[0]); }
                foreach (var w in open.Values) w.DevicesChanged(phones);
                var done = waiting.ToList(); waiting.Clear();
                foreach (var a in done) a();
            });
        });
    }

    void Render()
    {
        list.Children.Clear();
        heading.Text = phones.Count == 0 ? "Connect a phone" : "Choose a phone";
        if (phones.Count == 0) { list.Children.Add(Searching()); return; }
        foreach (var d in phones) list.Children.Add(Card(d));
    }

    /// One phone: a glass card that opens it when clicked.
    UIElement Card(Device d)
    {
        var g = new Grid { ColumnSpacing = 14, ColumnDefinitions = { new() { Width = GridLength.Auto }, new(), new() { Width = GridLength.Auto } } };
        g.Children.Add(Brand.Tile());
        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 3 };
        words.Children.Add(new TextBlock { Text = d.Name, FontSize = 17, FontWeight = FontWeights.SemiBold });
        var how = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        how.Children.Add(new FontIcon { Glyph = d.Wireless ? "\uE701" : "\uE88E", FontSize = 13, Foreground = Brand.Secondary }); // Wi-Fi / USB
        how.Children.Add(new TextBlock { Text = d.Wireless ? "Wi‑Fi" : "Cable", FontSize = 13, Foreground = Brand.Secondary });
        words.Children.Add(how);
        Grid.SetColumn(words, 1);
        g.Children.Add(words);
        var pill = Brand.Pill("Open");
        Grid.SetColumn((FrameworkElement)pill, 2);
        g.Children.Add(pill);
        var b = new Button
        {
            Content = g, HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Padding = new Thickness(14), CornerRadius = new CornerRadius(20),
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
        };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(b, $"Open {d.Name} over {(d.Wireless ? "Wi-Fi" : "the cable")}");
        b.Click += (_, _) => Open(d);
        return b;
    }

    /// Nothing found yet: a softly pulsing phone, and what to do.
    static UIElement Searching()
    {
        var s = new StackPanel { Spacing = 16 };
        s.Children.Add(Brand.Pulse());
        s.Children.Add(new TextBlock { Text = "Looking for your phone…", FontSize = 16, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center });
        var tips = new StackPanel { Spacing = 10 };
        tips.Children.Add(Brand.Tip(1, "On the phone, turn on USB debugging in Developer options."));
        tips.Children.Add(Brand.Tip(2, "Plug it into this PC and tap Allow on the phone."));
        tips.Children.Add(Brand.Tip(3, "No cable? Pair over Wi‑Fi below."));
        s.Children.Add(Brand.Glass(tips));
        return s;
    }

    void Open(Device d)
    {
        if (open.TryGetValue(d.Id, out var w)) { w.Activate(); return; }
        w = new MirrorWindow(this, d);
        open[d.Id] = w;
        w.Closed += (_, _) => open.Remove(d.Id);
        w.Activate();
    }
}
