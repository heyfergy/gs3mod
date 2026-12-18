# gs3mod architecture (draft v0.2)

_Step 1 of the project plan. v0.2 reflects two decisions: the machine has **no La Marzocco Wi-Fi board**, and we're going to **replace the stock control board**. Sources: the GS3 manual, the GS3 parts catalog v3.4, the shotStopper manual, and the [espresso-mods](https://github.com/stars/heyfergy/lists/espresso-mods) star list. Items marked **(verify)** need a look inside the machine._

## 1. What's in this GS3 AV (2019, not connected)

| Subsystem | Stock part | What happens to it |
|---|---|---|
| Main controller | **E.1.053 Electronic board GS3 AV** in the slide-out electronics box | **Replaced.** Keep the original, labeled, as a fallback. |
| Connectivity | None. La Marzocco's official retrofit kit swaps the board *and* adds a gateway, so it's not a cheap add-on. | New board brings its own Wi-Fi/BLE. |
| User interface | E.1.015(.01) LCD display + 6-button keypad, 16-pin ribbons | Reused at first; optional open HMI module later. |
| Heating | Coffee boiler 800 W, steam boiler 1000 W (110 V), **PT1000** probes, **25 A SSRs** | SSRs, elements, probes and thermal cutouts **stay**. New board drives the SSR inputs and reads the PT1000s. |
| Pump | Rotary vane 70 L/h on a **110 V AC induction motor** | Stock pump on a relay at first. Gear pump for profiling later. |
| Flow | **LAD070 flow meter** (Hall sensor) | Read by the new board. |
| Valves | 3-way brew, 2-way autofill, 2-way hot water solenoids (110 V) | Driven by relays on the new board. |
| Level | Steam boiler level probe, reservoir level sensor | Read by the new board. |
| Pressure | Mechanical gauge only | Add a 0.5–4.5 V transducer. |

## 2. The key find: an open replacement board already exists for the GS3

Your star list includes **Variegated Coffee**, an open-hardware project designed for exactly this:

