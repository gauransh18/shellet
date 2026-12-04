<p align="center">
  <img src="Racklight/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Hither app icon: a hermit crab whose shell is a small retro computer">
</p>

<h1 align="center">Hither</h1>

<p align="center">Your Macs, from your iPhone and iPad.</p>

Hither shows your Mac's screen on your iPhone or iPad, turns the phone into a trackpad
and keyboard, and gives you the controls you'd otherwise walk over for: volume,
brightness, sleep, restart. It talks straight to the Mac with what macOS already has,
so there's no account, no cloud service and nothing you have to install on the Mac.

Hither is free software under the GPLv3. The App Store version (coming January 2027) is
free to download, with an optional Pro upgrade that pays for development. Build it
yourself from this repository and you get everything.

## What it does

- **Finds your Macs** on your network by itself (Bonjour), or add one by address.
- **Screen:** the Mac's display over VNC, using macOS Screen Sharing.
- **Trackpad and keyboard:** pointer, clicks, scrolling and gestures; typing, dictation
  and modifier keys.
- **Dashboard:** power, sleep, volume, battery, Bluetooth and opening apps, over SSH
  using macOS Remote Login.
- **Hither Tools** (optional, installed from the app with one tap): brightness and
  speaker volume on external displays, and switching audio output.
- **Away from home:** works over [Tailscale](https://tailscale.com), so your Macs stay
  on your own network.
- **Six looks:** Console, Night Rack, Paper, Modular, Pop and Hello. Each is a complete
  design, not a colour swap.
- Passwords are kept in the iOS Keychain.

## On the Mac

In **System Settings → General → Sharing**:

1. Turn on **Screen Sharing** (for the screen, trackpad and keyboard).
2. Turn on **Remote Login** (for the dashboard controls).

The app's tutorial walks through this on first launch.

## Build it

You need a Mac with Xcode (iOS 17 SDK or later) and
[XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
```

```bash
xcodegen generate
```

```bash
open Racklight.xcodeproj
```

Pick your own team under **Signing & Capabilities**, then run on a simulator or device.
Swift Package Manager fetches the dependencies on the first build.

Measure speed in a **Release** build. In Debug, the VNC key exchange runs unoptimized
and connecting can take 20 seconds; in Release it takes about 1.6.

### Names in the code

The project started as Racklight, and the internal names stayed: the target, folders,
bundle ID (`app.racklight.spike`) and Keychain service. Changing them would wipe saved
Macs and passwords for existing users. Everything people see says Hither.

## Project layout

| Folder | What's in it |
| --- | --- |
| `Racklight/App` | App entry, splash, tutorial, mascot, motion tokens (`Feel.swift`) |
| `Racklight/Machines` | Saved Macs, discovery, Keychain, Tailscale addresses |
| `Racklight/Session` | The VNC session and the frame renderer |
| `Racklight/RemoteScreen` | Remote screen view, trackpad, keyboard, dictation |
| `Racklight/MacControl` | The dashboard and the SSH commands behind it |
| `Racklight/Skins` | The six looks |
| `RacklightTool` | `hither-tool`, the small Mac helper behind Hither Tools |
| `scripts` | Build helpers and the mascot asset script |
| `art/mascot` | Source art for the mascot (see [TRADEMARKS.md](TRADEMARKS.md)) |
| `design-archive` | Earlier design explorations, kept for reference |

## Contributing

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md)
first; pull requests need a one-time signature of the [CLA](CLA.md). Found a security
problem? See [SECURITY.md](SECURITY.md) and please don't open a public issue.

What's planned: [ROADMAP.md](ROADMAP.md).

## Licence

Hither is free software: you can redistribute it and modify it under the terms of the
[GNU General Public License v3](LICENSE).

The Hither name, icon and mascot are not covered by that licence. Forks are welcome under
their own name and art; see [TRADEMARKS.md](TRADEMARKS.md).

Hither is built on RoyalVNCKit, Citadel, SwiftNIO and other open-source packages; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Hither is an independent project and is not affiliated with Apple. Mac, macOS, iPhone and
iPad are trademarks of Apple Inc.
