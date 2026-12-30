// Brew-by-weight with learned drip compensation, plus the shot sequence around it.
//
// Same algorithm and constants as ios/GS3Core/Sources/GS3Core/BrewByWeight.swift, ported from
// the shotStopper firmware by Tate Mazer (MIT, tatemazer/AcaiaArduinoBLE). Keep them in step.
// No Arduino dependencies, so it can be tested on a computer (test_host/).
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>

enum class StopReason { TargetWeight, TimeLimit, Manual };

class BrewByWeight {
 public:
  static constexpr int kWindow = 10;
  static constexpr double kMinPredictWeight = 10.0;  // g
  static constexpr double kMinShot = 3.0;            // s
  static constexpr double kMaxShot = 50.0;           // s
  static constexpr double kDripDelay = 3.0;          // s
  static constexpr double kMaxOffset = 5.0;          // g

  double target = 36.0;
  double offset = 1.5;

  double cutWeight() const { return target - offset; }

  void clear() { count_ = 0; }

  void add(double t, double w) {
    t_[count_ % kWindow] = t;
    w_[count_ % kWindow] = w;
    lastWeight_ = w;
    count_++;
  }

  /// Predicted time the cup reaches cutWeight(), or NAN without enough data or rising weight.
  double predictedStop() const {
    if (count_ < kWindow || lastWeight_ < kMinPredictWeight) return NAN;
    double sx = 0, sy = 0, sxy = 0, sxx = 0;
    for (int i = 0; i < kWindow; i++) {
      sx += t_[i];
      sy += w_[i];
      sxy += t_[i] * w_[i];
      sxx += t_[i] * t_[i];
    }
    const double den = kWindow * sxx - sx * sx;
    if (den == 0) return NAN;
    const double slope = (kWindow * sxy - sx * sy) / den;
    if (slope <= 0) return NAN;
    const double intercept = (sy - slope * sx) / kWindow;
    return (cutWeight() - intercept) / slope;
  }

  bool shouldStop(double elapsed, StopReason& reason) const {
    if (elapsed >= kMaxShot) {
      reason = StopReason::TimeLimit;
      return true;
    }
    if (elapsed <= kMinShot || count_ == 0) return false;
    const double p = predictedStop();
    if (lastWeight_ >= cutWeight() || (!std::isnan(p) && elapsed >= p)) {
      reason = StopReason::TargetWeight;
      return true;
    }
    return false;
  }

  /// Move the offset by the miss. Returns false if the drip was too large to believe.
  bool learn(double finalWeight) {
    if (std::fabs(finalWeight - cutWeight()) > kMaxOffset) return false;
    offset = std::min(std::max(offset + finalWeight - target, 0.0), kMaxOffset);
    return true;
  }

 private:
  double t_[kWindow] = {}, w_[kWindow] = {};
  double lastWeight_ = 0;
  uint32_t count_ = 0;
};

/// One shot from button press to settled weight. Feed it weights and ticks, act on the events.
class Shot {
 public:
  enum class State { Idle, Taring, Brewing, Settling };
  enum class Event { None, Stop, Done, TareFailed, ScaleLost };

  static constexpr double kTareTimeout = 2.5;  // s
  static constexpr double kTaredWithin = 1.0;  // g
  static constexpr double kStale = 1.5;        // s without a reading

  BrewByWeight bbw;

  State state() const { return state_; }
  double elapsed(uint32_t now) const { return seconds(start_, now); }
  double weight() const { return weight_; }

  // Result of the last shot.
  StopReason reason = StopReason::Manual;
  double stopTime = 0, stopWeight = 0, finalWeight = 0, offsetBefore = 0;
  bool learned = false;

  void begin(uint32_t now) {
    bbw.clear();
    start_ = lastReading_ = now;
    learned = false;
    state_ = State::Taring;
  }

  void manualStop(uint32_t now) {
    if (state_ == State::Taring) state_ = State::Idle;
    if (state_ == State::Brewing) stop(now, StopReason::Manual);
  }

  void onWeight(uint32_t now, double w) {
    weight_ = w;
    lastReading_ = now;
    // Until the tare lands, readings still include the cup.
    if (state_ == State::Taring && std::fabs(w) < kTaredWithin) state_ = State::Brewing;
    if (state_ == State::Brewing) bbw.add(elapsed(now), w);
  }

  Event tick(uint32_t now) {
    if (state_ == State::Idle) return Event::None;
    if (seconds(lastReading_, now) > kStale) {
      state_ = State::Idle;
      return Event::ScaleLost;
    }
    switch (state_) {
      case State::Taring:
        if (elapsed(now) > kTareTimeout) {
          state_ = State::Idle;
          return Event::TareFailed;
        }
        break;
      case State::Brewing: {
        StopReason why;
        if (bbw.shouldStop(elapsed(now), why)) {
          stop(now, why);
          return Event::Stop;
        }
        break;
      }
      case State::Settling:
        if (seconds(stoppedAt_, now) >= BrewByWeight::kDripDelay) {
          finalWeight = weight_;
          offsetBefore = bbw.offset;
          // Only a shot we stopped on weight says anything about the drip.
          learned = reason == StopReason::TargetWeight && bbw.learn(finalWeight);
          state_ = State::Idle;
          return Event::Done;
        }
        break;
      default:
        break;
    }
    return Event::None;
  }

 private:
  static double seconds(uint32_t from, uint32_t to) { return uint32_t(to - from) / 1000.0; }
  void stop(uint32_t now, StopReason why) {
    reason = why;
    stopTime = elapsed(now);
    stopWeight = weight_;
    stoppedAt_ = now;
    state_ = State::Settling;
  }

  State state_ = State::Idle;
  uint32_t start_ = 0, lastReading_ = 0, stoppedAt_ = 0;
  double weight_ = 0;
};
