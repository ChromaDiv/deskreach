using Microsoft.UI.Composition;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace DeskReach;

/// A clearer acrylic than Windows' default for the phone's bar and rail: thin, lightly tinted, so the desktop really
/// shows through, like the Mac app's glass. Tinted for light or dark mode, and re-tinted when the mode changes.
sealed class ClearGlass : SystemBackdrop
{
    DesktopAcrylicController? glass;

    protected override void OnTargetConnected(ICompositionSupportsSystemBackdrop target, XamlRoot root)
    {
        base.OnTargetConnected(target, root);
        glass = new DesktopAcrylicController { Kind = DesktopAcrylicKind.Thin };
        Tint(root);
        glass.AddSystemBackdropTarget(target);
        glass.SetSystemBackdropConfiguration(GetDefaultSystemBackdropConfiguration(target, root)); // solid when unfocused, as Windows does
    }

    protected override void OnDefaultSystemBackdropConfigurationChanged(ICompositionSupportsSystemBackdrop target, XamlRoot root) => Tint(root);

    void Tint(XamlRoot root)
    {
        if (glass == null) return;
        bool dark = (root.Content as FrameworkElement)?.ActualTheme != ElementTheme.Light;
        glass.TintColor = dark ? Windows.UI.Color.FromArgb(255, 0x1C, 0x1E, 0x22) : Windows.UI.Color.FromArgb(255, 0xF4, 0xF5, 0xF6);
        glass.TintOpacity = dark ? 0.22f : 0.25f;
        glass.LuminosityOpacity = dark ? 0.55f : 0.6f;
        glass.FallbackColor = dark ? Windows.UI.Color.FromArgb(255, 0x24, 0x26, 0x2B) : Windows.UI.Color.FromArgb(255, 0xEE, 0xEF, 0xF1);
    }

    protected override void OnTargetDisconnected(ICompositionSupportsSystemBackdrop target)
    {
        base.OnTargetDisconnected(target);
        glass?.RemoveSystemBackdropTarget(target);
        glass?.Dispose();
        glass = null;
    }
}
