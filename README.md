<p align="center">
  <img src="Racklight/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Shellet app icon: a hermit crab whose shell is a small retro computer">
</p>

<h1 align="center">Shellet</h1>

<p align="center">Your Macs, from your iPhone and iPad.</p>

Shellet shows your Mac's screen on your iPhone or iPad, turns the phone into a trackpad
and keyboard, and gives you the controls you'd otherwise walk over for: volume,
brightness, sleep, restart. It talks straight to the Mac with what macOS already has,
so there's no account, no cloud service and nothing you have to install on the Mac.

Shellet is free software under the GPLv3. For now you get it by building it yourself
with Xcode (below), and everything is free. An App Store version comes later.

<p align="center">
  <img src="docs/images/splash.gif" width="220" alt="Shellet opening: the crab walks in, types shellet on its own screen, and the app opens out of that screen">
</p>

![Shellet in four screens: the Console look's list of computers, a terminal on a Mac, and the Paper and Hello looks](docs/images/screens.png)

## What it does

- **Finds your Macs** on your network by itself (Bonjour), or add one by address.
- **Screen:** the Mac's display over VNC, using macOS Screen Sharing.
- **Trackpad and keyboard:** pointer, clicks, scrolling and gestures; typing, dictation
  and modifier keys.
- **Dashboard:** power, sleep, volume, battery, Bluetooth and opening apps, over SSH
  using macOS Remote Login.
- **Terminal:** a shell on any computer you've added, over SSH: Macs with Remote Login
  on, and Linux machines or a Raspberry Pi running an SSH server.
- **Shellet Tools** (optional, installed from the app with one tap): brightness and
  speaker volume on external displays, and switching audio output.
- **Away from home:** works over [Tailscale](https://tailscale.com), so your Macs stay
  on your own network.
- **Six looks:** Console, Night Rack, Paper, Modular, Pop and Hello. Each is a complete
  design, not a colour swap.
- Passwords are kept in the iOS Keychain.

## Is it free?

Yes. Everything in this repository is free when you build it yourself, and it stays that
way.

The App Store version, when it comes, will be free for one computer at home, with an
optional Shellet Pro upgrade (every computer, away access, the dashboard, every look) to
pay for development. That only applies to the App Store build: copies built from this
repository have every Pro feature unlocked (see `ProStore.sellsPro` in
`Racklight/App/Pro.swift`).

## On the Mac

In **System Settings → General → Sharing**:

1. Turn on **Screen Sharing** (for the screen, trackpad and keyboard).
2. Turn on **Remote Login** (for the dashboard controls).

The app's tutorial walks through this on first launch.

## Build it

You need a Mac with a recent Xcode (Shellet is built with Xcode 27), an iPhone or iPad on
iOS 17 or later, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen). A free Apple ID is enough.

1. Install XcodeGen:

   ```bash
   brew install xcodegen
   ```

2. Tell Xcode who signs your copy. Copy the example settings file:

   ```bash
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```

   Then open `Config/Local.xcconfig` and fill in two lines: your team ID (Xcode →
   Settings → Accounts → your Apple ID) and a bundle ID of your own, like
   `com.yourname.shellet`. The file is gitignored.

3. Generate the project and open it:

   ```bash
   xcodegen generate
   ```

   ```bash
   open Racklight.xcodeproj
   ```

4. Plug in your iPhone or iPad, pick it as the run destination and press Run. Swift
   Package Manager fetches the dependencies on the first build. If Xcode says the
   Metal Toolchain is missing (the terminal view needs it), install it once:

   ```bash
   xcodebuild -downloadComponent MetalToolchain
   ```

5. The first time, iOS asks you to allow it:
   - **Developer Mode:** Settings → Privacy & Security → Developer Mode, turn it on and
     restart.
   - **Trust your profile:** Settings → General → VPN & Device Management → your Apple
     ID → Trust.

With a free Apple ID the app stops opening after 7 days. Run it from Xcode again to
renew it. A paid developer account makes that a year.

The simulator works too, without any of the signing steps.

Measure speed in a **Release** build. In Debug, the VNC key exchange runs unoptimized
and connecting can take 20 seconds; in Release it takes about 1.6.

### Names in the code

The project started as Racklight (and was briefly called Hither), and the internal names stayed: the target, folders,
bundle ID (`app.racklight.spike`) and Keychain service. Changing them would wipe saved
Macs and passwords for existing users. Everything people see says Shellet.

## Project layout

| Folder | What's in it |
| --- | --- |
| `Racklight/App` | App entry, splash, tutorial, mascot, motion tokens (`Feel.swift`) |
| `Racklight/Machines` | Saved Macs, discovery, Keychain, Tailscale addresses |
| `Racklight/Session` | The VNC session and the frame renderer |
| `Racklight/RemoteScreen` | Remote screen view, trackpad, keyboard, dictation |
| `Racklight/MacControl` | The dashboard and the SSH commands behind it |
| `Racklight/Terminal` | The SSH terminal |
| `Racklight/Skins` | The six looks |
| `RacklightTool` | `shellet-tool`, the small Mac helper behind Shellet Tools |
| `scripts` | Build helpers |
| `design-archive` | Earlier design explorations, kept for reference |

## Contributing

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md)
first; pull requests need a one-time signature of the [CLA](CLA.md). Found a security
problem? See [SECURITY.md](SECURITY.md) and please don't open a public issue.

What's planned: [ROADMAP.md](ROADMAP.md).

## Licence

Shellet is free software: you can redistribute it and modify it under the terms of the
[GNU General Public License v3](LICENSE).

The Shellet name, icon and mascot are not covered by that licence. Forks are welcome under
their own name and art; see [TRADEMARKS.md](TRADEMARKS.md).

Shellet is built on RoyalVNCKit, Citadel, SwiftNIO and other open-source packages; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Privacy: [PRIVACY.md](PRIVACY.md).

Shellet is an independent project and is not affiliated with Apple. Mac, macOS, iPhone and
iPad are trademarks of Apple Inc.
