#!/bin/sh
# Dev helper (run on the Mac): move a DeskReach window in the VM by its title. vmmovewin.sh "Title" X Y (physical pixels)
PS='Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public static class Mv {
  delegate bool CB(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(CB cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  public static bool Move(string title, int x, int y) { SetProcessDPIAware(); bool ok = false;
    EnumWindows((h, l) => { var s = new StringBuilder(100); GetWindowText(h, s, 100);
      if (IsWindowVisible(h) && s.ToString() == title) { ok = SetWindowPos(h, IntPtr.Zero, x, y, 0, 0, 0x15); return false; } return true; }, IntPtr.Zero);
    return ok; } }
"@
'"[Mv]::Move('$1', $2, $3)"
timeout 60 prlctl exec "Windows 11" --current-user powershell -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64)" 2>&1 | grep -o "True\|False" | head -1
