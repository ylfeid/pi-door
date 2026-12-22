# Pi-door

A tiny macOS menu bar app for your Pi-hole.

<img src="docs/menu.png" width="300" alt="Pi-door menu: status with on/off switch, query stats, CPU, memory and temperature">

- Total queries, queries blocked, percentage blocked, domains on blocklists
- The Pi-hole device's CPU usage, memory usage and temperature (v6)
- The Pi-hole server's Tailscale IP address (v6)
- One or more Pi-holes (Pi-hole v6, and v5's legacy API)
- Passwords stay in your keychain. v6 logs in once and reuses the session, and logs out on quit

Not affiliated with the Pi-hole project. Inspired by [Phi](https://github.com/ziyagenc/phi) for GNOME.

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
| `Sources/PiDoor/SettingsView.swift` | Settings UI (SwiftUI) |
| `Sources/PiDoor/Keychain.swift` | Password storage |
| `tools/make-icon.swift` | Renders the app icon |
| `Resources/pihole-logo.svg` | Pi-hole's black-and-white logo, from the Pi-hole web interface |
