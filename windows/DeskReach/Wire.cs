using System.Buffers.Binary;
using System.Text;

namespace DeskReach;

/// The DeskReach wire protocol (TCP, big-endian), the same one the Mac app speaks. Must match android/.../Server.kt.
/// Handshake: we send "DRK1" + 6-byte token; the phone answers "DRK1" + 0 (ok) or 1 (wrong token).
/// Phone → PC: type u8, pts i64 (µs), length u32, payload. 1 config (w u16, h u16, Annex-B parameter sets), 2 frame, 3 keyframe.
static class Wire
{
    public const int ServerPort = 27184;
    public static readonly byte[] Magic = "DRK1"u8.ToArray();
    public enum In : byte { Config = 1, Frame = 2, Keyframe = 3 }
    public enum Touch : byte { Down = 0, Up = 1, Move = 2 }
    public enum Key : byte { Back = 1, Home = 2, Recents = 3, Notifications = 4, Lock = 5, Apps = 7, ScreenOff = 8, ScreenOn = 9, Backspace = 10, Enter = 11 }
}

/// Control packets, PC → phone. Coordinates are 0…1 of the phone screen.
static class Out
{
    public static byte[] Touch(Wire.Touch a, float x, float y) => Pack(1, (byte)a, x, y);
    public static byte[] Key(Wire.Key k) => [2, (byte)k];
    public static byte[] Text(string s)
    {
        var u = Encoding.UTF8.GetBytes(s.Length > 1000 ? s[..1000] : s);
        var d = new byte[3 + u.Length];
        d[0] = 3;
        BinaryPrimitives.WriteUInt16BigEndian(d.AsSpan(1), (ushort)u.Length);
        u.CopyTo(d, 3);
        return d;
    }
    public static byte[] Scroll(float x, float y, float dx, float dy)
    {
        var d = new byte[17];
        d[0] = 4;
        for (int i = 0; i < 4; i++) BinaryPrimitives.WriteSingleBigEndian(d.AsSpan(1 + i * 4), new[] { x, y, dx, dy }[i]);
        return d;
    }
    public static readonly byte[] Keyframe = [5];
    public static byte[] Quality(int percent) => [6, (byte)Math.Clamp(percent, 10, 100)];

    static byte[] Pack(byte type, byte action, float x, float y)
    {
        var d = new byte[10];
        d[0] = type; d[1] = action;
        BinaryPrimitives.WriteSingleBigEndian(d.AsSpan(2), x);
        BinaryPrimitives.WriteSingleBigEndian(d.AsSpan(6), y);
        return d;
    }
}

/// Adapts the phone's bitrate to the network (port of the Mac's RateControl; see Protocol.swift for the reasoning).
/// Only a standing delay (even the least-late frame in 300 ms is >40 ms late) cuts quality; single late frames are Wi-Fi hiccups.
sealed class RateControl
{
    public int Percent { get; private set; } = 100;
    double minNow = double.PositiveInfinity, minPrev = double.PositiveInfinity, bucketStart;
    double windowStart, leastLate = double.PositiveInfinity, calmSince;

    public int? Frame(long ptsMicros, double now)
    {
        double offset = now * 1000 - ptsMicros / 1000.0;
        if (now - bucketStart > 5) { minPrev = minNow; minNow = double.PositiveInfinity; bucketStart = now; }
        minNow = Math.Min(minNow, offset);
        if (windowStart == 0) { windowStart = now; calmSince = now; }
        leastLate = Math.Min(leastLate, offset - Math.Min(minNow, minPrev));
        if (now - windowStart < 0.3) return null;
        int old = Percent;
        if (leastLate > 40) { Percent = Math.Max(20, Percent * 7 / 10); calmSince = now; }
        else if (leastLate > 15) calmSince = now;
        else if (now - calmSince >= 2 && Percent < 100) { Percent = Math.Min(100, Percent + 10); calmSince = now; }
        windowStart = now; leastLate = double.PositiveInfinity;
        return Percent != old ? Percent : null;
    }
}
