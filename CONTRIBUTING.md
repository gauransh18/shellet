# Contributing to Shellet

Thanks for helping. This page covers how to get set up, what a good change looks like,
and the one-time agreement every pull request needs.

## Before you start

- **Small fixes:** open a pull request directly.
- **Anything bigger** (a new feature, a new screen, a change to how something behaves):
  open an issue first, so we agree on the approach before you spend time on it.
- **Looking for something to do?** Issues labelled
  [`good first issue`](../../labels/good%20first%20issue) are a good start.

## Setup

See [Build it](README.md#build-it) in the README. In short: install XcodeGen, copy
`Config/Local.example.xcconfig` to `Config/Local.xcconfig` with your own team and bundle
ID, run `xcodegen generate` and open `Racklight.xcodeproj`.

`Racklight.xcodeproj` is generated from `project.yml` and isn't checked in. Change
`project.yml`, not the project file, and run `xcodegen generate` again after adding files.

## Testing against a Mac

- Turn on **Screen Sharing** and **Remote Login** on a Mac you own.
- Use a separate test user account on that Mac if you can.
- Never commit credentials. For local test settings, use `spike.local.env`, which is
  gitignored.
- Don't put screenshots of a real desktop, with real files, mail or messages on it, in
  issues or pull requests.
- Check connection speed in a Release build; Debug is far slower (see the README).

## Debug launch arguments

Set these under Product → Scheme → Edit Scheme → Run → Arguments, or pass them to
`xcrun simctl launch`:

| Argument | What it does |
| --- | --- |
| `-rlDemo YES` | Made-up computers, no network discovery. Use for screenshots. |
| `-rlSkipSplash YES` | No splash on launch. |
| `-rlStore YES` | Behave like the App Store build: Pro features locked. |
| `-rlMockStore YES` | With `-rlStore`: made-up prices and a pretend purchase, for testing the paywall outside Xcode. |
| `-rlMockMac YES` | Canned Mac controls, no SSH. |
| `-rlMockTerminal YES` | A pretend shell in the terminal, no SSH. |

Running from Xcode uses `StoreKit/Products.storekit`, so with `-rlStore YES` real StoreKit
purchases work locally without App Store Connect.

## How the app is put together

- **SwiftUI, iOS 17+,** with `@Observable` models.
- **Skins:** every screen people see exists in six looks (`Racklight/Skins`). A change to
  a shared screen, such as the machine list, an empty state or an error banner, usually
  needs to be made in each skin. Check all six.
- **Motion:** use the shared timings in `Racklight/App/Feel.swift` rather than new
  durations, and respect Reduce Motion.
- **Names:** everything people see says "Shellet". Internal names (target, folders,
  bundle ID, Keychain service, settings keys) stay "Racklight"; changing them would wipe
  users' saved Macs and passwords.

## Writing

- Plain words, short sentences, no exclamation marks in the interface.
- Say what happened and what to do next: "Couldn't reach the Mac. Check it's awake and on
  the same network."
- Make Shellet its own thing. Don't copy another remote-desktop app's screens, wording or
  icons.

## Pull requests

- One change per pull request, with a short description of what it does and why.
- Include a screenshot or short recording for anything visible, in at least one light and
  one dark skin.
- Build in Release and try it on a real device if the change touches the remote screen,
  input or connection code.
- Keep unrelated formatting changes out of the diff.

## The contributor licence agreement

Before your first pull request is merged, you'll be asked to sign the [CLA](CLA.md) by
leaving a comment on the pull request. It's one time only.

The CLA lets Shellet ship your contribution in the App Store version, which the GPL alone
may not allow, and that version is what pays for the project. You keep the copyright to
your work, and your contribution stays available to everyone under the GPL.

## Conduct

Be kind and assume good intent. Harassment or personal attacks in issues, pull requests or
discussions get removed, and repeat offenders get blocked.
