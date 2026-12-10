#!/bin/sh
# Dev helper (run on the Mac): screenshot the VM's screen from inside Windows into windows/out/shot.png.
PS='Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type -Namespace W -Name D -MemberDefinition @"
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool r);
"@
[W.D]::SetProcessDPIAware() | Out-Null
Get-Process WindowsTerminal -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like "*prl_tools*" } | ForEach-Object { [W.D]::MoveWindow($_.MainWindowHandle,-5000,-5000,100,100,$true) | Out-Null }
Start-Sleep -m 300
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
$bmp.Save("\\Mac\deskreach\windows\out\shot.png")'
timeout 60 prlctl exec "Windows 11" --current-user powershell -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64)" >/dev/null 2>&1
