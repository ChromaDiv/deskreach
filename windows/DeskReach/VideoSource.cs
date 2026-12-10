using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Media.Core;
using Windows.Media.MediaProperties;

namespace DeskReach;

/// Feeds the phone's video to Windows' media pipeline, which decodes it in hardware.
/// The player runs in real-time mode (no buffering); if decoding falls behind, the backlog is dropped and the
/// phone is asked for a fresh keyframe, so the picture never lags further and further behind.
sealed class VideoSource
{
    public readonly MediaStreamSource Mss;
    public readonly uint Width, Height;
    readonly byte[] config; // parameter sets, sent ahead of every keyframe (the decoder wants them in-band)
    readonly Queue<MediaStreamSample> queue = new();
    MediaStreamSourceSampleRequest? pending;
    MediaStreamSourceSampleRequestDeferral? deferral;
    long firstPts = -1;
    bool waitingForKeyframe = true;
    public Action? NeedKeyframe;
    public Action? OnFirstFrame;

    public VideoSource(byte[] configPacket)
    {
        Width = (uint)(configPacket[0] << 8 | configPacket[1]);
        Height = (uint)(configPacket[2] << 8 | configPacket[3]);
        config = configPacket[4..];
        var props = IsHevc(config) ? VideoEncodingProperties.CreateHevc() : VideoEncodingProperties.CreateH264();
        props.Width = Width; props.Height = Height;
        Mss = new MediaStreamSource(new VideoStreamDescriptor(props)) { BufferTime = TimeSpan.Zero, IsLive = true, CanSeek = false };
        Mss.Starting += (_, e) => e.Request.SetActualStartPosition(TimeSpan.Zero);
        Mss.SampleRequested += (_, e) =>
        {
            lock (queue)
            {
                if (queue.Count > 0) { e.Request.Sample = queue.Dequeue(); return; }
                pending = e.Request;
                deferral = e.Request.GetDeferral();
            }
        };
    }

    /// HEVC parameter sets start with a VPS (NAL type 32); H.264 ones with an SPS.
    public static bool IsHevc(byte[] annexB)
    {
        for (int i = 0; i + 3 < annexB.Length; i++)
            if (annexB[i] == 0 && annexB[i + 1] == 0 && annexB[i + 2] == 1) return ((annexB[i + 3] >> 1) & 0x3F) == 32;
        return false;
    }

    /// Called on the network thread for each access unit (Annex-B).
    public void Push(byte[] au, long ptsMicros, bool key)
    {
        if (waitingForKeyframe && !key) return;
        waitingForKeyframe = false;
        if (firstPts < 0) firstPts = ptsMicros;
        var data = key ? [.. config, .. au] : au;
        var sample = MediaStreamSample.CreateFromBuffer(data.AsBuffer(), TimeSpan.FromTicks((ptsMicros - firstPts) * 10));
        sample.KeyFrame = key;
        bool first = false;
        lock (queue)
        {
            if (pending != null)
            {
                pending.Sample = sample;
                pending = null;
                deferral!.Complete();
                deferral = null;
            }
            else if (queue.Count >= 6) // the decoder is behind: drop the backlog and restart from a keyframe
            {
                queue.Clear();
                waitingForKeyframe = true;
                NeedKeyframe?.Invoke();
            }
            else queue.Enqueue(sample);
            if (OnFirstFrame != null) { first = true; }
        }
        if (first) { var f = OnFirstFrame; OnFirstFrame = null; f?.Invoke(); }
    }
}
