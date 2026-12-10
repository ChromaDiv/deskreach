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

    public PickerWindow()
    {
        Ui.Setup(this, "DeskReach", 440, 560);
        var header = new StackPanel { Margin = new Thickness(28, 44, 28, 18), Spacing = 2 };
        header.Children.Add(Ui.Text("DeskReach", 30, FontWeights.SemiBold));
        header.Children.Add(Ui.Text("by ChromaDiv", 13, opacity: 0.6));
        var root = new Grid { RowDefinitions = { new() { Height = GridLength.Auto }, new() { Height = new GridLength(1, GridUnitType.Star) }, new() { Height = GridLength.Auto } } };
        root.Children.Add(header);
        var scroll = new ScrollViewer { Content = list, Padding = new Thickness(20, 0, 20, 0) };
        Grid.SetRow(scroll, 1);
        root.Children.Add(scroll);
        var pair = new Button { Content = "Pair over Wi‑Fi", HorizontalAlignment = HorizontalAlignment.Stretch };
        pair.Click += (_, _) => PairingWindow.Show();
        var foot = new StackPanel { Spacing = 10, Margin = new Thickness(28, 12, 28, 20) };
        foot.Children.Add(pair);
        foot.Children.Add(Ui.Text("Or plug in once: your phone then also works over Wi‑Fi until it restarts.", 12, opacity: 0.6));
        Grid.SetRow(foot, 2);
        root.Children.Add(foot);
        Content = root;
        Render();
        var t = DispatcherQueue.CreateTimer();
        t.Interval = TimeSpan.FromSeconds(1);
        t.Tick += (_, _) => Poll();
        t.Start();
        Poll();
        Closed += (_, _) => { foreach (var w in open.Values.ToList()) w.Close(); Application.Current.Exit(); };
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
        if (Adb.Path == null)
        {
            list.Children.Add(Card(Ui.Glyph("", 22), "DeskReach needs adb",
                "Install Android's platform tools and put adb.exe on your PATH, or in an adb folder next to DeskReach.exe.", null));
            return;
        }
        if (phones.Count == 0)
        {
            list.Children.Add(Card(new ProgressRing { IsActive = true, Width = 22, Height = 22 }, "Looking for your phone",
                "Plug in your Android phone with USB debugging on, and tap Allow on the phone.", null));
            return;
        }
        foreach (var d in phones)
        {
            var b = new Button { Content = "Open", Style = (Style)Application.Current.Resources["AccentButtonStyle"], MinWidth = 76 };
            b.Click += (_, _) => Open(d);
            list.Children.Add(Card(Ui.Glyph("", 22), d.Name, d.Wireless ? "Wi‑Fi" : "Cable", b));
        }
    }

    static Border Card(UIElement icon, string title, string detail, UIElement? action)
    {
        var g = new Grid { ColumnSpacing = 14, ColumnDefinitions = { new() { Width = GridLength.Auto }, new(), new() { Width = GridLength.Auto } } };
        var badge = new Border { Width = 44, Height = 44, CornerRadius = new CornerRadius(12), Child = icon,
            Background = new SolidColorBrush(Windows.UI.Color.FromArgb(40, Ui.Jade.R, Ui.Jade.G, Ui.Jade.B)) };
        g.Children.Add(badge);
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 2 };
        text.Children.Add(Ui.Text(title, 15, FontWeights.SemiBold));
        text.Children.Add(Ui.Text(detail, 12, opacity: 0.65));
        Grid.SetColumn(text, 1);
        g.Children.Add(text);
        if (action != null) { Grid.SetColumn((FrameworkElement)action, 2); ((FrameworkElement)action).VerticalAlignment = VerticalAlignment.Center; g.Children.Add(action); }
        return new Border
        {
            Child = g, Padding = new Thickness(14), CornerRadius = new CornerRadius(14),
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"], BorderThickness = new Thickness(1),
        };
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
