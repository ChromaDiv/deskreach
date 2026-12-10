# Security and privacy

DeskReach shows and controls your phone, so it's worth being clear about what it can access and how it's protected.

## What DeskReach can do on your phone

DeskReach uses Android's developer connection (adb), as scrcpy and Android Studio do. Through it, your computer (Mac or Windows PC) starts a small program on the phone with the same rights as adb itself. While a computer is connected, that program can:

- see the phone's screen,
- send touches, keys and text,
- change the keyboard, screen timeout and screen power, all of which it restores when the computer disconnects.

It doesn't read your files, messages or contacts, and it doesn't run when no computer is connected.

## Where your data goes

- **Nowhere outside your network.** Video and input go directly between the phone and your computer, over the cable or your local Wi‑Fi. There are no servers, accounts, analytics or tracking.
- **Over Wi‑Fi,** the phone accepts only a computer that knows a one-time 6-character key, made fresh for each session and passed to the phone over adb.
- **The Wi‑Fi stream isn't encrypted yet.** On your own home network that's usually fine; on shared or public Wi‑Fi, use the cable. Encryption is on the [roadmap](README.md#roadmap).

## The plug-in-once Wi‑Fi mode

To make unplugging seamless, DeskReach turns on adb over Wi‑Fi (port 5555) while the phone is plugged in. Another device on the same network would still need you to tap **Allow** on the phone before it could connect. On public Wi‑Fi, prefer QR pairing (Wireless debugging), which is encrypted, or the cable. The setting resets when the phone restarts.

## The apps themselves

The Mac and Windows downloads are built from this repository's source. They aren't notarized (Mac) or code-signed (Windows) yet, which is why the first launch shows a warning; both are on the roadmap. If you'd rather not trust a download, [build them yourself](docs/BUILDING.md).

## Reporting a vulnerability

Please don't open a public issue for security problems. Use GitHub's **private vulnerability reporting** on this repository (the *Security* tab ▸ *Report a vulnerability*). We'll reply as soon as we can and credit you in the fix, unless you'd rather not be named.
