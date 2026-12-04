# Draft issues for launch

Ten issues to open once the repository is public, so newcomers have somewhere to start.
Each has a title, labels and a body ready to paste. Delete this file after they're open.

---

### 1. Add an Acknowledgements screen

Labels: `good first issue`, `enhancement`

The App Store build includes open-source packages whose licences ask for credit in the
app. Add an Acknowledgements screen, reached from Settings, that lists each package from
`THIRD_PARTY_NOTICES.md` with its licence text. One shared screen is fine; it should pick
up the current skin's colours and fonts.

### 2. Add a String Catalog so Hither can be translated

Labels: `good first issue`, `localization`

Hither has no `Localizable.xcstrings` yet. Add one to the app target (through
`project.yml`), build once so Xcode extracts the existing `Text` strings, and check
nothing shows as a raw key. No translations needed in this issue.

### 3. Add a unit test target

Labels: `good first issue`, `testing`

There are no tests yet. Add a test target in `project.yml` and a first test that saves
and loads a `Machine` through `MachineStore`, including the optional away address. Keep
it free of network and Keychain access.

### 4. Check every look with Reduce Motion on

Labels: `good first issue`, `accessibility`

With Settings → Accessibility → Motion → Reduce Motion on, go through the splash, the
machine list, the connecting card and the tutorial in all six looks. Nothing should
slide, bounce or wave; fades are fine. List what still moves, or fix it using the
`reduceMotion` checks already in `Feel.swift` and `Mascot.swift`.

### 5. VoiceOver pass on the Paper look

Labels: `good first issue`, `accessibility`

Turn on VoiceOver and use the Paper look end to end: add a Mac, connect, use the
dashboard. Note every control that's unlabelled, read twice, or read in the wrong order,
and fix the labels in `Racklight/Skins/Paper`.

### 6. Largest text size on the machine list

Labels: `good first issue`, `accessibility`

At the largest Dynamic Type size (including the accessibility sizes), check the machine
list in each look. Fix anything that's cut off or overlapping.

### 7. Try Hither with a Windows VNC server

Labels: `good first issue`, `help wanted`, `testing`

Install TightVNC or UltraVNC on a Windows PC, add the PC in Hither by its IP address,
and connect. Report what works (screen, pointer, typing, scrolling) and what doesn't,
with your Windows and server versions. The dashboard is Mac-only, so ignore that part.

### 8. Make the iPad layout work in Split View

Labels: `good first issue`, `iPad`

Open Hither in Split View and Slide Over at each width on an iPad. Fix layouts that
break at narrow widths, starting with the machine list and the dashboard.

### 9. Connecting card stays up when the Mac's address can't be reached

Labels: `bug`, `help wanted`

Connecting to an address that can't be routed (for example `10.255.255.1`) was seen
still showing "connecting" after 28 seconds, although the connect timeout in
`VNCSession.swift` is 20 seconds with a 3-second fallback. Reproduce it in a Release
build and find why the timeout message doesn't appear.

### 10. Screenshots for the README

Labels: `good first issue`, `documentation`

Add three screenshots to the README: the machine list, a connected Mac's screen, and the
dashboard, each in a different look. Use a clean demo desktop, with no personal files,
mail or messages visible. Save them in `docs/images/`.
