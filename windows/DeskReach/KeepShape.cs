using System.Runtime.InteropServices;

namespace DeskReach;

/// Keeps a window's picture area in a fixed aspect ratio while the user resizes it, from any edge or corner,
/// by correcting the drag rectangle Windows proposes (WM_SIZING) before the window is drawn at that size.
static partial class KeepShape
{
    const uint WM_SIZING = 0x0214, WM_ENTERSIZEMOVE = 0x0231;
    delegate nint SubclassProc(nint hwnd, uint msg, nint wParam, nint lParam, nint id, nint data);
    [LibraryImport("comctl32.dll")] private static partial int SetWindowSubclass(nint hwnd, SubclassProc proc, nint id, nint data);
    [LibraryImport("comctl32.dll")] private static partial nint DefSubclassProc(nint hwnd, uint msg, nint wParam, nint lParam);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool GetWindowRect(nint hwnd, out Rect r);
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MonitorInfo { public int Size; public Rect Monitor, Work; public int Flags; }
    [LibraryImport("user32.dll")] private static partial nint MonitorFromWindow(nint hwnd, int flags);
    [LibraryImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static partial bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);

    static readonly List<SubclassProc> alive = []; // the delegates must outlive the windows

    /// aspect: picture width ÷ height. picture: the picture area's current size in physical pixels.
    /// minWidth: the smallest outer width, in physical pixels.
    public static void Attach(nint hwnd, Func<double> aspect, Func<(double w, double h)> picture, Func<int> minWidth)
    {
        double padX = 0, padY = 0; // window size minus picture size, measured when a resize starts
        SubclassProc proc = (h, msg, wp, lp, id, data) =>
        {
            if (msg == WM_ENTERSIZEMOVE && GetWindowRect(h, out var r))
            {
                var (pw, ph) = picture();
                padX = r.Right - r.Left - pw;
                padY = r.Bottom - r.Top - ph;
            }
            else if (msg == WM_SIZING && padY > 0)
            {
                var rc = Marshal.PtrToStructure<Rect>(lp);
                int edge = (int)wp; // 1 left, 2 right, 3 top, 4 top-left, 5 top-right, 6 bottom, 7 bottom-left, 8 bottom-right
                double a = aspect();
                double w = Math.Max(rc.Right - rc.Left, minWidth()) - padX, hgt = rc.Bottom - rc.Top - padY;
                bool sides = edge is 1 or 2, topBottom = edge is 3 or 6;
                // Sides drive the height, top and bottom the width; corners follow whichever was dragged further.
                if (sides || (!topBottom && w / a >= hgt)) hgt = w / a; else w = hgt * a;
                // Stop at the screen's edge on the side being dragged, keeping the shape (a few pixels of slack for the invisible border).
                var mi = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
                if (GetMonitorInfoW(MonitorFromWindow(h, 2), ref mi))
                {
                    double room = (edge is 3 or 4 or 5 ? rc.Bottom - mi.Work.Top : mi.Work.Bottom - rc.Top) + 12 - padY;
                    if (hgt > room) { hgt = room; w = hgt * a; }
                }
                int W = (int)Math.Round(w + padX), H = (int)Math.Round(hgt + padY);
                if (edge is 1 or 4 or 7) rc.Left = rc.Right - W; else rc.Right = rc.Left + W;
                if (edge is 3 or 4 or 5) rc.Top = rc.Bottom - H; else rc.Bottom = rc.Top + H;
                Marshal.StructureToPtr(rc, lp, false);
                return 1;
            }
            return DefSubclassProc(h, msg, wp, lp);
        };
        alive.Add(proc);
        SetWindowSubclass(hwnd, proc, 1, 0);
    }

    /// Calls back when the user starts (true) or ends (false) dragging or resizing the window (the system move loop).
    public static void OnMoveLoop(nint hwnd, Action<bool> moving)
    {
        SubclassProc proc = (h, msg, wp, lp, id, data) =>
        {
            if (msg == WM_ENTERSIZEMOVE) moving(true);
            else if (msg == 0x0232 /* WM_EXITSIZEMOVE */) moving(false);
            return DefSubclassProc(h, msg, wp, lp);
        };
        alive.Add(proc);
        SetWindowSubclass(hwnd, proc, 2, 0);
    }
}
