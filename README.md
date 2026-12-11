# MiniStats

Minimal Mac stats in the menu bar: **CPU, RAM, disk and network**. A single Swift file, no dependencies.

```
 CPU    RAM    SSD    ↑ 3.5K
 8%     16G    384G   ↓ 10K
```

<p align="center"><img src="docs/screenshot.png" alt="MiniStats detail panel" width="280"></p>

Click it to open a detail panel:

- **CPU**: usage, ~80 s history and user / system split.
- **Memory**: used / total, with breakdown (apps, wired, compressed).
- **Disk**: used / total and free space.
- **Network**: download and upload speed with history, plus total transferred this session.
- Uptime, a shortcut to Activity Monitor and a quit button.

Adapts to light/dark mode, has no Dock icon and uses very little CPU (~3 % of one core).

## Languages

The UI follows your Mac's language: **Spanish** if it's set to Spanish, **English** otherwise (default).

To force a language for MiniStats only:

```bash
defaults write local.ministats AppleLanguages '("es")'   # or '("en")'
```

To go back to the system language:

```bash
defaults delete local.ministats AppleLanguages
```

Restart the app after changing it.

## Requirements

- A recent macOS (Apple Silicon or Intel)
- Xcode Command Line Tools (`xcode-select --install`)

## Build and install

```bash
./build.sh
cp -R MiniStats.app /Applications/
open /Applications/MiniStats.app
```

To launch it at login: **System Settings → General → Login Items**.

## Customize

Everything lives in [`MiniStats.swift`](MiniStats.swift):

- `L10n`: UI strings in English and Spanish.
- `Renderer`: font sizes and spacing in the menu bar.
- `DetailView`: layout of the detail panel.
- `AppDelegate`: refresh interval (2 s) and panel position.

Run `./build.sh` again after any change.
