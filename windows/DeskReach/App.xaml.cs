using Microsoft.UI.Xaml;
using Windows.Media.Core;

namespace DeskReach;

public partial class App : Application
{
    PickerWindow? picker;
    /// Whether this PC can decode HEVC (it needs Microsoft's HEVC Video Extensions); otherwise phones send H.264.
    public static bool HevcDecoder { get; private set; }

    public App() => InitializeComponent();

    protected override async void OnLaunched(LaunchActivatedEventArgs args)
    {
        try
        {
            var found = await new CodecQuery().FindAllAsync(CodecKind.Video, CodecCategory.Decoder, CodecSubtypes.VideoFormatHevc);
            HevcDecoder = found.Count > 0 && Environment.GetEnvironmentVariable("DR_CODEC") != "avc";
        }
        catch { }
        picker = new PickerWindow();
        picker.Activate();
    }
}
