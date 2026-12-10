using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;

namespace DeskReach;

static class Ui
{
    public static readonly Windows.UI.Color Jade = Windows.UI.Color.FromArgb(255, 0x17, 0xC9, 0x8B);

    /// Mica, the app icon, and a size in device-independent pixels.
    public static void Setup(Window w, string title, double width, double height)
    {
        w.Title = title;
        w.SystemBackdrop = new MicaBackdrop();
        w.ExtendsContentIntoTitleBar = true;
        var icon = Path.Combine(AppContext.BaseDirectory, "DeskReach.ico");
        if (File.Exists(icon)) w.AppWindow.SetIcon(icon);
        Resize(w, width, height);
    }

    public static double Scale(Window w) => Win32.GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(w)) / 96.0;

    public static void Resize(Window w, double width, double height)
    {
        var s = Scale(w);
        w.AppWindow.ResizeClient(new SizeInt32((int)(width * s), (int)(height * s)));
    }

    /// The usable area of the display the window is on, in device-independent pixels.
    public static (double w, double h) WorkArea(Window w)
    {
        var a = DisplayArea.GetFromWindowId(w.AppWindow.Id, DisplayAreaFallback.Nearest).WorkArea;
        var s = Scale(w);
        return (a.Width / s, a.Height / s);
    }

    public static TextBlock Text(string s, double size = 14, Windows.UI.Text.FontWeight? weight = null, double opacity = 1) =>
        new() { Text = s, FontSize = size, FontWeight = weight ?? Microsoft.UI.Text.FontWeights.Normal, Opacity = opacity, TextWrapping = TextWrapping.Wrap };

    public static FontIcon Glyph(string g, double size = 16) => new() { Glyph = g, FontSize = size };
}

static partial class Win32
{
    [System.Runtime.InteropServices.LibraryImport("user32.dll")]
    public static partial uint GetDpiForWindow(nint hwnd);
}
