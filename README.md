<p align="left">
  <img src="docs/icon.png" alt="Chalk App Icon" width="52" align="left" style="margin-right:12px;">
</p>

# Chalk

**Zero-server, local-first native iOS, watchOS, and macOS-testable Swift running & strength-training tracker** backed by a pure UI-free core (`ChalkCore`) and published sports-science models.

![Swift 6](https://img.shields.io/badge/Swift-6.0-orange?logo=swift&logoColor=white)
![Platforms](https://img.shields.io/badge/Platforms-iOS%2018%2B%20%7C%20watchOS%2011%2B%20%7C%20macOS%2015%2B-6B46C1)
![Tests](https://img.shields.io/badge/Swift%20Testing-213%20tests-34C759)
![Codebase](https://img.shields.io/badge/Swift-24.8K%20LOC-0A84FF)

### Full 1080p Walkthrough Video

https://github.com/zorral0/chalk/releases/download/v1.0/Chalk_Demo.mp4

*(Direct download: [Chalk_Demo.mp4 · 1080p](https://github.com/zorral0/chalk/releases/tag/v1.0) — rendered natively from Chalk's real SwiftUI watchOS & vector drawing targets.)*

---

## Real Native SwiftUI Renders (watchOS & 188 Procedural Exercises)

### Configurable Live Run Metrics & Real-Time Analytics
![Chalk watchOS Live Metrics](docs/01_watch_metrics.png)
![Chalk watchOS Analytics Pages](docs/02_watch_analytics.png)

### Strength Training (Drops, RIR, Rest Timers) & Standalone Watch App
![Chalk watchOS Strength Tracking](docs/03_watch_strength.png)
![Chalk Standalone watchOS Lists](docs/04_watch_standalone.png)

### 188 Built-In Procedural Exercise Illustrations (Generated in Pure Swift)
![Chalk 188 Procedural Exercises](docs/05_188_exercises.png)

---

## Key Engineering Highlights

### 1. Zero-Copy Streaming Import Engine (Zip64, XML, FIT, gzip)
- **`Zip.swift`**: Custom `pread`-backed Zip64 reader/writer with path-traversal/symlink sanitization, CRC/size enforcement, and streaming zlib decompression.
- **`AppleExport.swift`**: Byte-level line cutter (`memchr` / `memcmp` / `memmem`) streaming multi-hundred-MB Apple Health XML exports line-by-line without buffering the entire file in iOS RAM.
- **`FIT.swift`**: Standalone binary FIT decoder (dynamic definition messages, compressed timestamps, Garmin CRC-16, multi-session splitting, strength set category mapping).

### 2. Hardened GPS/HR Analytics & Published Sports-Science Models
- Implements **Minetti (2002)** grade-adjusted pace with barometric trust scaling, **Banister TRIMP** & **Foster (2001)** session-RPE, **CTL/ATL/TSB** training load, **Daniels-Gilbert (1979)** VO₂ & race predictions, and **Brzycki/Epley** rep-projection strength progression.
- **`Beat.trusted`**: Rejects early-run cadence-lock heart-rate spikes; **`Track.swift`** filters >35 m accuracy noise and >12.5 m/s jumps, bridging tunnel gaps cleanly.
- **`Stretch` / `Follower`**: Sub-sample linear interpolation at live segment start/end gates running identically on Apple Watch and iPhone.

### 3. Resilient WatchConnectivity Sync & Watchdog Fix
- **`PhoneLink` / `WatchInbox`**: At-least-once delivery with persistent retry, ID deduplication (up to 1,000 IDs), optimistic local merging, and **LZFSE-compressed PropertyList** payloads — zero backend server required.
- **Post-reboot watchOS watchdog fix**: Moved `CLLocationManager` / `CMPedometer` IPC authorization checks off `@MainActor` onto a background queue via `withCheckedContinuation` with caching (`Aside.swift`), eliminating 10-second main-thread watchdog kills after Watch reboot.
- **`tools/draw-watch` & `tools/draw-moves`**: Native macOS Swift harnesses reusing 19 watch/shared files to render and verify all screens and all 188 procedural figures without booting the watchOS simulator.

---

## Architecture

```
Sources/ChalkCore/  # Pure UI-free core: Zip64/XML/FIT import, Track, Hill, Load, Trend, Race, Gym, Planner (213 @Test specs)
App/                # iPhone SwiftUI views, MapCanvas heatmap & 3D flyover, GymFloor
iOS/
├── Watch/          # Standalone Apple Watch app (watchOS 11+)
├── Shared/         # Phone/Watch shared models & LZFSE WatchConnectivity protocol
└── Widgets/        # Live Activities
Tests/              # 9 Swift Testing suites (213 @Test declarations)
tools/              # draw-watch, draw-moves, build/install helpers
```

## Build & Test

```bash
# Run the ChalkCore Swift Testing suite on macOS
swift test

# Render all watchOS screens & exercise illustrations on macOS
tools/draw-watch.sh ./out 46 all
tools/draw-moves.sh ./out icons
```

> **Privacy Note:** Personal Apple Health exports, GPX tracks, and local workout data are strictly excluded from this public repository. Independent personal fitness project with no affiliation to any commercial fitness app.
