<p align="center"><img src="Resources/AppIcon.png" width="128" alt="Macable app icon"></p>

# Macable

A macOS menu-bar app that tells you what every USB-C cable, charger and device plugged into your Mac can do, and why it might not be living up to it.

Macable reads the IORegistry: the Apple silicon USB-C port controllers (`AppleHPMInterface`), the `IOPortTransportState*` services, the USB Power Delivery identities (`SOP`, `SOP'`, `SOP''`), the power sources, the USB device tree and the battery and charger. It decodes the raw USB-PD VDOs itself.

<p align="center">
  <img src="docs/screenshots/menu.png" width="380" alt="Menu-bar panel showing each port, what's connected, link speed, cable rating and charging">
</p>

## Download

**[Download Macable 1.0.0](https://github.com/tushar10sh/macable/releases/download/v1.0.0/Macable-1.0.0.zip)**: universal app for Apple silicon and Intel, macOS 14 or later. You can also get the [command-line tool](https://github.com/tushar10sh/macable/releases/download/v1.0.0/macable-cli-1.0.0.zip) and the [checksums](https://github.com/tushar10sh/macable/releases/download/v1.0.0/SHA256SUMS.txt). All releases are on the [releases page](https://github.com/tushar10sh/macable/releases/latest).

Unzip the app and move it to `/Applications`. It is ad-hoc signed but not notarized, so macOS blocks the first launch. To open it, right-click it and choose **Open**, or run:

```sh
xattr -dr com.apple.quarantine /Applications/Macable.app
```

## Screenshots

**Overview**: every port at a glance, with the active link, cable rating and charging status.

![Overview](docs/screenshots/overview.png)

**Port detail**: weakest-link view (Mac → cable → device → negotiated link), connection state and the decoded cable e-marker.

![USB-C port detail](docs/screenshots/port.png)

**Power & Battery**: adapter power levels, live power flow and battery health.

![Power and battery](docs/screenshots/power.png)

**Diagnostics**

![Diagnostics](docs/screenshots/diagnostics.png)

Screenshots are produced by the app itself: `Macable --snapshot docs/screenshots`.

## Features

**Per port (USB-C and MagSafe)**
- What's connected and which transports are active: USB 2, USB 3 (Gen 1/2), Thunderbolt/USB4, DisplayPort alt mode
- **Cable e-marker decoding**: passive/active/optical, USB data rating (USB 2 → USB4 Gen 4), 3 A / 5 A current, 20 V–50 V (EPR, 240 W), approximate length from latency, VCONN, SBU, re-timer/re-driver, lanes, vendor/product/XID, raw VDOs
- **Connected device's PD identity**: product type (hub, peripheral, alternate-mode adapter, power brick…), host/device capability, alt modes, UFP/DFP/AMA VDOs
- **Weakest-link view**: Mac → cable → device → negotiated link, for both data and power
- Power contracts (PDOs) with the active one highlighted
- Plug orientation, USB role, accessory-security status, plug-event and over-current counters, liquid detection, port controller firmware
- Thunderbolt/USB4 link speed and attached Thunderbolt devices
- Raw IORegistry properties for everything above

**System**
- Adapter details: name, wattage, advertised PDOs, the selected one
- Live power flow (power in, system load, battery charge/discharge, adapter loss) with a chart
- Battery: charge, health, cycles, temperature, cell voltages, charger target, not-charging and slow-charging reasons
- Full USB device tree with negotiated speeds, power allocation and port mapping

**Diagnostics** (rule engine in `Sources/MacableCore/Diagnostics.swift`)
- USB 3 device running at USB 2 speed (charge-only or USB 2 cable, hub or adapter)
- Cable slower than the device it's connected to; cable capability vs. a Thunderbolt/USB4 port
- Unmarked cable (≤ 3 A / 60 W, probably USB 2.0 data)
- Charging limited by a 3 A cable; not using the charger's highest power level; low-wattage charger
- Battery draining while plugged in; system load exceeding incoming power; charging paused or slowed; thermal limiting; poor battery health; cell imbalance
- DisplayPort with no link, sharing lanes with USB (2 of 4 lanes), or hot-plug asserted with no display link
- Thunderbolt link below 40 Gb/s
- Accessory waiting for approval or denied; transport driver not ready
- Over-current shutdowns, liquid in the port, unstable connections (repeated reconnects)

**Also included**
- Live updates through IOKit notifications (no polling needed to see plug and unplug)
- Event log of connects, link changes, power contracts and device arrivals
- Optional notifications when a new problem appears
- Copy or export the report as text or JSON (serial numbers masked by default), plus a raw IORegistry export
- Launch at login

## Build

Needs macOS 14+ and Swift 5.10+ (Command Line Tools are enough; Xcode isn't needed).

```sh
./scripts/build-app.sh          # → build/Macable.app and build/macable (CLI)
open build/Macable.app
./scripts/test.sh               # unit tests (PD decoding + diagnostics rules)
swift scripts/make-icon.swift   # regenerate Resources/AppIcon.icns (drawn in code)
```

To use it as a regular app, copy `build/Macable.app` to `/Applications`. The bundle is ad-hoc signed.

### CLI

```sh
build/macable                 # human-readable report with diagnostics
build/macable --json          # machine-readable
build/macable --watch         # live event stream as you plug things in
build/macable --raw           # raw IORegistry dump of all relevant services
build/macable --no-tb         # skip the slower Thunderbolt query
build/macable --show-serials  # don't mask serial numbers
```

### App launch flags (for development)

```sh
build/Macable.app/Contents/MacOS/Macable --window diagnostics   # open straight to a section (power, usb, events, raw, port:2-1)
build/Macable.app/Contents/MacOS/Macable --snapshot /tmp/shots  # render each screen to PNG and exit
```

## Layout

```
Sources/MacableCore/   IORegistry access, scanner, USB-PD VDO decoder, diagnostics, events, reports, watcher
Sources/Macable/       SwiftUI menu-bar app (MenuBarExtra + main window + settings)
Sources/macable-cli/   Command-line front end
Tests/                 swift-testing unit tests
```

## Resource usage

Macable polls only while its window or menu-bar panel is open. The rest of the time it waits for IOKit notifications (plug and unplug, link changes, power-source and battery changes) and uses no CPU.

Measured idle in the menu bar, with no windows open, on a MacBook Air (Apple silicon, macOS 26.7). Each app was sampled for 2 minutes with `top` (25 samples, 5 s apart, after warm-up); memory is from `footprint`:

| | Macable 1.0.0 | WhatCable 1.5.1 |
|---|---|---|
| Average CPU | 0.04% | 0.05% |
| Peak CPU | 0.3% | 0.4% |
| Memory (footprint) | 15 MB | 16 MB |
| Idle wakeups per sample | ~11 | ~23 |
| Energy impact (`top` power) | 0.04 | 0.06 |
| App size on disk | 3.5 MB | 83 MB (universal binary) |

These are rough figures from a single run on one machine. WhatCable's idle wakeups ranged from ~11 to ~23 across runs. While Macable's window or panel is open, it refreshes power and battery readings every 3 s (adjustable in Settings), so it uses more then.

## Limitations

- Per-port data (transports, e-markers, PD identities) comes from Apple silicon port controllers. On Intel Macs, Macable shows only USB devices, power and battery.
- A cable's e-marker is only visible while both ends are connected and the Mac is sourcing VCONN. Cables without e-markers (including all USB-C to A cables) can't report their ratings.
- Thunderbolt link speed comes from `system_profiler`, which runs in the background only when a Thunderbolt link changes.
- Reason codes for not charging or slow charging are reported as raw values, because Apple doesn't document them.
