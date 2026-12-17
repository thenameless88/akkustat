<p align="center"><img src="icon/icon-1024.png" width="128" alt="AkkuStat icon"></p>

# AkkuStat

A tiny macOS menu bar app that keeps statistics on your MacBook's battery, to find out whether it really drains faster than it should.

The menu bar shows only the current power draw in watts. Click it to open the panel:

- **Discharge curve**: battery % over time, with screen brightness in the background and charging periods in blue
- **Power draw curve**: system power in watts, with brightness on the right axis
- **Average runtime on a full charge**, drain in %/hour while in use, average power draw and brightness
- **Drain while asleep**, measured separately, so lid-closed drain shows up
- **Time remaining**: the macOS estimate, plus one at the current draw and one at your average use
- **Recent discharges**: each unplugged session with its charge range, awake time, average W and brightness
- **What's using power now?**: top processes by energy impact
- Battery health (capacity vs. design) and cycle count
- CSV export, launch at login, and an **English / Magyar** language switch at the bottom (English by default)

<p align="center"><img src="docs/screenshot-en.png" width="480" alt="AkkuStat panel"></p>
<p align="center"><sub>Sample data. <a href="docs/screenshot-hu.png">Hungarian UI</a></sub></p>

## Install

1. Download `AkkuStat.dmg` from the [latest release](https://github.com/thenameless88/akkustat/releases/latest).
2. Open it and drag **AkkuStat** to **Applications**.
3. Start it. The app is not notarized, so macOS blocks it the first time: open
   **System Settings → Privacy & Security** and click **Open Anyway**. You can also run
   `xattr -dr com.apple.quarantine /Applications/AkkuStat.app` in Terminal.

On first launch AkkuStat turns on **Launch at login**. Untick it at the bottom of the panel if you don't want that.

Requires macOS 14 or later. Built and tested on an Apple Silicon MacBook Pro (M5 Pro).

## How it works

- One sample every 30 seconds, plus one at sleep, wake and when the charger is plugged in or out.
- Power is read from `AppleSmartBattery` in IOKit (`PowerTelemetryData.SystemLoad`, or voltage × current
  as a fallback). Brightness comes from the private `DisplayServices` framework on the built-in display.
- A gap of more than 3 minutes between samples on battery counts as sleep, so awake and asleep drain are
  kept apart. Time when the app wasn't running also falls into this gap.
- Data stays on your Mac, in `~/Library/Application Support/AkkuStat/samples.jsonl` (30 days kept).
  The app has no network access and sends nothing anywhere.

## Build from source

Needs the Xcode Command Line Tools (Swift 5.10 or later). Xcode itself is not required.

```bash
./build.sh install   # build, sign ad hoc, copy to /Applications and start
./build.sh dmg       # build dist/AkkuStat.dmg
icon/make-icns.sh    # redraw the icon from icon/make-icon.swift
```

## License

MIT
