# Contributing to DeskReach

Thanks for helping. Bug reports, phone compatibility reports and pull requests are all welcome.

## Reporting a bug

[Open an issue](https://github.com/ChromaDiv/deskreach/issues) with:

- your computer: Mac model and macOS version, or PC and Windows version (x64 or Arm),
- your phone model and Android version,
- cable or Wi‑Fi,
- what you did, what you expected, and what happened.

For touch or typing problems, the input logs help a lot: run DeskReach with `DR_DEBUG_INPUT=1` (see [Building](docs/BUILDING.md#debugging)) and attach the logs. On Windows, also attach `%LOCALAPPDATA%\DeskReach\errors.log` if it exists.

## Phone compatibility

DeskReach has been tested most on a Pixel 8, and the Windows app most on Windows 11 on Arm. If you try it on another phone, a short note in an issue ("Galaxy S24, Android 15: works, except …") is genuinely useful.

## Pull requests

1. [Build the apps you changed](docs/BUILDING.md). For the Mac, make sure `./build-app.sh` passes its self-test; for Windows, that `windows\build.cmd` builds for both x64 and arm64.
2. Keep changes focused; one fix or feature per pull request.
3. If you change the wire protocol, change every end (`Protocol.swift`, `Wire.cs` and `Server.kt`) and the table in [How it works](docs/HOW-IT-WORKS.md#wire-protocol). A feature added to one computer app should come to the other too, or be noted in the changelog.
4. If you change the phone app, raise its version in all three places (see [Building](docs/BUILDING.md#phone-app)).
5. Describe what you tested, on which devices.

## Style

- Match the code around you. The project has no dependencies beyond the platforms (plus Jetpack Compose in the phone app's UI, and QRCoder for the Windows app's pairing code); please keep it that way unless there's a strong reason.
- Comment *why*, not *what*.
- Write user-facing text plainly: say what happens, in the user's words.

By contributing, you agree your work is released under the [MIT license](LICENSE).
