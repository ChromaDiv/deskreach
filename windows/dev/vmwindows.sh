#!/bin/sh
# Dev helper (run on the Mac): list DeskReach's windows in the VM with their screen rectangles (physical pixels).
PS='Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices; using System.Collections.Generic;
public static class Wn {
  delegate bool CB(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(CB cb, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT r, int s);
  public struct RECT { public int L, T, R, B; }
  public static List<string> List(uint pid) {
    SetProcessDPIAware(); var o = new List<string>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) { var s = new StringBuilder(100); GetWindowText(h, s, 100); RECT r; DwmGetWindowAttribute(h, 9, out r, 16);
        o.Add(string.Format("{0}: {1},{2} to {3},{4}", s, r.L, r.T, r.R, r.B)); } return true; }, IntPtr.Zero);
    return o; } }
"@
foreach ($p in Get-Process DeskReach) { [Wn]::List($p.Id) }'
timeout 60 prlctl exec "Windows 11" --current-user powershell -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64)" 2>&1 | grep " to "
