<p align="center">
  <img src="website/assets/banner.svg" width="880" alt="BareMac — the Mac cleaner that shows its work">
</p>

<p align="center">
  <img src="website/assets/icon.png" width="96" height="96" alt="BareMac icon">
</p>

<h1 align="center">BareMac</h1>

<p align="center">
  <b>The Mac cleaner that shows its work.</b><br>
  Free and open source · macOS 14 or later · Apple silicon and Intel
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/version-2.1.0-2f6fdb" alt="Version 2.1.0">
  <img src="https://img.shields.io/badge/network-zero-2ea44f" alt="Zero network activity">
</p>

<p align="center">
  <img src="website/assets/screens/overview.webp" width="880" alt="BareMac Smart Scan: what can be cleaned, protection, speed, apps and free space on one screen">
</p>

BareMac shows you exactly what is taking space on your Mac, explains every item in
plain language, and lets you clean it safely. Every byte is measured, every path is
shown, and everything it moves can be put back.

## What's new

The current version is **2.1.0**, with a new design, Smart Scan, Protection, Memory,
Maintenance and a menu bar panel. Follow [Install](#install) to get it.

**December 2026 — accessibility and transparency pass** (30+ merged pull requests):

- **Full names and full paths everywhere.** Rows in Trash, Duplicates, the
  Uninstaller, Large & Old Files, Space Map and Startup Items now reveal the complete
  name and original path instead of a truncated label.
- **VoiceOver support.** Scanning progress and sizes are announced properly,
  including speaking incomplete sizes as a floor ("at least…") while a scan runs.
- **Reduce Motion respected.** The Space Map treemap calms its animation when macOS
  asks it to.
- **Security policy published.** [SECURITY.md](SECURITY.md) explains what counts as a
  safety bug in BareMac and how to report it privately.
- **Documentation pass.** The app shell, the ActionLog, the formatters and the scan
  lifecycle are now documented in the code where they live.

## The safety contract

BareMac is built on promises, and each one is enforced in code and proven by tests.

1. **Trash only.** BareMac never permanently deletes anything, and it never empties the Trash.
2. **Zero network.** No analytics, no update checks, no license checks. The only connection is the network check, which runs only when you press it.
3. **No privileges.** No helper tool, no `sudo`, nothing outside your own files.
4. **Measured bytes only.** Every size comes from measuring the files. No estimates, no "junk found" theater.
5. **Preview before action.** Nothing moves until you see the exact list and confirm. Every action is logged and can be restored.
6. **Allowlist discipline.** BareMac only touches well-known, safe locations. Anything uncertain is shown as information only.
7. **Honesty.** No "RAM booster", no fake optimization. If something cannot be done safely and truthfully, it is not in BareMac.

**Advanced mode** (off by default, in Settings) is the one deliberate exception. It
unlocks maintenance tasks that need your administrator password (flush DNS, rebuild
Spotlight, thin local Time Machine snapshots, repair home permissions, purge) and
Empty the Trash. Each shows its exact command first; macOS asks for the password for
that one run through its own prompt, and nothing stays installed. The source tests
allow administrator rights in exactly one file, `AdminRunner.swift`.

The details live in [How BareMac stays safe](docs/safety.md): each promise, the code
that keeps it, and the tests that prove it.

## Why BareMac

Most cleaners ask you to trust them. BareMac is built so you don't have to:

- **You see the exact list before anything moves** — every item, its real path, and
  its measured size. The button says exactly what will happen: "Move 1.24 GB to Trash".
- **Nothing is ever deleted.** Everything goes to the Trash, every move is written to
  an action log, and History has a Put Back for each one.
- **It does not phone home.** The app makes no connections on its own, and a test fails
  the build if any other networking code appears.
- **The claims are checkable.** The safety contract is not marketing copy: it maps to
  specific code and specific tests you can read in this repository.

## What it does

| Module | What you get |
|--------|--------------|
| **Smart Scan** | One look at the whole Mac: cleanup, protection, speed, apps and free space. Tick what you want, then Run. It always shows you the list before anything moves. |
| **Storage** | Total, used, free and purgeable space, measured live. |
| **System Junk** | Caches, logs and damaged settings in your Library; device backups you pick; unused app languages, shown and never removed. |
| **Developer & AI** | Xcode build data, device support files, simulator caches, npm, pnpm, Yarn, Bun, uv, Composer, Gradle, Maven, NuGet, Cargo, Go and pub caches, web caches of Chromium-based apps, and Ollama, Hugging Face, LM Studio, PyTorch and Whisper models (never pre-selected). |
| **App Leftovers** | Files left behind by apps you already removed, matched by app ID and shown with the app's name. |
| **Installers** | Disk images and packages in Downloads, Desktop and Documents. Never pre-selected. |
| **Uninstaller** | Pick an app, or drop one on the window, and see the app plus every file it made, then move them all to the Trash together. Unused means there's evidence: apps that work in the background, like Safari extensions, never count. |
| **Large & Old Files** | Your biggest files with last-opened dates, kinds and Quick Look. |
| **Duplicates** | Byte-identical files, found by size, then partial hash, then full SHA-256. The newest copy always stays. |
| **Trash** | What is in your Trash and how much it holds. View only. |
| **Protection** | Every background item checked for who signed it and for the signs malware and adware leave; which apps can use your camera, microphone, screen and files. |
| **Memory** | Memory pressure, a breakdown, swap, a ten-minute chart and the heaviest apps with Quit. No fake "free RAM" button. |
| **Maintenance** | Explained tasks with their exact commands and a log of every run, from flushing the DNS cache to restarting the Dock. |
| **Startup Items** | Background items in plain words, with on and off switches for your own via `launchctl`. |
| **Space Map** | A treemap of your biggest folders, so you can see where space goes. |
| **History** | Every action BareMac took, each one with Put Back. |
| **Menu bar** | Live storage, memory, processor, battery and network tiles, sampled only while the panel is open. You can also show the numbers themselves in the menu bar. |

## Screenshots

Taken with made-up example files.

<table>
  <tr>
    <td><img src="website/assets/screens/systemJunk.webp" alt="System Junk: caches, logs and damaged settings, each one measured"></td>
    <td><img src="website/assets/screens/spaceMap.webp" alt="Space Map: a treemap of the biggest folders on the disk"></td>
  </tr>
  <tr>
    <td><img src="website/assets/screens/uninstaller.webp" alt="Uninstaller: an app together with every file it made, ready to move to the Trash"></td>
    <td><img src="website/assets/screens/duplicates.webp" alt="Duplicates: byte-identical files grouped together, with the newest copy kept"></td>
  </tr>
  <tr>
    <td><img src="website/assets/screens/largeFiles.webp" alt="Large and Old Files: the biggest files with last-opened dates and kinds"></td>
    <td><img src="website/assets/screens/leftovers.webp" alt="App Leftovers: files left behind by removed apps, matched by app ID and shown with the app's name"></td>
  </tr>
  <tr>
    <td><img src="website/assets/screens/trash.webp" alt="Trash: what is in the Trash and how much it holds, view only"></td>
    <td><img src="website/assets/screens/startupItems.webp" alt="Startup Items: background items explained in plain words, with on and off switches"></td>
  </tr>
  <tr>
    <td><img src="website/assets/screens/history.webp" alt="History: every action BareMac took, each one with Put Back"></td>
    <td><img src="website/assets/screens/cleanup.webp" alt="Cleanup: junk, developer files, leftovers, installers and the Trash, each with its size"></td>
  </tr>
</table>

## Install

There are no prebuilt downloads yet. These steps build and install the latest version,
**2.1.0**. It takes a few minutes and needs Xcode 26 or later:

```bash
git clone https://github.com/iamirrf/BareMac.git
cd BareMac
git pull                      # updates the folder if you already had one
Scripts/build-app.sh --adhoc  # builds dist/BareMac.app, ad-hoc signed
open dist                     # shows BareMac.app in Finder
```

Quit BareMac if it is open, then drag `BareMac.app` into your Applications folder and
replace the older copy.

## Build from source

Requirements: Xcode 26 or later (Swift 6.2+). The app runs on macOS 14 and later, on
Apple silicon and Intel. Liquid Glass appears on macOS 26 and later.

```bash
git clone https://github.com/iamirrf/BareMac.git
cd BareMac
swift test                    # every scanner, engine and safety test
Scripts/build-app.sh --adhoc  # builds dist/BareMac.app, ad-hoc signed
open dist/BareMac.app
```

Add `--universal` to the build script for a combined Apple silicon and Intel build.
You can also open `Package.swift` in Xcode and run the `BareMac` scheme.

## Roadmap

- **First tagged release** — a signed, notarized DMG on GitHub Releases, with the
  release pipeline scripts checked in alongside `build-app.sh`.
- **Homebrew** — a tap and cask, so installing is one `brew install --cask` command.
- **The website** — `website/` currently holds the icon and screenshots; the pages
  themselves are still to come.
- **Open issues** — test coverage for the Links helpers
  ([#76](https://github.com/iamirrf/BareMac/issues/76)) and fuller documentation of
  the scan state ([#75](https://github.com/iamirrf/BareMac/issues/75)).

## Documentation

- [How BareMac stays safe](docs/safety.md): the contract, the code that keeps it, the tests that prove it
- [Architecture](docs/architecture.md): how the core engine and the app fit together
- [Security policy](SECURITY.md): what counts as a safety bug and how to report it

## Contributing

Issues and pull requests are welcome. If you are planning a bigger change, open an
issue first so we can talk through the approach. Anything that touches files has to
keep the safety contract above, and the tests have to prove it.

## Acknowledgements

The optional menu bar numbers follow the look of [Stats](https://github.com/exelban/stats)
(MIT). [Mole](https://github.com/tw93/Mole), [Pearcleaner](https://github.com/alienator88/Pearcleaner)
and [PureMac](https://github.com/momenbasel/PureMac) gave ideas for what to look for; no code
was taken from them.

Everything you see and hear is BareMac's own: the 3D objects and the icon are rendered by
`Scripts/icons3d/render.swift` and `Scripts/make-icon.py`, and the sounds are synthesised by
`Scripts/make-sounds.py`.

## License

BareMac is free and open source, released under the [MIT License](LICENSE).

Copyright (c) 2026 Amirhossein Aref
