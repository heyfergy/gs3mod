# GS3 iPhone app

SwiftUI app (iOS 17+) for monitoring and controlling the GS3. Until the APEC controller board is installed it runs against a **simulated GS3**, so every screen works today.

## What's in it

- **Machine:** power, live coffee and steam boiler temperatures, set brew and steam temperatures, steam on/off, scale status.
- **Brew:** start/stop, live time, weight, flow and pressure with a chart, brew-by-weight target and the learned drip compensation.
- **History:** every shot with its curve, yield, time, peak pressure and how far it landed from target.
- **Settings:** simulator warm-up speed, reset drip compensation.

## Layout

```
ios/
  project.yml            XcodeGen spec (generates GS3Mod.xcodeproj)
  GS3Mod/                SwiftUI app
  GS3Core/               Swift package with no UI: models, MachineLink protocol,
                         brew-by-weight (ported from shotStopper), simulator, tests
```

`MachineLink` is the seam between the app and the machine. `SimulatedMachine` implements it today. An `APECMachine` will implement it once the board arrives, talking to the APEC comms firmware (ESP32-C6) over Wi-Fi.

## Build and run

You need a Mac with Xcode 15 or later.

```bash
brew install xcodegen          # once
cd ios
xcodegen                       # creates GS3Mod.xcodeproj
open GS3Mod.xcodeproj
```

In Xcode, pick your team under **Signing & Capabilities** (a free Apple ID works for your own phone), choose your iPhone or a simulator, and press Run.

Run the core tests without Xcode's UI:

```bash
cd ios/GS3Core && swift test            # with Xcode installed
ios/GS3Core/test-without-xcode.sh       # Command Line Tools only
```

The tests use Swift Testing. Status: all 14 pass (Swift 6.3.3, macOS, Command Line Tools). The SwiftUI app has not been compiled yet because that needs Xcode.

## Brew-by-weight

`GS3Core/Sources/GS3Core/BrewByWeight.swift` is a port of the shotStopper algorithm (Tate Mazer, MIT): predict the stop time from a straight-line fit of the last 10 weight samples, stop early by the drip offset, then learn the offset from the settled weight 3 s later. The same logic will run on the controller; the app just shows and configures it.
