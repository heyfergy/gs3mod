// Bookoo Themis Mini wire format, from Bookoo's own spec:
// https://github.com/BooKooCode/OpenSource/blob/main/bookoo_mini_scale/protocols.md
#pragma once
#include <array>
#include <cstddef>
#include <cstdint>

namespace bookoo {

constexpr uint16_t kService = 0x0FFE;
constexpr uint16_t kWeightChar = 0xFF11;
constexpr uint16_t kCommandChar = 0xFF12;

struct Reading {
  uint32_t scaleMs;  // the scale's own timer
  float weight;      // g
  float flow;        // g/s, as computed by the scale
  uint8_t battery;   // %
};

inline uint8_t checksum(const uint8_t* data, size_t len) {
  uint8_t x = 0;
  for (size_t i = 0; i < len; i++) x ^= data[i];
  return x;
}

/// Decode a 20-byte weight notification. Returns false for anything malformed.
inline bool parse(const uint8_t* d, size_t len, Reading& out) {
  if (len != 20 || d[0] != 0x03 || d[1] != 0x0B) return false;
  if (checksum(d, 19) != d[19]) return false;
  auto signOk = [](uint8_t b) { return b == '+' || b == '-'; };
  if (!signOk(d[6]) || !signOk(d[10])) return false;
  const uint32_t grams100 = (uint32_t(d[7]) << 16) | (uint32_t(d[8]) << 8) | d[9];
  const uint32_t flow100 = (uint32_t(d[11]) << 8) | d[12];
  out.scaleMs = (uint32_t(d[2]) << 16) | (uint32_t(d[3]) << 8) | d[4];
  out.weight = (d[6] == '-' ? -1.0f : 1.0f) * grams100 / 100.0f;
  out.flow = (d[10] == '-' ? -1.0f : 1.0f) * flow100 / 100.0f;
  out.battery = d[13];
  return true;
}

enum class Command : uint8_t {
  Tare = 0x01,
  StopTimer = 0x05,
  TareAndStartTimer = 0x07,  // starts the timer only when the scale is in timing mode
};

inline std::array<uint8_t, 6> encode(Command c) {
  std::array<uint8_t, 6> f{0x03, 0x0A, uint8_t(c), 0x00, 0x00, 0x00};
  f[5] = checksum(f.data(), 5);
  return f;
}

}  // namespace bookoo