| Repo | What it is | Status |
|---|---|---|
| [apec-som](https://github.com/variegated-coffee/apec-som) | Controller module: **RP2350B** MCU for control + **ESP32-C6** for Wi-Fi/BLE/Thread, precision ADC (ADS124S08) for PT1000s, capacitive level sensing, USB hub | R1A not manufactured yet; EV1/EV2 built |
| [apec-carrier-lm-gs3](https://github.com/variegated-coffee/apec-carrier-lm-gs3) | **Drop-in replacement for the GS3 control board.** Fits the stock mains, sensor and actuator wiring. Relays for pump and all three solenoids, two SSR outputs, 2× PT1000, 2× pressure inputs, 2× load cells, flow meter, paddle, gear-pump connector (FG304), 24 V proportional valve outputs, SD card, RTC, keypad connector matching the original | R1A not manufactured; EV2 built. Authors suggest checking their Discord before building |
| [apec-lm-gs3-hmi-module](https://github.com/variegated-coffee/apec-lm-gs3-hmi-module) | Replacement display + backlit 6-button pad that fits the stock enclosure | R1A not manufactured; EV1 built |
| [variegated-rs](https://github.com/variegated-coffee/variegated-rs) | Rust/Embassy firmware: `variegated-gs3-firmware` on the RP2350, `variegated-comms-firmware` on the ESP32-C6 (Wi-Fi, BLE, HTTP/WebSocket, ESPHome) | Early development, APIs changing |

All hardware is **CERN-OHL-P v2** (permissive). That's the open-source model you asked for, and it uses an ESP32 for the radio.

Other useful references from the list:

- [la-marzocco-gs3-gicar-toolkit](https://github.com/matt-k-wong/la-marzocco-gs3-gicar-toolkit): connector map and notes for an older Gicar-based GS3 board. Helpful for tracing wiring. **(verify which board revision is in your machine)**
- [GS3-Chimera](https://github.com/alitai/GS3-Chimera): proven GS3 AV profiling design (gear pump, pressure sensor, virtual paddle). Good reference for step 4 tuning.
- [La-Marzocco-GS3-FlowState](https://github.com/matt-k-wong/La-Marzocco-GS3-FlowState): hydraulic flow model of the GS3, useful for profile design.
- [gaggiuino](https://github.com/Zer0-bit/gaggiuino) / [gaggimate](https://github.com/jniebuhr/gaggimate): mature profiling UX and control algorithms to borrow ideas from (different machine).
- shotStopper (Tate Mazer): brew-by-weight via BLE scale. The APEC carrier has load cell inputs and the firmware has scale drivers, so this can move onto the new board.
- pylamarzocco, kaspizzo/lamarzocco, lamarzocco-mcp: depend on LM's gateway/cloud, so **not applicable** without the Wi-Fi board.

## 3. Proposed architecture

```
 ┌─────────────────┐   Wi-Fi WebSocket / BLE   ┌───────────────────────────────┐
 │   iPhone app    │◄─────────────────────────►│ ESP32-C6 (comms firmware)     │
 │ SwiftUI         │                           ├───────────────────────────────┤
 └─────────────────┘                           │ RP2350B (GS3 control firmware)│
                                               │  PID, autofill, volumetrics,  │
                                               │  profiles, shot logging       │
                                               └──────┬────────────────────────┘
                                         APEC carrier board for GS3 (replaces E.1.053)
        ┌───────────────┬──────────────┬─────────────┼──────────────┬───────────────┐
        ▼               ▼              ▼             ▼              ▼               ▼
   SSRs → boilers   PT1000 ×2     Flow meter    Relays: pump,   Keypad/LCD     (later) pressure
   (stock)          (stock)       (stock)       3 solenoids     (stock → HMI)  transducer, gear
                                                (stock)                        pump, load cells
```

**Decision (Dec 17, 2026): build on APEC rather than design our own ESP32 board.** It already solves the hard parts (mains layout and clearances, isolation, precision RTD measurement, GS3 connector fit) and has firmware. Our work focuses on what doesn't exist yet: the **iPhone app**, GS3-specific tuning and testing, and the profiling mods. We contribute fixes back upstream.

Safety rules that don't change: thermal cutouts, the boiler pressure relief/expansion valves and the machine's fuses stay in place and work independently of any firmware. Mains work only with the machine unplugged.

## 4. Tech choices

| Layer | Choice |
|---|---|
| Controller hardware | APEC SoM + APEC GS3 carrier (+ HMI module later) |
| Control firmware | variegated-rs (`variegated-gs3-firmware`, `variegated-comms-firmware`), Rust/Embassy. Fork into heyfergy only if we need changes upstream won't take. |
| iPhone app | SwiftUI, iOS 17+. Talks to the comms firmware's WebSocket API on the LAN (`WsMessage` / `ClientQuery` types in `variegated-comms-api-types`), BLE as fallback/provisioning. |
| Bench tools | Femtoprobe or other SWD probe for the RP2350, espflash for the ESP32-C6 |

## 5. Repo layout (proposed)

```
gs3mod/
  docs/        architecture, wiring map of YOUR machine, safety checklists, photos
  ios/         Xcode project (SwiftUI)
  hardware/    notes/BOM for the APEC build, mods (pressure sensor, gear pump mount)
  firmware/    config or patches on top of variegated-rs (only if needed)
```

## 6. Open questions

1. **Board revision (verify):** photo of the stock E.1.053 board and its connectors, to confirm the APEC carrier's connectors match your 2019 harness.
2. **Getting boards:** R1A isn't manufactured yet. Join the Variegated Coffee Discord to see if a group build or spare EV2/R1A boards are available, or order from the KiCad files (JLCPCB/PCBWay assembly).
3. **Voltage:** 110 V assumed. Affects the fuse (T4A with stock pump per APEC notes) and solenoid coil choice.
4. ~~shotStopper installed?~~ Answered: owned but not installed. Brew-by-weight is a requirement; see section 8.

## 7. Revised plan (steps 2–4)

2. **Bench build.** Source an APEC SoM + GS3 carrier, flash `variegated-gs3-firmware` and the comms firmware, and run it on the bench from USB with a PT1000, flow meter and pressure sensor connected. No mains, no machine.
3. **iPhone app MVP.** Connect to the comms firmware over Wi-Fi: live temps, shot state, flow, set temperatures, power on/off. Works against the bench board.
4. **Install and mod.** Swap the board into the GS3 (original kept as fallback), commission it step by step with a checklist. Then add the pressure transducer, and finally a gear pump for profiling.

## 8. Requirement: brew-by-weight (replaces the shotStopper)

You own a shotStopper but haven't installed it. Its job (stop the shot at a target weight from a Bluetooth scale) becomes a built-in feature of the new board, so the shotStopper hardware itself won't be needed.

What already exists in variegated-rs (checked in the source):

- **Bluetooth scale drivers for Acaia** (legacy and newer generations, incl. Lunar) **and Bookoo** (Themis), the same scale families the shotStopper supports. The ESP32-C6 connects to the scale.
- **Brew-by-weight routines:** a shot step can end on "output weight above X", with checks that refuse to start a weight-based shot if no scale is connected.
- **Wired load cells** on the carrier (2× NAU7802 inputs), so a scale built into the drip tray is possible later as an alternative to a Bluetooth scale.

What we'll add or verify in this project:

| Feature | shotStopper has it | APEC today | Our plan |
|---|---|---|---|
| Auto-connect to scale | ✓ | ✓ | Verify with your scale on the bench (step 2) |
| Auto tare + timer at shot start | ✓ | Verify | Add if missing |
| Stop at target weight | ✓ | ✓ | — |
| Drip / lag compensation (stops early so the final weight lands on target) | ✓ learning algorithm, ±1 g | Not found | Add, porting the shotStopper approach (see 8.1). |
| Set target weight from phone | via scale/buttons | Web UI | iPhone app: target weight, live weight and flow graph, shot history |

**Scale: Bookoo Themis Mini (owned).** The variegated-rs Bookoo driver explicitly covers the Themis Mini, built from Bookoo's published protocol docs ([BooKooCode/OpenSource](https://github.com/BooKooCode/OpenSource)). It's the first scale we test in step 2.

### 8.1 How the shotStopper's drip compensation works

Source: [`examples/shotStopper/shotStopper.ino`](https://github.com/tatemazer/AcaiaArduinoBLE/blob/main/examples/shotStopper/shotStopper.ino) in **tatemazer/AcaiaArduinoBLE** (MIT, so we can port it freely into the MIT-licensed variegated-rs).

1. **Predict the stop time.** Once there are N (10) weight samples and the cup is over 10 g, fit a straight line (least squares) to the last 10 (time, weight) points. Solve for when the line hits `goal − offset`. If the slope is negative (flow stalled, e.g. a blooming shot), fall back to the max shot time.
2. **Stop early.** The shot stops when the timer reaches that predicted time (after a 3 s minimum), so the delay between sending "stop" and the scale catching up is built in.
3. **Learn the drip.** 3 s after the stop (`DRIP_DELAY_S`), read the settled weight. If it missed the goal by less than 5 g, update `offset += final − goal` and save it to flash. A miss over 5 g is treated as a bad shot and ignored.
4. Defaults: 36 g goal, 1.5 g starting offset, 3 s min / 50 s max shot.

It also sends the **Bookoo "tare and start timer"** command at shot start, which covers the auto-tare row in the table above.

### 8.2 A more advanced reference

[**Cheerpipe/Open-Brew-by-Weight**](https://github.com/Cheerpipe/Open-Brew-by-Weight) (ESP32-S3) does a predictive cut using recent flow and "coffee still in flight", plus a learned drip correction capped at 5 g, with presets that nudge the target for fast or slow shots, cup protection and shot history. It supports Bookoo, Acaia, Felicita, Decent and more. **License is AGPL-3.0**, so we use it for ideas and UX only and don't copy code into the MIT firmware.

### 8.3 Our plan

Start with the shotStopper algorithm (simple, proven, ±1 g claimed), using the board's knowledge of exactly when the brew solenoid closes instead of a reed switch. Later, use the flow meter signal (which the shotStopper doesn't have) to improve the prediction.
