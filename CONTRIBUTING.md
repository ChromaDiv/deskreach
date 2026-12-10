# Contributing to DeskReach

Thanks for helping. Bug reports, phone compatibility reports and pull requests are all welcome.

## Reporting a bug

[Open an issue](https://github.com/ChromaDiv/deskreach/issues) with:

- your Mac model and macOS version,
- your phone model and Android version,
- cable or Wi‑Fi,
- what you did, what you expected, and what happened.

For touch or typing problems, the input logs help a lot: run DeskReach with `DR_DEBUG_INPUT=1` (see [Building](docs/BUILDING.md#debugging)) and attach both logs.

## Phone compatibility

DeskReach has been tested most on a Pixel 8. If you try it on another phone, a short note in an issue ("Galaxy S24, Android 15: works, except …") is genuinely useful.

## Pull requests

1. [Build both apps](docs/BUILDING.md) and make sure `./build-app.sh` passes its self-test.
2. Keep changes focused; one fix or feature per pull request.
3. If you change the wire protocol, change both ends (`Protocol.swift` and `Server.kt`) and the table in [How it works](docs/HOW-IT-WORKS.md#wire-protocol).
4. If you change the phone app, raise its version on both sides (see [Building](docs/BUILDING.md#phone-app)).
5. Describe what you tested, on which devices.

## Style

- Match the code around you. The project has no dependencies beyond the platforms (plus Jetpack Compose in the phone app's UI); please keep it that way unless there's a strong reason.
- Comment *why*, not *what*.
- Write user-facing text plainly: say what happens, in the user's words.

By contributing, you agree your work is released under the [MIT license](LICENSE).
