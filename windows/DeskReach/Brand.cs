using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;

namespace DeskReach;

/// DeskReach's look on Windows, shared by the device list and the pairing window: the same jade, graphite and
/// glass as the Mac app and the phone app, in Windows 11's materials (acrylic, Fluent icons, light and dark).
static class Brand
{
    public static readonly Color Jade = Color.FromArgb(255, 0x17, 0xC9, 0x8B);
    public static readonly Color OnJade = Color.FromArgb(255, 0x05, 0x2A, 0x1C); // text on jade
    public static readonly Color Graphite = Color.FromArgb(255, 0x22, 0x25, 0x2C);

    /// A glass window: acrylic edge to edge, content under the caption buttons, not resizable.
    public static void GlassWindow(Window w, string title, double width, double height)
    {
        Ui.Setup(w, title, width, height);
        w.SystemBackdrop = new DesktopAcrylicBackdrop(); // translucent: the wallpaper shows through softly
        var tb = w.AppWindow.TitleBar;
        tb.ButtonBackgroundColor = tb.ButtonInactiveBackgroundColor = Microsoft.UI.Colors.Transparent;
        if (w.AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter p) { p.IsMaximizable = false; p.IsResizable = false; }
    }

    /// The soft jade glow behind a window's header, so the glass has a little colour of its own.
    public static UIElement Glow() => new Ellipse
    {
        Width = 360, Height = 360, Margin = new Thickness(-150, -190, 0, 0),
        HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false,
        Fill = new RadialGradientBrush
        {
            GradientStops = { new GradientStop { Color = Color.FromArgb(80, Jade.R, Jade.G, Jade.B), Offset = 0 }, new GradientStop { Color = Color.FromArgb(0, Jade.R, Jade.G, Jade.B), Offset = 1 } },
        },
    };

    /// DeskReach's icon beside its name and "by ChromaDiv"; the icon follows light and dark mode.
    public static UIElement Header(string title, string subtitle, bool icon = true)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14 };
        if (icon)
        {
            var img = new Image { Width = 58, Height = 58 };
            void Pick() => img.Source = new BitmapImage(new Uri(System.IO.Path.Combine(AppContext.BaseDirectory, "Assets",
                img.ActualTheme == ElementTheme.Dark ? "icon-dark.png" : "icon-light.png")));
            img.Loaded += (_, _) => Pick();
            img.ActualThemeChanged += (_, _) => Pick();
            row.Children.Add(img);
        }
        var words = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Spacing = 1 };
        words.Children.Add(new TextBlock { Text = title, FontSize = 28, FontWeight = Microsoft.UI.Text.FontWeights.Bold, CharacterSpacing = -15 });
        words.Children.Add(new TextBlock { Text = subtitle, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.Medium, Foreground = Secondary });
        row.Children.Add(words);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetHeadingLevel(words, Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel.Level1);
        return row;
    }

    public static Brush Secondary => (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];

    /// A glass card: Windows' card fill (translucent, light or dark) with its hairline edge.
    public static Border Glass(UIElement child, double radius = 18, double pad = 16) => new()
    {
        Child = child, Padding = new Thickness(pad), CornerRadius = new CornerRadius(radius),
        Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
        BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"], BorderThickness = new Thickness(1),
    };

    /// A numbered step: a jade disc with the number, then the words.
    public static UIElement Tip(int n, string text)
    {
        var g = new Grid { ColumnSpacing = 10, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() } };
        g.Children.Add(new Border
        {
            Width = 20, Height = 20, CornerRadius = new CornerRadius(10), Background = new SolidColorBrush(Jade), VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 1, 0, 0),
            Child = new TextBlock { Text = $"{n}", FontSize = 11, FontWeight = Microsoft.UI.Text.FontWeights.Bold, Foreground = new SolidColorBrush(OnJade), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
        });
        var t = new TextBlock { Text = text, FontSize = 13.5, TextWrapping = TextWrapping.Wrap };
        Grid.SetColumn(t, 1);
        g.Children.Add(t);
        return g;
    }

    /// The jade "Open" capsule on a phone card.
    public static UIElement Pill(string text) => new Border
    {
        CornerRadius = new CornerRadius(14), Padding = new Thickness(16, 6, 16, 7), Background = new SolidColorBrush(Jade), VerticalAlignment = VerticalAlignment.Center,
        Child = new TextBlock { Text = text, FontSize = 13.5, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Foreground = new SolidColorBrush(OnJade) },
    };

    /// A graphite tile with a jade Fluent glyph (a phone, by default).
    public static Border Tile(string glyph = "", double size = 46) => new()
    {
        Width = size, Height = size, CornerRadius = new CornerRadius(size * 0.27), Background = new SolidColorBrush(Graphite),
        Child = new FontIcon { Glyph = glyph, FontSize = size * 0.45, Foreground = new SolidColorBrush(Jade) },
    };

    /// A phone on a graphite disc inside a softly pulsing jade halo: "looking".
    public static UIElement Pulse()
    {
        var halo = new Ellipse { Width = 96, Height = 96, Fill = new SolidColorBrush(Jade), Opacity = 0.24, RenderTransformOrigin = new Windows.Foundation.Point(0.5, 0.5), RenderTransform = new ScaleTransform { ScaleX = 0.9, ScaleY = 0.9 } };
        var g = new Grid { Width = 110, Height = 110, HorizontalAlignment = HorizontalAlignment.Center };
        g.Children.Add(halo);
        g.Children.Add(new Ellipse { Width = 60, Height = 60, Fill = new SolidColorBrush(Graphite) });
        g.Children.Add(new FontIcon { Glyph = "", FontSize = 26, Foreground = new SolidColorBrush(Jade) });
        var sb = new Storyboard { RepeatBehavior = RepeatBehavior.Forever, AutoReverse = true };
        void Anim(DependencyObject target, string prop, double to)
        {
            var a = new DoubleAnimation { To = to, Duration = TimeSpan.FromSeconds(1.4), EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } };
            Storyboard.SetTarget(a, target);
            Storyboard.SetTargetProperty(a, prop);
            sb.Children.Add(a);
        }
        Anim(halo.RenderTransform, "ScaleX", 1.12);
        Anim(halo.RenderTransform, "ScaleY", 1.12);
        Anim(halo, "Opacity", 0.06);
        g.Loaded += (_, _) => sb.Begin();
        g.Unloaded += (_, _) => sb.Stop();
        return g;
    }
}
