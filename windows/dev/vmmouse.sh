#!/bin/sh
# Dev helper for the Parallels VM (run on the Mac): drive the VM's mouse. vmmouse.sh move X Y | click X Y | drag X1 Y1 X2 Y2 (physical pixels)
DEF='[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(int f, int x, int y, int d, int e);
[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool r);
[DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);'
if [ "$1" = move ]; then ACT="[W.U]::mouse_event(0x8001,[int]($2*65535/[W.U]::GetSystemMetrics(0)),[int]($3*65535/[W.U]::GetSystemMetrics(1)),0,0)"
elif [ "$1" = click ]; then ACT="[W.U]::SetCursorPos($2,$3) | Out-Null; Start-Sleep -m 100; [W.U]::mouse_event(2,0,0,0,0); Start-Sleep -m 60; [W.U]::mouse_event(4,0,0,0,0)"
else ACT="[W.U]::SetCursorPos($2,$3) | Out-Null; Start-Sleep -m 100; [W.U]::mouse_event(2,0,0,0,0); \$sw=[W.U]::GetSystemMetrics(0); \$sh=[W.U]::GetSystemMetrics(1); for(\$i=1;\$i -le 15;\$i++){ \$x=$2+($4-$2)*\$i/15; \$y=$3+($5-$3)*\$i/15; [W.U]::mouse_event(0x8001,[int](\$x*65535/\$sw),[int](\$y*65535/\$sh),0,0); Start-Sleep -m 16 }; Start-Sleep -m 30; [W.U]::mouse_event(4,0,0,0,0)"; fi
PS="Add-Type -Namespace W -Name U -MemberDefinition @'
$DEF
'@
[W.U]::SetProcessDPIAware() | Out-Null
# Each prlctl exec opens an invisible terminal window that would catch the clicks: move it out of the way.
Get-Process WindowsTerminal -ErrorAction SilentlyContinue | Where-Object { \$_.MainWindowTitle -like '*prl_tools*' } | ForEach-Object { [W.U]::MoveWindow(\$_.MainWindowHandle,-5000,-5000,100,100,\$true) | Out-Null }
Start-Sleep -m 150
$ACT"
timeout 60 prlctl exec "Windows 11" --current-user powershell -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64)" 2>&1 | grep -o "<S S=\"Error\">[^<]*" | head -5
