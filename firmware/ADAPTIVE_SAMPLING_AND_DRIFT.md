# Adaptive sampling (ECO / STORM) and tilt drift compensation

`firmware/SmartSlopeAdaptive.h` is plain C++ (no Arduino dependency), tested on a PC (`g++ -std=c++17`).

## ECO vs STORM sampling
| Mode | Interval | When |
|---|---|---|
| ECO_10S | one reading every 10 s | dry, still – saves battery / solar power and database rows |
| STORM_250MS | every 250 ms | rain plate wet, SW-420 ≥ 5 edges / 60 s, or tilt moving ≥ 0.2° / min |

STORM is held for 2 minutes after the trigger clears (hysteresis), then the station returns to ECO.
Send `sampler.modeName()` with each reading if you add a `sampling_mode text` column; the dashboard can then show the active mode.

## Tilt drift compensation
Low-cost MEMS tilt sensors drift slowly (temperature, settling). The zero baseline follows the reading only when **all** hold:
dry, no vibration, still (≤ 1.2° / hour) and within 0.5° of the zero. Time constant 6 h, total correction capped at 1°.
A real lean (bigger or faster) is **never** absorbed – tested: a sudden 4° lean is reported as 4.0°, a slow thermal drift of 0.29° per day is removed.
Persist `zero.baseline()` to NVS hourly. This complements the operator "Re-zero tilt" command in `V5_ZERO_TILT_AND_MOTION.md`.

```cpp
#include "SmartSlopeAdaptive.h"
AdaptiveSampler sampler; TiltDriftCompensator zero(loadZeroFromNvs());
void loop(){
  const uint32_t now = millis();
  const float rel = zero.update(readRawTiltDeg(), rainPlateWet(), vibEdges60s(), now);
  if (sampler.due(now, rainPlateWet(), vibEdges60s(), rel)) postReading(rel /* … */, sampler.modeName());
}
```
