// Bench test: Bookoo Themis Mini -> ESP32-S3 over Bluetooth, with learned drip compensation.
// Nothing is wired to the machine. The board says when to stop and a person presses the button.
#include <Arduino.h>
#include <NimBLEDevice.h>
#include <Preferences.h>

#include "bookoo.h"
#include "brew_by_weight.h"

namespace {

constexpr int kButton = 0;  // BOOT
// The onboard RGB LED is on 48 or 38 depending on the DevKitC-1 revision. Drive both.
constexpr int kLedPins[] = {48, 38};

struct Sample {
  uint32_t at;
  bookoo::Reading r;
};

QueueHandle_t samples;
Preferences prefs;
Shot shot;
NimBLEClient* client = nullptr;
NimBLERemoteCharacteristic* commandChar = nullptr;
NimBLEAddress scaleAddress;
volatile bool scaleFound = false;
volatile uint32_t badFrames = 0;
uint32_t shotNumber = 0;
uint32_t ledHoldUntil = 0;

void out(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
void out(const char* fmt, ...) {
  char buf[256];
  va_list args;
  va_start(args, fmt);
  vsnprintf(buf, sizeof buf, fmt, args);
  va_end(args);
  Serial.println(buf);
  Serial0.println(buf);
}

void led(uint8_t r, uint8_t g, uint8_t b) {
  static uint32_t shown = 0xFFFFFFFF;
  const uint32_t rgb = (uint32_t(r) << 16) | (uint32_t(g) << 8) | b;
  if (rgb == shown) return;
  shown = rgb;
  for (int pin : kLedPins) rgbLedWrite(pin, r, g, b);
}

bool connected() { return client && client->isConnected() && commandChar; }

bool send(bookoo::Command c) {
  if (!connected()) return false;
  const auto frame = bookoo::encode(c);
  return commandChar->writeValue(frame.data(), frame.size(), !commandChar->canWriteNoResponse());
}

// Runs on the Bluetooth task: only parse and queue here.
void onNotify(NimBLERemoteCharacteristic*, uint8_t* data, size_t len, bool) {
  Sample s;
  s.at = millis();
  if (bookoo::parse(data, len, s.r)) {
    xQueueSend(samples, &s, 0);
  } else {
    badFrames = badFrames + 1;
  }
}

class ScanCallbacks : public NimBLEScanCallbacks {
  void onResult(const NimBLEAdvertisedDevice* d) override {
    if (scaleFound) return;
    String name = d->getName().c_str();
    name.toUpperCase();
    if (name.startsWith("BOOKOO") || d->isAdvertisingService(NimBLEUUID(bookoo::kService))) {
      scaleAddress = d->getAddress();
      scaleFound = true;
      NimBLEDevice::getScan()->stop();
    }
  }
} scanCallbacks;

bool connectScale() {
  out("# Found scale %s, connecting", scaleAddress.toString().c_str());
  commandChar = nullptr;
  if (!client) {
    client = NimBLEDevice::createClient();
    client->setConnectTimeout(5000);
  }
  if (!client->connect(scaleAddress)) {
    out("# Connection failed. Is the scale connected to the Bookoo app on a phone?");
    return false;
  }
  auto* service = client->getService(NimBLEUUID(bookoo::kService));
  auto* weight = service ? service->getCharacteristic(NimBLEUUID(bookoo::kWeightChar)) : nullptr;
  auto* command = service ? service->getCharacteristic(NimBLEUUID(bookoo::kCommandChar)) : nullptr;
  if (!weight || !command || !weight->subscribe(true, onNotify)) {
    out("# Connected, but the expected Bookoo service 0FFE wasn't usable");
    client->disconnect();
    return false;
  }
  commandChar = command;
  out("# Scale connected. Press BOOT (or type s) as you start the shot");
  return true;
}

void maintainConnection() {
  static bool was = false;
  if (connected()) {
    was = true;
    return;
  }
  if (was) {
    out("# Scale disconnected, searching again");
    was = false;
  }
  // Connecting blocks for a few seconds, so let an active shot report ScaleLost first.
  if (shot.state() != Shot::State::Idle) return;
  if (scaleFound) {
    connectScale();
    scaleFound = false;
  } else if (!NimBLEDevice::getScan()->isScanning()) {
    NimBLEDevice::getScan()->start(0);
  }
}

void toggleShot() {
  if (shot.state() == Shot::State::Settling) return;
  if (shot.state() != Shot::State::Idle) {
    const bool wasBrewing = shot.state() == Shot::State::Brewing;
    shot.manualStop(millis());
    send(bookoo::Command::StopTimer);
    out(wasBrewing ? "# Stopped by hand, weighing the drips" : "# Cancelled");
    return;
  }
  if (!connected()) {
    out("# No scale connected yet");
    return;
  }
  // Drop readings queued before the tare.
  xQueueReset(samples);
  if (!send(bookoo::Command::TareAndStartTimer)) {
    out("# Couldn't send the tare command, shot not started");
    return;
  }
  shot.begin(millis());
  shotNumber++;
  ledHoldUntil = 0;
  out("# Shot %lu started: target %.1f g, stopping at %.1f g (drip offset %.2f g)",
      (unsigned long)shotNumber, shot.bbw.target, shot.bbw.cutWeight(), shot.bbw.offset);
  out("shot,elapsed_ms,scale_ms,weight_g,flow_gps,predicted_stop_s");
}

void handleEvent(Shot::Event e) {
  switch (e) {
    case Shot::Event::None:
      return;
    case Shot::Event::Stop:
      led(255, 0, 0);
      send(bookoo::Command::StopTimer);
      out("\a# >>> STOP NOW <<< %.1f s, %.1f g%s", shot.stopTime, shot.stopWeight,
          shot.reason == StopReason::TimeLimit ? " (time limit)" : "");
      return;
    case Shot::Event::Done:
      out("# Final %.1f g, target %.1f g, miss %+.1f g", shot.finalWeight, shot.bbw.target,
          shot.finalWeight - shot.bbw.target);
      if (shot.learned) {
        prefs.putDouble("offset", shot.bbw.offset);
        out("# Drip offset %.2f -> %.2f g, saved", shot.offsetBefore, shot.bbw.offset);
      } else {
        out("# Drip offset unchanged at %.2f g (%s)", shot.bbw.offset,
            shot.reason == StopReason::TargetWeight ? "drip over 5 g, looks like a bad shot"
                                                    : "not stopped on weight");
      }
      return;
    case Shot::Event::TareFailed:
      out("\a# Tare didn't take. STOP THE SHOT BY HAND, then check the scale's mode");
      break;
    case Shot::Event::ScaleLost:
      out("\a# Lost the scale mid-shot. STOP THE SHOT BY HAND");
      break;
  }
  led(255, 120, 0);
  ledHoldUntil = millis() + 5000;
}

void printStatus() {
  out("# target %.1f g, drip offset %.2f g, scale %s, bad frames %lu", shot.bbw.target,
      shot.bbw.offset, connected() ? "connected" : "not connected", (unsigned long)badFrames);
  out("# s = start/stop, t = tare, w36 = set target, o1.5 = set drip offset, ? = this");
}

void handleLine(const String& line) {
  if (line.isEmpty()) return;
  const char c = line[0];
  const double v = line.substring(1).toDouble();
  const bool idle = shot.state() == Shot::State::Idle;
  if (c == 's') {
    toggleShot();
  } else if (c == 't' && idle) {
    out(send(bookoo::Command::Tare) ? "# Tare sent" : "# Tare failed");
  } else if (c == 'w' && idle && v >= 10 && v <= 200) {
    shot.bbw.target = v;
    prefs.putDouble("target", v);
    printStatus();
  } else if (c == 'o' && idle && line.length() > 1 && v >= 0 && v <= BrewByWeight::kMaxOffset) {
    shot.bbw.offset = v;
    prefs.putDouble("offset", v);
    printStatus();
  } else {
    printStatus();
  }
}

void readSerial(Stream& in, String& buf) {
  while (in.available()) {
    const char c = in.read();
    if (c == '\n' || c == '\r') {
      buf.trim();
      handleLine(buf);
      buf = "";
    } else if (buf.length() < 32) {
      buf += c;
    }
  }
}

void readButton() {
  static bool stable = HIGH, last = HIGH;
  static uint32_t changed = 0;
  const bool now = digitalRead(kButton);
  if (now != last) {
    last = now;
    changed = millis();
  }
  if (now != stable && millis() - changed > 25) {
    stable = now;
    if (stable == LOW) toggleShot();
  }
}

void readSamples() {
  static uint32_t idlePrint = 0, count = 0, countSince = 0;
  Sample s;
  while (xQueueReceive(samples, &s, 0) == pdTRUE) {
    count++;
    shot.onWeight(s.at, s.r.weight);
    if (shot.state() != Shot::State::Idle) {
      const double p = shot.bbw.predictedStop();
      char predicted[12] = "";
      if (!isnan(p)) snprintf(predicted, sizeof predicted, "%.2f", p);
      out("%lu,%.0f,%lu,%.2f,%.2f,%s", (unsigned long)shotNumber, shot.elapsed(s.at) * 1000,
          (unsigned long)s.r.scaleMs, s.r.weight, s.r.flow, predicted);
    } else if (millis() - idlePrint > 2000) {
      out("# %.2f g, battery %u%%, %.1f readings/s", s.r.weight, s.r.battery,
          count * 1000.0 / (millis() - countSince));
      idlePrint = countSince = millis();
      count = 0;
    }
  }
}

void updateLed() {
  if (int32_t(ledHoldUntil - millis()) > 0) return;
  switch (shot.state()) {
    case Shot::State::Taring:
    case Shot::State::Brewing:
      led(40, 40, 40);
      break;
    case Shot::State::Settling:
      led(255, 0, 0);
      break;
    case Shot::State::Idle:
      connected() ? led(0, 30, 0) : led(0, 0, 30);
      break;
  }
}

}  // namespace

void setup() {
  Serial.begin(115200);
  Serial.setTxTimeoutMs(10);  // don't stall when no computer is listening
  Serial0.begin(115200);
  pinMode(kButton, INPUT_PULLUP);
  samples = xQueueCreate(64, sizeof(Sample));

  prefs.begin("bbw");
  shot.bbw.target = prefs.getDouble("target", shot.bbw.target);
  shot.bbw.offset = prefs.getDouble("offset", shot.bbw.offset);

  NimBLEDevice::init("gs3-bench");
  auto* scan = NimBLEDevice::getScan();
  scan->setScanCallbacks(&scanCallbacks);
  scan->setActiveScan(true);
  scan->setMaxResults(0);  // callbacks only, don't collect every device in range

  delay(1500);  // let the USB port appear before the first lines
  out("# gs3mod bench scale test. Searching for the Bookoo scale");
  printStatus();
}

void loop() {
  static String usbLine, uartLine;
  maintainConnection();
  readSamples();
  readButton();
  readSerial(Serial, usbLine);
  readSerial(Serial0, uartLine);
  handleEvent(shot.tick(millis()));
  updateLed();
  delay(2);
}
