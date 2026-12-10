using Microsoft.UI.Xaml;
using Windows.Media.Core;

namespace DeskReach;

public partial class App : Application
{
    PickerWindow? picker;
    /// Whether this PC can decode HEVC (it needs Microsoft's HEVC Video Extensions); otherwise phones send H.264.
    public static bool HevcDecoder { get; private set; }

    public App()
    {
        InitializeComponent();
        // Keep a record of anything that goes wrong (%LOCALAPPDATA%\DeskReach\errors.log); a lost frame or packet shouldn't take the app down.
        UnhandledException += (_, e) => { LogError(e.Exception); e.Handled = true; };
        AppDomain.CurrentDomain.UnhandledException += (_, e) => LogError(e.ExceptionObject as Exception);
    }

    public static void LogError(Exception? e)
    {
        try
        {
            var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DeskReach");
            Directory.CreateDirectory(dir);
            File.AppendAllText(Path.Combine(dir, "errors.log"), $"{DateTime.Now:s} {e}\n");
        }
        catch { }
    }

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
