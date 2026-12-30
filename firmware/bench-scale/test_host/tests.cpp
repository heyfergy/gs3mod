// Host tests: sh test_host/run.sh
#include <cstdio>
#include <cstdlib>

#include "../lib/gs3bbw/src/bookoo.h"
#include "../lib/gs3bbw/src/brew_by_weight.h"

static int checks = 0;
#define CHECK(x) \
  do { checks++; if (!(x)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #x); exit(1); } } while (0)
static bool near(double a, double b, double tol = 0.01) { return std::fabs(a - b) < tol; }

static void protocol() {
  // 12.345 s, -36.52 g, +2.10 g/s, 87 % battery
  uint8_t f[20] = {0x03, 0x0B, 0x00, 0x30, 0x39, 0x01, '-', 0x00, 0x0E, 0x44,
                   '+', 0x00, 0xD2, 87, 0x00, 0x64, 1, 1, 0, 0};
  f[19] = bookoo::checksum(f, 19);
  bookoo::Reading r;
  CHECK(bookoo::parse(f, 20, r));
  CHECK(r.scaleMs == 12345);
  CHECK(near(r.weight, -36.52));
  CHECK(near(r.flow, 2.10));
  CHECK(r.battery == 87);
  CHECK(!bookoo::parse(f, 19, r));
  f[9] ^= 1;
  CHECK(!bookoo::parse(f, 20, r));  // bad checksum
  CHECK(bookoo::encode(bookoo::Command::Tare)[5] == 0x08);
  CHECK(bookoo::encode(bookoo::Command::TareAndStartTimer)[5] == 0x0E);
}

// Same cases as BrewByWeightTests.swift.
static void algorithm() {
  auto feed = [](BrewByWeight& b, double until) {
    for (int i = 1; i * 0.1 <= until + 1e-9; i++) b.add(i * 0.1, std::max(0.0, (i * 0.1 - 5) * 2));
  };
  StopReason why;
  BrewByWeight a;
  feed(a, 9);
  CHECK(std::isnan(a.predictedStop()));
  a.clear();
  feed(a, 15);
  CHECK(near(a.predictedStop(), 22.25));
  CHECK(!a.shouldStop(20, why));
  CHECK(a.shouldStop(22.3, why) && why == StopReason::TargetWeight);
  BrewByWeight flat;
  for (int i = 0; i < 20; i++) flat.add(10 + i * 0.1, 15);
  CHECK(std::isnan(flat.predictedStop()));
  BrewByWeight heavy;
  heavy.add(2, 40);
  CHECK(!heavy.shouldStop(2, why));
  CHECK(BrewByWeight().shouldStop(50, why) && why == StopReason::TimeLimit);
  BrewByWeight l;
  CHECK(l.learn(36.8) && near(l.offset, 2.3));
  CHECK(l.learn(35.5) && near(l.offset, 1.8));
  BrewByWeight bad;
  CHECK(!bad.learn(42) && bad.offset == 1.5);
  BrewByWeight low;
  CHECK(low.learn(33.5) && low.offset == 0);
}

// Cup on the scale, tare lands after 300 ms, 10 readings/s, a person reacting in 250 ms, 2 g of drips.
static Shot::Event run(Shot& s, uint32_t t0, bool tareWorks = true, double loseAt = 1e9) {
  double cup = 0;
  uint32_t stopped = 0;
  s.begin(t0);
  for (uint32_t ms = 0; ms < 60000; ms++) {
    const double t = ms / 1000.0;
    if (!stopped || ms < stopped + 250) cup = std::max(0.0, (t - 6) * 1.8);
    const double drip = stopped && ms >= stopped + 250 ? 2.0 * (1 - std::exp(-(t - stopped / 1000.0 - .25) / .6)) : 0;
    if (ms % 100 == 50 && t < loseAt) s.onWeight(t0 + ms, cup + drip + (tareWorks && ms > 300 ? 0 : 212));
    const auto e = s.tick(t0 + ms);
    if (e == Shot::Event::Stop) stopped = ms;
    else if (e != Shot::Event::None) return e;
  }
  return Shot::Event::None;
}

static void sequence() {
  Shot s;
  const uint32_t nearWrap = 0xFFFFFFFFu - 10000;  // millis() rolls over mid-shot
  CHECK(run(s, nearWrap) == Shot::Event::Done);
  CHECK(s.learned && s.finalWeight > 36.5);
  for (int i = 0; i < 2; i++) CHECK(run(s, 1000) == Shot::Event::Done);
  CHECK(near(s.finalWeight, 36, 0.3));
  const double learnt = s.bbw.offset;

  CHECK(run(s, 1000, false) == Shot::Event::TareFailed);
  CHECK(run(s, 1000, true, 15) == Shot::Event::ScaleLost);
  CHECK(s.bbw.offset == learnt);

  // A shot stopped by hand is weighed but not learned from.
  s.begin(0);
  for (uint32_t ms = 100; ms <= 5000; ms += 100) s.onWeight(ms, 0.2);
  s.manualStop(5000);
  s.onWeight(8000, 20);
  CHECK(s.tick(8000) == Shot::Event::Done);
  CHECK(!s.learned && s.bbw.offset == learnt);
}

int main() {
  protocol();
  algorithm();
  sequence();
  printf("all %d checks passed\n", checks);
}
