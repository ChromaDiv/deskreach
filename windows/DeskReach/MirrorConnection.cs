using System.Buffers.Binary;
using System.Net.Sockets;

namespace DeskReach;

/// One TCP session with the phone: handshake, then video packets in (on a background thread), control packets out.
sealed class MirrorConnection(string host, int port, string token)
{
    readonly TcpClient tcp = new() { NoDelay = true }; // send each touch at once, never batched
    NetworkStream? stream;
    volatile bool finished;
    public bool Started { get; private set; }
    /// type, capture time (µs, phone clock), payload. Called on the reading thread.
    public Action<Wire.In, long, byte[]>? OnPacket;
    /// started, reason. Called once, on the reading thread.
    public Action<bool, string>? OnEnd;

    public void Start() => new Thread(Run) { IsBackground = true, Priority = ThreadPriority.AboveNormal, Name = "deskreach.video" }.Start();

    void Run()
    {
        try
        {
            if (!tcp.ConnectAsync(host, port).Wait(5000)) throw new IOException("Timed out.");
            stream = tcp.GetStream();
            stream.Write([.. Wire.Magic, .. System.Text.Encoding.ASCII.GetBytes((token + "000000")[..6])]);
            var hello = new byte[5];
            stream.ReadExactly(hello);
            if (!hello.AsSpan(0, 4).SequenceEqual(Wire.Magic)) throw new IOException("That isn't a DeskReach phone.");
            if (hello[4] != 0) throw new IOException("The phone refused the connection.");
            Started = true;
            var h = new byte[13];
            while (!finished)
            {
                stream.ReadExactly(h);
                long pts = BinaryPrimitives.ReadInt64BigEndian(h.AsSpan(1));
                int len = BinaryPrimitives.ReadInt32BigEndian(h.AsSpan(9));
                if (h[0] is < 1 or > 3 || len <= 0 || len >= 16 << 20) throw new IOException("Bad packet from the phone.");
                var body = new byte[len];
                stream.ReadExactly(body);
                OnPacket?.Invoke((Wire.In)h[0], pts, body);
            }
        }
        catch (Exception e) { if (e is not IOException and not SocketException and not AggregateException and not ObjectDisposedException) App.LogError(e); End(e is AggregateException a ? a.InnerException?.Message ?? a.Message : e.Message); }
    }

    readonly object sendLock = new();
    public void Send(byte[] d)
    {
        if (!Started || finished) return;
        try { lock (sendLock) stream?.Write(d); } catch { }
    }

    public void Close() { finished = true; tcp.Close(); }

    void End(string why)
    {
        if (finished) return;
        finished = true;
        tcp.Close();
        OnEnd?.Invoke(Started, why);
    }
}
