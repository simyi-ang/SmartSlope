// SmartSlopeAdaptive.h – drop-in helpers for the ESP32-C6 station firmware (plain C++, no Arduino dependency).
//
// 1) AdaptiveSampler  – ECO mode (one reading every 10 s, saves power) switches to STORM mode
//    (every 250 ms) the moment the rain plate is wet, vibration is detected or tilt moves fast.
//    It stays in STORM for a hold time after the trigger clears (hysteresis), then returns to ECO.
// 2) TiltDriftCompensator – MEMS tilt sensors drift slowly with temperature and settling.
//    During confirmed dry AND still periods the zero baseline follows the reading very slowly
//    (time constant ~6 h); any sudden change is treated as a REAL movement and never absorbed.
//
// Usage in loop():
//   static AdaptiveSampler sampler; static TiltDriftCompensator zero(storedZeroDeg);
//   float tiltRel = zero.update(rawTiltDeg, rainWet, vibCount60s, nowMs);   // relative tilt to send
//   if (sampler.due(nowMs, rainWet, vibCount60s, tiltRel)) { postReading(tiltRel, ..., sampler.modeName()); }
//   Persist zero.baseline() to NVS every hour so it survives reboots.
#pragma once
#include <math.h>
#include <stdint.h>

class AdaptiveSampler {
 public:
  uint32_t ecoMs = 10000, stormMs = 250, holdMs = 120000;   // tune here
  int vibTrigger = 5;                                       // SW-420 edges per 60 s
  float tiltRateTrigger = 0.2f;                             // degrees per minute

  // Returns true when a reading should be taken/sent now.
  bool due(uint32_t now, bool rainWet, int vib60s, float tiltDeg) {
    const float dtMin = lastTiltMs ? (now - lastTiltMs) / 60000.0f : 0;
    const float rate = (dtMin > 0.05f) ? fabsf(tiltDeg - lastTilt) / dtMin : 0;
    if (dtMin > 0.05f || !lastTiltMs) { lastTilt = tiltDeg; lastTiltMs = now; }
    if (rainWet || vib60s >= vibTrigger || rate >= tiltRateTrigger) { storm = true; stormUntil = now + holdMs; }
    else if (storm && (int32_t)(now - stormUntil) >= 0) storm = false;
    const uint32_t every = storm ? stormMs : ecoMs;
    if (!sent || now - lastSend >= every) { sent = true; lastSend = now; return true; }
    return false;
  }
  bool stormMode() const { return storm; }
  const char* modeName() const { return storm ? "STORM_250MS" : "ECO_10S"; }

 private:
  bool storm = false, sent = false; uint32_t stormUntil = 0, lastSend = 0, lastTiltMs = 0; float lastTilt = 0;
};

class TiltDriftCompensator {
 public:
  explicit TiltDriftCompensator(float storedZeroDeg = 0) : zero(storedZeroDeg) {}
  float tauHours = 6.0f;          // how slowly the baseline may follow
  float stillBandDeg = 0.02f;     // max change per minute (1.2°/h) that still counts as "still"
  float maxCorrectionDeg = 1.0f;  // never auto-correct more than this from the stored zero
  float maxOffsetDeg = 0.5f;      // only small offsets are drift; a bigger lean is REAL movement and is never absorbed

  // Returns tilt relative to the (slowly corrected) zero.
  float update(float rawDeg, bool rainWet, int vib60s, uint32_t now) {
    if (!init) { stored = zero; lastRaw = rawDeg; lastMs = now; init = true; }
    const float dtH = (now - lastMs) / 3600000.0f, dtMin = dtH * 60;
    const bool still = dtMin > 0 && fabsf(rawDeg - lastRaw) / dtMin <= stillBandDeg;
    if (!rainWet && vib60s == 0 && still && dtH > 0 && fabsf(rawDeg - zero) <= maxOffsetDeg) {
      const float a = dtH / (tauHours + dtH);
      float next = zero + a * (rawDeg - zero);
      if (next > stored + maxCorrectionDeg) next = stored + maxCorrectionDeg;   // a real lean is never "calibrated away"
      if (next < stored - maxCorrectionDeg) next = stored - maxCorrectionDeg;
      zero = next;
    }
    lastRaw = rawDeg; lastMs = now;
    return rawDeg - zero;
  }
  float baseline() const { return zero; }
  float correction() const { return zero - stored; }

 private:
  float zero, stored = 0, lastRaw = 0; uint32_t lastMs = 0; bool init = false;
};
