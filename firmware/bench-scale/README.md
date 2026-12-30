# Bench test: Bookoo Mini + ESP32-S3

Connects an ESP32-S3 to a Bookoo Themis Mini over Bluetooth, tells you when to stop the shot, and learns how much the cup gains afterwards. It uses the same drip compensation as the iPhone app (`ios/GS3Core`), so this checks that logic with a real scale and real coffee.

**Nothing connects to the GS3.** The board only needs USB power. You press the GS3's button yourself, and your reaction time becomes part of the learned offset.

## Flash it

With [PlatformIO](https://platformio.org/install/cli), from this folder:

```
pio run -t upload
pio device monitor
```

Or write a prebuilt `firmware.factory.bin` at address `0x0` with [esptool](https://docs.espressif.com/projects/esptool/en/latest/esp32s3/): `esptool --chip esp32s3 write-flash 0x0 gs3-bench-scale.bin`. Writing the whole image resets the saved target and offset.

If the port doesn't appear, check that the USB cable carries data. If flashing won't start, hold BOOT, tap RESET, then release BOOT. On boards with two USB ports, either one works for the log.

## Run it

1. Turn on the scale, put it in **timing mode**, and disconnect it from the Bookoo phone app, in case it only accepts one connection.
2. The log prints the live weight every 2 seconds once it's connected.
3. Put the cup on the scale. Start the shot and press **BOOT** on the board at the same moment. The board tares the scale and starts its timer.
4. When the log says `STOP NOW` and the LED turns red, stop the shot. Leave the cup alone for 3 seconds.
5. The log prints the final weight and the new drip offset, which is saved on the board.

Try it with water poured from a jug first. The offset should settle within two or three shots.

| Type | Does |
|---|---|
| `s` | Start or stop, same as BOOT |
| `t` | Tare |
| `w36` | Set the target weight to 36 g |
| `o1.5` | Set the drip offset to 1.5 g |
| `?` | Show settings |

LED: blue = searching, green = connected, white = brewing, red = stop, orange = problem, stop by hand. It's driven on GPIO 48 and 38, which covers both ESP32-S3-DevKitC-1 revisions. Other boards may not light up, and the log says the same things.

If the tare doesn't land within 2.5 seconds, or the scale goes quiet for 1.5 seconds, the test gives up and tells you to stop by hand. Neither case changes the offset.

## What to look for

- **Does the scale's clock run during a shot?** Compare `scale_ms` with `elapsed_ms` in the log.
- **How often do readings arrive?** Bookoo doesn't document it. The idle log line shows the rate, and the prediction uses the last 10 readings.
- **How long do drips take to settle?** We measure at 3 seconds, like the shotStopper.

## Tests

`sh test_host/run.sh` checks the Bookoo protocol, the drip compensation and the shot sequence on a computer, with no board.
