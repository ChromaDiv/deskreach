#!/bin/sh
# Dev helper for the Parallels VM (run on the Mac): copy windows/ into the Parallels "Windows 11" VM and build there.
# Needs the deskreach folder shared with the VM and the .NET 8 SDK in %USERPROFILE%\.dotnet.
prlctl exec "Windows 11" --current-user cmd /c "taskkill /im DeskReach.exe /f >nul 2>&1 & robocopy \\\\Mac\\deskreach\\windows C:\\dev\\deskreach-windows /MIR /NFL /NDL /NJH /NJS /XD bin obj out >nul & cd /d C:\\dev\\deskreach-windows\\DeskReach && %USERPROFILE%\\.dotnet\\dotnet.exe build -c Release -r win-arm64 -p:Platform=ARM64 -nologo -v q 2>&1" | grep -E " error |Build succeeded|FAILED" | sed 's/\[C:.*//' | sort -u
