# gs3mod architecture (draft v0.1)

_Step 1 of the project plan. Written from the GS3 manual, the GS3 parts catalog v3.4, the shotStopper manual, and existing open-source GS3 projects. Items marked **(verify)** need a look inside your machine._

## 1. What's in a 2019 GS3 AV

From the parts catalog and manual:

| Subsystem | Stock part | Notes for us |
|---|---|---|
| Main controller | **E.1.053 Electronic board GS3 AV** in the slide-out electronics box (F.1.010.01) | Runs PID, volumetrics, autofill, keypad, display. We keep it. |
| Connectivity | **E.4.201 WiFi board "home machine"** + E.1.055 gateway cable | The La Marzocco gateway (ESP-based). Talks to the LM cloud app; newer firmware also exposes Bluetooth. **(verify it's fitted and paired in the LM app)** |
| User interface | E.1.015(.01) LCD display + E.1.015/5 6-button keypad, joined to the board by **16-pin ribbon cables** | The shotStopper proves you can sit inline on the keypad ribbon and "press" brew buttons electrically without touching mains. |
| Heating | Coffee boiler (800 W) and steam boiler (1000/1200 W) elements, **PT1000** probes, **SSR 25 A** (E.4.010.01.R) | Mains voltage. Read-only taps only; no changes in early phases. |
| Water path | Rotary vane pump **70 L/h** on an **AC induction motor** (E.7.001 110 V), bypass set to 9 bar | No speed control stock. This is the big hurdle for pressure/flow profiling. |
| Flow | **LAD070 flow meter** with Hall "field sensor" head | Pulse output used for volumetrics. Can be read in parallel (opto-isolated). |
| Valves | **3-way brew solenoid** (L100/E110), 2-way autofill and hot-water solenoids | 3-way valve state = "shot in progress". shotStopper detects it with a stick-on reed switch, which is zero-risk. |
| Pressure | Mechanical gauge only | No electronic pressure sensor. Adding a transducer is a hardware change (step 4). |

## 2. Existing work we can build on

| Project | What it gives us | Use it for |
|---|---|---|
| [pylamarzocco](https://pypi.org/project/pylamarzocco/) (MIT, v2.6.1, Dec 2026) | Documents the LM **cloud** API and the machine's **Bluetooth** API: power, steam, coffee target temp, live boiler temps, shot timer. Names GS3 AV as supported. | Reference implementation for talking to the stock gateway from Swift and/or the ESP32. |
| [Home Assistant La Marzocco integration](https://home-assistant.io/integrations/lamarzocco) | Same library, battle-tested by lots of GS3 owners | Behavior reference, edge cases. |
| [lmdirect](https://github.com/rccoleman/lmdirect) (archived 2024) | Old local TCP API (port 1774), memory peek/poke | History only. Superseded by gateway v3. |
| [Strumento](https://felixrieseberg.github.io/strumento/) (MIT) | ESP32 (M5Stack Core2) display using the LM cloud | Example of ESP32 firmware talking to LM. |
| shotStopper (your manual) | Brew-by-weight: inline on keypad ribbon + reed switch + BLE scale | Proven, low-risk wiring pattern for our ESP32 board. |
| [GS3 Chimera](https://github.com/alitai/GS3-Chimera) | Full flow/pressure profiling mod for GS3 AV: gear pump + motor driver, pressure sensor, flow meter, virtual paddle | Blueprint for step 4 profiling. Arduino Mega based; we'd port the ideas to ESP32. |

## 3. Proposed architecture (recommended: hybrid)

```
 ┌───────────────┐   BLE (primary)    ┌──────────────────────────┐
 │  iPhone app   │◄──────────────────►│  gs3mod ESP32-S3 board   │
 │  SwiftUI +    │   Wi-Fi (later)    │  - keypad ribbon inline  │
 │  CoreBluetooth│                    │  - reed switch (3-way)   │
 └──────┬────────┘                    │  - flow meter tap (opto) │
        │ BLE / cloud                 │  - pressure sensor (s.4) │
        ▼                             │  - BLE scale client      │
 ┌───────────────┐                    └────────────┬─────────────┘
 │ Stock LM WiFi │◄───── gateway cable ────┐       │ 16-pin ribbon passthrough
 │ board (gateway│                         │       ▼
 └───────────────┘                    ┌────┴─────────────────────┐
                                      │ Stock E.1.053 controller │
                                      │ PID, SSRs, pump, valves  │
                                      └──────────────────────────┘
```

**Rule of thumb:** the stock controller stays in charge of heat, water level, and safety. We add a layer beside it.

- **Stock functions** (power, coffee/steam temps, steam on/off, schedules, live boiler temps): the app talks to the **stock gateway** over Bluetooth, using the protocol documented by pylamarzocco. No hardware needed.
- **New functions** (shot detection, live flow, pressure, brew-by-weight, button automation): our **ESP32-S3 board**, powered from a low-voltage source and connected only to low-voltage signals (keypad ribbon, reed switch, opto-isolated flow pulses).
- **Profiling** (step 4, optional): pump speed control. The stock AC rotary pump can't be throttled simply; options are (a) a DC gear pump + driver as Chimera does, or (b) a needle valve/paddle on the brew path. Big decision, deferred until steps 2–3 work.

### Why not the alternatives

- **ESP32 only, ignore the LM gateway:** we'd have to reverse-engineer the board's protocol or re-wire heat control just to change temps, which the gateway already does.
- **Replace the controller entirely:** maximum control but you own all the mains, PID and safety logic. Not worth it for v1.

## 4. Tech choices

| Layer | Choice | Why |
|---|---|---|
| MCU | **ESP32-S3** dev board (e.g. DevKitC-1) | BLE + Wi-Fi, plenty of GPIO, USB native, well supported |
| Firmware | **PlatformIO + Arduino-ESP32** (with NimBLE) | Fast iteration, huge library base; can move to ESP-IDF if needed |
| App | **SwiftUI + CoreBluetooth**, iOS 17+ | Native, no extra runtime; BLE is first-class |
| Comms | Custom BLE GATT service on the ESP32 (telemetry notify + command write) | Works offline, no cloud dependency |
| Hardware | Perfboard first, then a small KiCad PCB with 16-pin IDC passthrough | Reversible install, mirrors shotStopper |

## 5. Repo layout (proposed)

```
gs3mod/
  docs/        architecture, wiring notes, safety checklists, photos
  firmware/    PlatformIO project for the ESP32-S3
  ios/         Xcode project (SwiftUI)
  hardware/    KiCad schematics/PCB, BOM
```

## 6. Open questions to check on your machine

1. Is the **WiFi board** fitted, and is the machine paired in the La Marzocco app? Which gateway firmware does the app show? (Decides whether "stock functions over Bluetooth" works out of the box.)
2. Do you already own a **shotStopper** or a BLE scale (Acaia, Bookoo)? If you have a shotStopper installed, our board needs to coexist on the keypad ribbon or replace it.
3. Photos of the **electronics box** with the cover off, and the back of the **keypad/display**, so we can map the 16-pin ribbon pinout.
4. Mains voltage: 120 V (US) assumed.

## 7. Next step (step 2 preview)

Build a **read-only ESP32 prototype**: reed switch on the 3-way valve + opto-isolated flow meter tap, streaming shot state, shot time and flow over BLE to a minimal iOS screen. Nothing on the machine is changed or controlled yet.
