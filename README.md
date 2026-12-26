# Pi-door

A tiny macOS menu bar app for your Pi-hole.

<img src="docs/menu.png" width="500" alt="Pi-door in the menu bar with its menu open: status with on/off switch, query stats, CPU, memory and temperature, and the Disable blocking choices">

- Total queries, queries blocked, percentage blocked, domains on blocklists
- The Pi-hole device's CPU usage, memory usage and temperature (v6)
- Disable blocking for 5, 15 or 30 minutes, 1 hour, or a custom time
- One or more Pi-holes (Pi-hole v6, and v5's legacy API)
- Passwords stay in your keychain. v6 logs in once and reuses the session, and logs out on quit

Not affiliated with the Pi-hole project. Inspired by [Phi](https://github.com/ziyagenc/phi) for GNOME.

## Install

Requires macOS 14 or later, on Apple silicon or Intel.

1. Download the latest version from [Releases](https://github.com/ylfeid/pi-door/releases/latest), unzip it and move **Pi-door** to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time. Go to
   **System Settings → Privacy & Security** and click **Open Anyway**.
3. Add your Pi-hole's address and password in the Settings window, and allow local network access if macOS asks.

## Build

Requires macOS 14+ and Xcode (or the Swift toolchain).

```bash
./build.sh            # builds build/Pi-door.app
./build.sh --install  # also copies it to /Applications and opens it
./build.sh --release  # universal build, zipped for a GitHub release
```

The build is signed with your Apple Development identity if you have one (so the keychain
keeps trusting it across rebuilds), otherwise ad hoc. Override with `SIGN_IDENTITY=...`.

## Use

On first launch the Settings window opens. Add your Pi-hole's address (e.g. `http://pi.hole`
or `192.168.1.2`) and your web interface password. If you use 2FA, create an app password in the
Pi-hole admin page under Settings → Web interface / API. To get back to Settings later, use the
menu's **Settings…** item or just open Pi-door again from Finder/Spotlight.

## Resource usage

Idle almost all the time. Sends one small status request per Pi-hole per minute (you can
change the interval), fetches stats only when you open the menu (two extra requests), stops checking while the Mac
sleeps, and builds the Settings window only while it's open. Uses around 25MB of memory.

## Tests

```bash
tests/run.sh
```

Runs the API client and the menu against local mock Pi-holes.

## Layout

| File | What |
| --- | --- |
| `Sources/PiDoor/PiholeClient.swift` | Pi-hole v6 / v5 API |
| `Sources/PiDoor/AppModel.swift` | Settings, polling, status |
| `Sources/PiDoor/AppDelegate.swift` | Menu bar item, menu, Settings window |
| `Sources/PiDoor/MenuViews.swift` | Menu bar icon, status row with switch, menu rows |
| `Sources/PiDoor/PausePrompt.swift` | Custom pause time dialog |
| `Sources/PiDoor/SettingsView.swift` | Settings UI (SwiftUI) |
| `Sources/PiDoor/Keychain.swift` | Password storage |
| `Resources/AppIcon.icon` | App icon layers; opens in Icon Composer |
| `tools/make-icon.sh` | Redraws and compiles the app icon |
| `Resources/pihole-logo.svg` | Pi-hole's logo, shown in the menu bar (see License) |

## License

Copyright © 2026 Kron Kastrati. Pi-door is free software under the [GNU General Public License v3.0](LICENSE).

This license does not apply to `Resources/pihole-logo.svg`, which is © Pi-hole, LLC and licensed under the
[EUPL](Resources/pihole-logo-LICENSE.txt). It is an unmodified copy of `img/logo-bw.svg` from the
[Pi-hole web interface](https://github.com/pi-hole/web), used solely to indicate Pi-hole's status.

Pi-hole® and the Pi-hole logo are trademarks of Pi-hole, LLC.
