# gs3mod

An open-source control and modification project for a **La Marzocco GS3 AV (2019)**:

1. An **iPhone app** to monitor and control the machine.
2. **ESP32-based hardware** that adds sensing and control the stock machine doesn't have.
3. **Hardware changes** to the machine itself, done carefully and reversibly where possible.

Start with [docs/architecture.md](docs/architecture.md). The iPhone app is in [ios/](ios/README.md), and the first bench test is in [firmware/bench-scale/](firmware/bench-scale/README.md).

> ⚠️ The GS3 runs on mains voltage and has pressurized boilers above 120 °C. Anything inside the electronics box is done unplugged, and every hardware change gets a written safety check first. Modifying the machine may void its warranty.
