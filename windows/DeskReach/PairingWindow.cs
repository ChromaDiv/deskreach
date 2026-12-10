using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using QRCoder;

namespace DeskReach;

/// Pair a phone over Wi-Fi, no cable: a QR code for Android's "Pair device with QR code", then adb finds the phone
/// over mDNS and pairs with the code inside it. Port of the Mac's QRPairing and PairingView.
sealed class PairingWindow : Window
{
    static PairingWindow? current;
    readonly string name = "DeskReach-" + new string(Enumerable.Range(0, 6).Select(_ => "abcdefghjkmnpqrstuvwxyz23456789"[Random.Shared.Next(31)]).ToArray());
    readonly string code = Random.Shared.Next(1_000_000).ToString("D6");
    readonly Grid status = new() { ColumnSpacing = 10, ColumnDefinitions = { new() { Width = GridLength.Auto }, new(), new() { Width = GridLength.Auto } } };
    readonly Microsoft.UI.Dispatching.DispatcherQueueTimer timer;
    bool busy, done;

    public static void Show()
    {
        current?.Close();
        current = new PairingWindow();
        current.Activate();
    }

    PairingWindow()
    {
        Ui.Setup(this, "Pair over Wi-Fi", 400, 650);
        if (AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter p) { p.IsMaximizable = false; p.IsResizable = false; }
        var root = new StackPanel { Padding = new Thickness(26, 40, 26, 22), Spacing = 0 };
        root.Children.Add(Ui.Text("Pair over Wi‑Fi", 26, Microsoft.UI.Text.FontWeights.Bold));
        root.Children.Add(Ui.Text("No cable needed. Once per phone.", 13, Microsoft.UI.Text.FontWeights.Medium, 0.65));

        // The QR on a white card: scanners need the white around it.
        var qr = new Image { Width = 210, Height = 210, Source = Qr($"WIFI:T:ADB;S:{name};P:{code};;") };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(qr, "Pairing QR code");
        root.Children.Add(new Border
        {
            Child = qr, Padding = new Thickness(16), CornerRadius = new CornerRadius(22), Background = new SolidColorBrush(Microsoft.UI.Colors.White),
            HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 22, 0, 22),
        });

        var steps = new StackPanel { Spacing = 11 };
        string[] tips = ["On the phone, open Settings ▸ Developer options ▸ Wireless debugging.", "Tap Pair device with QR code.", "Scan this code. Keep the phone on the same Wi‑Fi as this PC."];
        for (int i = 0; i < tips.Length; i++)
        {
            var row = new Grid { ColumnSpacing = 10, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() } };
            row.Children.Add(new Border
            {
                Width = 22, Height = 22, CornerRadius = new CornerRadius(11), VerticalAlignment = VerticalAlignment.Top,
                Background = new SolidColorBrush(Windows.UI.Color.FromArgb(46, Ui.Jade.R, Ui.Jade.G, Ui.Jade.B)),
                Child = new TextBlock { Text = $"{i + 1}", FontSize = 12, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
            });
            var t = Ui.Text(tips[i], 13);
            Grid.SetColumn(t, 1);
            row.Children.Add(t);
            steps.Children.Add(row);
        }
        root.Children.Add(Card(steps));
        status.Margin = new Thickness(0, 14, 0, 0);
        root.Children.Add(Card(status));
        Content = root;

        timer = DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromSeconds(1);
        timer.Tick += (_, _) => Look();
        Closed += (_, _) => { timer.Stop(); if (current == this) current = null; };
        Start();
    }

    static Border Card(UIElement child) => new()
    {
        Child = child, Padding = new Thickness(16), CornerRadius = new CornerRadius(16), Margin = new Thickness(0, 0, 0, 12),
        Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
        BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"], BorderThickness = new Thickness(1),
    };

    static BitmapImage Qr(string text)
    {
        using var gen = new QRCodeGenerator();
        var png = new PngByteQRCode(gen.CreateQrCode(text, QRCodeGenerator.ECCLevel.M)).GetGraphic(10, drawQuietZones: false);
        var img = new BitmapImage();
        using var s = new MemoryStream(png);
        img.SetSource(s.AsRandomAccessStream());
        return img;
    }

    void Start() { done = false; Show("waiting"); timer.Start(); }

    /// Polls adb's mDNS list for our pairing service; when the phone appears, pairs with the code.
    void Look()
    {
        if (busy || done) return;
        busy = true;
        string name = this.name, code = this.code;
        Task.Run(() =>
        {
            var line = (Adb.Run("mdns", "services") ?? "").Split('\n').FirstOrDefault(l => l.Contains(name) && l.Contains("_adb-tls-pairing"));
            if (line != null) DispatcherQueue.TryEnqueue(() => Show("pairing"));
            bool? paired = line == null ? null : Adb.Run("pair", line.Split((char[])[' ', '\t'], StringSplitOptions.RemoveEmptyEntries)[^1].Trim(), code)?.Contains("Successfully paired") == true;
            DispatcherQueue.TryEnqueue(() =>
            {
                busy = false;
                if (paired == null) return;
                done = true;
                timer.Stop();
                Show(paired.Value ? "paired" : "failed");
                if (paired.Value)
                {
                    var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromSeconds(2.5); t.IsRepeating = false;
                    t.Tick += (_, _) => Close(); t.Start();
                }
            });
        });
    }

    void Show(string state)
    {
        status.Children.Clear();
        UIElement icon = state switch
        {
            "paired" => new FontIcon { Glyph = "", FontSize = 20, Foreground = new SolidColorBrush(Ui.Jade) },
            "failed" => new FontIcon { Glyph = "", FontSize = 20, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xF7, 0x93, 0x1E)) },
            _ => new ProgressRing { IsActive = true, Width = 18, Height = 18 },
        };
        status.Children.Add(icon);
        var text = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(Ui.Text(state switch
        {
            "waiting" => "Waiting for your phone…",
            "pairing" => "Pairing…",
            "paired" => "Paired",
            _ => "Couldn't pair. Check both are on the same Wi‑Fi.",
        }, 13, Microsoft.UI.Text.FontWeights.Medium));
        if (state == "paired") text.Children.Add(Ui.Text("Your phone appears in DeskReach in a moment.", 12, opacity: 0.65));
        Grid.SetColumn(text, 1);
        status.Children.Add(text);
        if (state == "failed")
        {
            var retry = new Button { Content = "Try again" };
            retry.Click += (_, _) => Start();
            Grid.SetColumn(retry, 2);
            status.Children.Add(retry);
        }
    }
}
