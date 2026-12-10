using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;

namespace DeskReach;

/// Shown in the phone window until the first frame arrives, like the Mac app's (ConnectingView.swift): deep graphite
/// silk whose soft folds of light (a faint jade among them) drift and sway, "Connecting to" and the phone's name, with
/// a band of light passing through the name. Animated per frame while visible.
sealed class ConnectingView : Grid
{
    // (colour, x, y, angle, speed, phase, opacity, thickness): positions as fractions of the size, as on the Mac.
    static readonly (uint c, double x, double y, double a, double sp, double ph, double op, double th)[] Folds =
    [
        (0x5C6678, -0.25, -0.2, -28, 0.11, 0, 0.8, 0.18),
        (0x217A5E, 0.28, 0.14, -34, 0.08, 2.1, 0.55, 0.2),
        (0x4D5769, 0.02, 0.42, -22, 0.13, 4.2, 0.7, 0.16),
        (0x7A8594, 0.32, -0.4, -40, 0.07, 1.3, 0.45, 0.14),
        (0xBFC9D9, -0.2, -0.13, -28, 0.11, 0, 0.3, 0.035), // light catching the silk
        (0x8CD9B8, 0.24, 0.22, -34, 0.08, 2.1, 0.22, 0.03),
    ];
    readonly Canvas canvas = new();
    readonly Ellipse[] folds;
    readonly TextBlock caption = new() { Text = "Connecting to", FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.Medium, HorizontalAlignment = HorizontalAlignment.Center };
    readonly TextBlock title = new() { FontSize = 26, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap };
    readonly GradientStop[] shine = [.. Enumerable.Range(0, 5).Select(_ => new GradientStop())];
    readonly StackPanel words = new() { Spacing = 6, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(24, 0, 24, 0) };
    readonly DateTime start = DateTime.Now;
    bool running;

    public ConnectingView(string name)
    {
        Background = new LinearGradientBrush
        {
            StartPoint = new(0, 0), EndPoint = new(0, 1),
            GradientStops = { new GradientStop { Color = C(0xFF1A1C21), Offset = 0 }, new GradientStop { Color = C(0xFF08090B), Offset = 1 } },
        };
        folds = [.. Folds.Select(f => new Ellipse
        {
            // A long soft band: transparent at its ends and edges, the colour through the middle.
            Fill = new RadialGradientBrush
            {
                GradientStops = { new GradientStop { Color = C(0xFF000000 | f.c), Offset = 0 }, new GradientStop { Color = C(0x80000000 | f.c), Offset = 0.45 }, new GradientStop { Color = C(f.c), Offset = 1 } },
            },
            Opacity = f.op,
            RenderTransform = new CompositeTransform(),
        })];
        foreach (var e in folds) canvas.Children.Add(e);
        canvas.IsHitTestVisible = false;
        Children.Add(canvas);
        caption.Foreground = new SolidColorBrush(C(0x80FFFFFF));
        title.Text = name;
        title.Foreground = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(1, 0), GradientStops = { shine[0], shine[1], shine[2], shine[3], shine[4] } };
        words.Children.Add(caption);
        words.Children.Add(title);
        words.Opacity = 0;
        words.RenderTransform = new TranslateTransform { Y = 8 };
        Children.Add(words);
        Clip = new RectangleGeometry();
        SizeChanged += (_, e) => Clip.Rect = new(0, 0, e.NewSize.Width, e.NewSize.Height);
        Loaded += (_, _) => Run(true);
        Unloaded += (_, _) => Run(false);
        RegisterPropertyChangedCallback(VisibilityProperty, (_, _) => Run(Visibility == Visibility.Visible));
    }

    public string Caption { set { caption.Text = value; caption.Visibility = value.Length > 0 ? Visibility.Visible : Visibility.Collapsed; } }

    void Run(bool on)
    {
        if (on == running) return;
        running = on;
        if (on) CompositionTarget.Rendering += Frame; else CompositionTarget.Rendering -= Frame;
    }

    void Frame(object? _, object __)
    {
        double t = (DateTime.Now - start).TotalSeconds, w = ActualWidth, h = ActualHeight;
        if (w <= 0) return;
        for (int i = 0; i < folds.Length; i++)
        {
            var f = Folds[i];
            double s = Math.Sin(t * f.sp + f.ph), c = Math.Cos(t * f.sp * 0.8 + f.ph);
            var e = folds[i];
            e.Width = w * 1.6; e.Height = h * f.th * 2.2; // wider than the Mac's: no blur here, the gradient does the softening
            var tr = (CompositeTransform)e.RenderTransform;
            tr.CenterX = e.Width / 2; tr.CenterY = e.Height / 2;
            tr.Rotation = f.a + 6 * s;
            tr.TranslateX = w / 2 - e.Width / 2 + w * (f.x + 0.08 * c);
            tr.TranslateY = h / 2 - e.Height / 2 + h * (f.y + 0.05 * s);
        }
        // The words fade and rise in over 0.8 s; a band of light crosses the name every 2.6 s.
        double fade = Math.Min(1, t / 0.8);
        words.Opacity = fade;
        ((TranslateTransform)words.RenderTransform).Y = 8 * (1 - fade);
        double p = t % 2.6 / 2.6 * 1.45 - 0.225;
        var dim = C(0xB8FFFFFF);
        shine[0].Offset = 0; shine[0].Color = dim;
        shine[1].Offset = Math.Clamp(p - 0.22, 0, 1); shine[1].Color = dim;
        shine[2].Offset = Math.Clamp(p, 0, 1); shine[2].Color = C(0xFFFFFFFF);
        shine[3].Offset = Math.Clamp(p + 0.22, 0, 1); shine[3].Color = dim;
        shine[4].Offset = 1; shine[4].Color = dim;
    }

    static Color C(uint argb) => Color.FromArgb((byte)(argb >> 24), (byte)(argb >> 16), (byte)(argb >> 8), (byte)argb);
}
