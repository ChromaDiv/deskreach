@echo off
rem Builds DeskReach for Windows (run inside Windows). Usage: build.cmd [arm64|x64]
set ARCH=%1
if "%ARCH%"=="" set ARCH=arm64
if "%ARCH%"=="arm64" (set PLAT=ARM64) else (set PLAT=x64)
dotnet publish "%~dp0DeskReach\DeskReach.csproj" -c Release -r win-%ARCH% -p:Platform=%PLAT% -o "%~dp0out\win-%ARCH%" -nologo -v q
