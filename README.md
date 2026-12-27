<h1><picture><source media="(prefers-color-scheme: dark)" srcset="docs/icon_dark.png?v=3" /><source media="(prefers-color-scheme: light)" srcset="docs/icon.png?v=3" /><img src="docs/icon.png?v=3" alt="Chalk icon" width="40" valign="middle" /></picture> &nbsp;Chalk</h1>

A local-first running and strength tracker for iPhone and Apple Watch, written in Swift with no backend server. All import, analytics, and training-load logic lives in a UI-free core package (`ChalkCore`).

![Chalk overview](docs/hero.png)

[Watch the walkthrough video (1080p)](https://github.com/zorral0/chalk/releases/tag/v1.0), recorded from the live iOS app.

| Run Map & Splits | Training Load & Fitness | Strength Floor & PRs | Muscle Tracking |
| :---: | :---: | :---: | :---: |
| ![Run map and splits](docs/01_run_map.png) | ![Training load and fitness](docs/02_training_load.png) | ![Strength floor and PRs](docs/03_gym_lifting.png) | ![Muscle recovery map](docs/04_muscle_map.png) |

### Apple Watch companion

![Chalk Apple Watch companion](docs/05_watch_companion.png)

## How it works

**Streaming imports.** `Zip.swift` is a `pread`-backed Zip64 reader/writer with path-traversal and symlink checks, CRC/size validation, and streaming zlib decompression. `AppleExport.swift` scans multi-hundred-MB Apple Health XML exports line by line using `memchr`/`memcmp`/`memmem` so the whole file never sits in iOS memory. `FIT.swift` decodes binary FIT files directly, handling dynamic definition messages, compressed timestamps, CRC-16 checks, multi-session splits, and strength set categories.

**Running and strength models.** `ChalkCore` implements Minetti (2002) grade-adjusted pace with barometric trust scaling, Banister TRIMP and Foster (2001) session-RPE, CTL/ATL/TSB training load, Daniels-Gilbert (1979) VO2 and race predictions, and Brzycki/Epley rep projections. `Beat.trusted` filters early-run cadence-lock heart-rate spikes, `Track.swift` drops >35 m accuracy noise and >12.5 m/s jumps while bridging tunnel gaps, and `Stretch`/`Follower` interpolate live segment gates the same way on Watch and iPhone.

**Watch sync and reliability.** `PhoneLink` and `WatchInbox` send LZFSE-compressed property lists over WatchConnectivity with persistent retry, ID deduplication (up to 1,000 IDs), and local merging. On watchOS, moving `CLLocationManager` and `CMPedometer` authorization checks off `@MainActor` onto a background queue (`Aside.swift`) stopped 10-second watchdog kills after Watch reboots.

**macOS drawing harnesses.** `tools/draw-watch` and `tools/draw-moves` reuse 19 watch and shared Swift files to render watch screens and the 188 procedural exercise drawings directly on macOS without booting the watchOS simulator.

## Project structure

```
Sources/ChalkCore/  # UI-free core: Zip64/XML/FIT import, Track, Hill, Load, Trend, Race, Gym, Planner
App/                # iPhone SwiftUI views, MapCanvas heatmap & 3D flyover, GymFloor
iOS/
├── Watch/          # Standalone Apple Watch app (watchOS 11+)
├── Shared/         # Shared models and LZFSE WatchConnectivity protocol
└── Widgets/        # Live Activities
Tests/
└── ChalkCoreTests/ # 213 Swift Testing tests across 35 suites
tools/              # draw-watch, draw-moves, build/install helpers
```

## Running tests

```bash
./test.sh
```

`./test.sh` runs the `ChalkCore` test suite on macOS (213 tests across 35 suites, verified with Xcode's Swift 6 toolchain).

To render the watchOS screens and exercise illustrations without the simulator:

```bash
tools/draw-watch.sh ./out 46 all
tools/draw-moves.sh ./out icons
```

## Known limitations

- No cloud account, server sync, or social feed; everything stays on-device and in local Watch transfers.
- Third-party FIT files vary across watch vendors, and only tested dialects are covered by fixtures.
- Live HealthKit workouts on the Watch companion require watchOS hardware or the watchOS simulator.

## Privacy

Personal Apple Health exports, GPX tracks, and local workout logs are excluded from this repository. Personal project with no affiliation to any commercial fitness app.
