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
        Brand.GlassWindow(this, "Pair over Wi-Fi", 400, 660);
        var page = new StackPanel { Padding = new Thickness(26, 38, 26, 22) };
        page.Children.Add(Brand.Header("Pair over Wi‑Fi", "No cable needed. Once per phone.", icon: false));

        // The QR on a white card, in either mode: scanners need the white around it.
        var qr = new Image { Width = 200, Height = 200, Source = Qr($"WIFI:T:ADB;S:{name};P:{code};;") };
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(qr, "Pairing QR code");
        var card = new Border
        {
            Child = qr, Padding = new Thickness(18), CornerRadius = new CornerRadius(26), Background = new SolidColorBrush(Microsoft.UI.Colors.White),
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"], BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 24, 0, 22),
            Translation = new System.Numerics.Vector3(0, 0, 24), Shadow = new ThemeShadow(),
        };
        page.Children.Add(card);

        var steps = new StackPanel { Spacing = 11 };
        steps.Children.Add(Brand.Tip(1, "On the phone, open Settings ▸ Developer options ▸ Wireless debugging."));
        steps.Children.Add(Brand.Tip(2, "Tap Pair device with QR code."));
        steps.Children.Add(Brand.Tip(3, "Scan this code. Keep the phone on the same Wi‑Fi as this PC."));
        page.Children.Add(Brand.Glass(steps));
        var statusCard = Brand.Glass(status, 16, 14);
        statusCard.Margin = new Thickness(0, 14, 0, 0);
        page.Children.Add(statusCard);
        var root = new Grid();
        root.Children.Add(Brand.Glow());
        root.Children.Add(page);
        // Only this strip along the top drags the window; without it Windows treats the whole window as title bar.
        var drag = new Grid { Height = 36, VerticalAlignment = VerticalAlignment.Top, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        root.Children.Add(drag);
        Content = root;
        SetTitleBar(drag);

        timer = DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromSeconds(1);
        timer.Tick += (_, _) => Look();
        Closed += (_, _) => { timer.Stop(); if (current == this) current = null; };
        Start();
    }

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
            _ => new ProgressRing { IsActive = true, Width = 18, Height = 18, Foreground = new SolidColorBrush(Brand.Jade) },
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
