#!/bin/sh
# Dev helper for the Parallels VM (run on the Mac): start the VM build of DeskReach, opening the first phone (DR_OPEN=1).
PS='Stop-Process -Name DeskReach -Force -ErrorAction SilentlyContinue; Start-Sleep 1; $env:DR_OPEN="1"; $env:DR_DEBUG_INPUT="1"; Start-Process "C:\dev\deskreach-windows\DeskReach\bin\ARM64\Release\net8.0-windows10.0.22621.0\win-arm64\DeskReach.exe"'
timeout 60 prlctl exec "Windows 11" --current-user powershell -NoProfile -EncodedCommand "$(printf '%s' "$PS" | iconv -t UTF-16LE | base64)" >/dev/null 2>&1
