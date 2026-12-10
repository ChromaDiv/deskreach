using System.Diagnostics;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace DeskReach;

/// A phone, and the adb connection to use for it right now (the cable when plugged in, otherwise Wi-Fi).
sealed record Device(string Id, string Serial, string Name)
{
    /// Wireless serials look like "adb-XXXX._adb-tls-connect._tcp" or "192.168.1.5:5555".
    public bool Wireless => Serial.Contains("._adb-tls-connect") || Serial.Contains(':');
}

/// Runs the adb commands DeskReach needs. Port of the Mac app's DeviceFinder (Devices.swift).
static class Adb
{
    public const string Package = "com.mymaclab.deskreach";
    /// The phone app bundled with this app (android/app/build.gradle.kts versionCode). Keep in step.
    public const int PhoneAppVersion = 6;

    public static readonly string? Path = new[]
    {
        System.IO.Path.Combine(AppContext.BaseDirectory, "adb", "adb.exe"),
        System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Android", "Sdk", "platform-tools", "adb.exe"),
    }.Concat((Environment.GetEnvironmentVariable("PATH") ?? "").Split(';').Select(d => System.IO.Path.Combine(d.Trim(), "adb.exe")))
     .FirstOrDefault(File.Exists);

    public static string? Run(params string[] args) => RunFor(TimeSpan.FromSeconds(10), args);

    /// Runs adb, giving up after `limit` (a phone that drops off Wi-Fi can leave adb waiting forever).
    public static string? RunFor(TimeSpan limit, params string[] args)
    {
        if (Path == null) return null;
        var psi = new ProcessStartInfo(Path) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false, CreateNoWindow = true };
        foreach (var a in args) psi.ArgumentList.Add(a);
        try
        {
            using var p = Process.Start(psi)!;
            p.StandardError.ReadToEndAsync();
            var o = p.StandardOutput.ReadToEndAsync();
            if (!p.WaitForExit(limit)) { try { p.Kill(); } catch { } return null; }
            return p.ExitCode == 0 ? o.Result : null;
        }
        catch { return null; }
    }

    static readonly Dictionary<string, string> hardware = []; // adb connection → the phone's own serial number

    /// One entry per phone (the cable wins), plus every raw connection.
    public static (List<Device> phones, List<Device> links) List()
    {
        var links = new List<Device>();
        foreach (var line in (Run("devices", "-l") ?? "").Split('\n').Skip(1))
        {
            var f = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (f.Length < 2 || f[1] != "device") continue;
            var model = f.FirstOrDefault(x => x.StartsWith("model:"))?[6..].Replace('_', ' ') ?? f[0];
            lock (hardware)
                if (!hardware.ContainsKey(f[0]))
                {
                    var sn = Run("-s", f[0], "shell", "getprop", "ro.serialno")?.Trim();
                    hardware[f[0]] = string.IsNullOrEmpty(sn) ? f[0] : sn;
                }
            lock (hardware) links.Add(new Device(hardware[f[0]], f[0], model));
        }
        var best = new Dictionary<string, Device>();
        var order = new List<string>();
        foreach (var l in links)
        {
            if (best.TryGetValue(l.Id, out var b)) { if (b.Wireless && !l.Wireless) best[l.Id] = l; }
            else { best[l.Id] = l; order.Add(l.Id); }
        }
        return (order.Select(i => best[i]).ToList(), links);
    }

    // Phones plugged in before: adb Wi-Fi addresses to reconnect to.
    static readonly string KnownFile = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DeskReach", "wifi.json");
    public static List<string> Known
    {
        get { try { return JsonSerializer.Deserialize<List<string>>(File.ReadAllText(KnownFile)) ?? []; } catch { return []; } }
        set { Directory.CreateDirectory(System.IO.Path.GetDirectoryName(KnownFile)!); File.WriteAllText(KnownFile, JsonSerializer.Serialize(value.TakeLast(8))); }
    }

    /// While on the cable (already trusted), make adb on the phone also listen on Wi-Fi and connect to it,
    /// so unplugging keeps the phone in the list. Lasts until the phone restarts.
    public static void MoveToWiFi(string serial)
    {
        var ip = WifiIP(serial);
        if (ip == null) return;
        var addr = $"{ip}:5555";
        if (Run("-s", serial, "shell", "getprop", "service.adb.tcp.port")?.Trim() != "5555")
        {
            Run("-s", serial, "tcpip", "5555");
            Thread.Sleep(2000);
        }
        Run("connect", addr);
        Known = Known.Where(a => a != addr).Append(addr).ToList();
    }

    public static string? WifiIP(string serial)
    {
        var host = serial.Split(':')[0];
        if (Regex.IsMatch(host, @"^\d+\.\d+\.\d+\.\d+$")) return host;
        var m = Regex.Match(Run("-s", serial, "shell", "ip", "-f", "inet", "addr", "show", "wlan0") ?? "", @"inet ([\d.]+)/");
        return m.Success ? m.Groups[1].Value : null;
    }

    /// `adb forward` a free local port to the server's port on the phone.
    public static int? Forward(string serial) =>
        int.TryParse(Run("-s", serial, "forward", "tcp:0", $"tcp:{Wire.ServerPort}")?.Trim(), out var p) ? p : null;

    /// The width of the phone's screen in millimetres (pixels ÷ real dpi), for Phone Size.
    public static double? ScreenWidthMM(string serial)
    {
        var o = Run("-s", serial, "shell", "dumpsys", "display") ?? "";
        var size = Regex.Match(o, @"Built-in Screen"": uniqueId=""[^""]*"", (\d+) x \d+");
        var dpi = Regex.Match(o, @"density \d+, ([\d.]+) x [\d.]+ dpi");
        if (!size.Success || !dpi.Success) return null;
        double px = double.Parse(size.Groups[1].Value), x = double.Parse(dpi.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture);
        return x > 0 ? px / x * 25.4 : null;
    }

    /// Installs the phone side if it's missing or older than the bundled one.
    public static void EnsureInstalled(string serial)
    {
        var apk = System.IO.Path.Combine(AppContext.BaseDirectory, "DeskReach.apk");
        if (!File.Exists(apk)) return;
        var m = Regex.Match(Run("-s", serial, "shell", "dumpsys", "package", Package) ?? "", @"versionCode=(\d+)");
        if ((m.Success ? int.Parse(m.Groups[1].Value) : 0) < PhoneAppVersion) RunFor(TimeSpan.FromMinutes(2), "-s", serial, "install", "-r", apk);
    }

    /// Ends a server left running on the phone (it would hold the port).
    public static void StopServer(string serial) => Run("-s", serial, "shell", "pkill -f 'deskreach[.]Server'");

    /// Starts the server on the phone as the shell user; it serves one connection, then exits.
    /// With a token it also listens on Wi-Fi, so video can skip adb's tunnel. avc: H.264 for PCs without an HEVC decoder.
    public static Process? StartServer(string serial, string? token, bool avc)
    {
        if (Path == null) return null;
        var psi = new ProcessStartInfo(Path) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
        foreach (var a in new[] { "-s", serial, "shell",
            (token != null ? $"DR_TOKEN={token} " : "") + (avc ? "DR_CODEC=avc " : "") +
            $"CLASSPATH=$(pm path {Package} | cut -d: -f2) app_process / {Package}.Server" }) psi.ArgumentList.Add(a);
        try
        {
            var p = Process.Start(psi)!;
            p.StandardOutput.ReadToEndAsync(); p.StandardError.ReadToEndAsync();
            return p;
        }
        catch { return null; }
    }
}
