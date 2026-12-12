# SmartSlope 3D Site Twin (v3)

`web/slope_twin.html` is now a realistic site model instead of a diorama block.

## What changed

**Realism**
- Physical sky with **Day / Dusk / Night / Auto** (local time). Image-based lighting, soft shadows and bloom make lamps and signals glow.
- Textured ground: wind-swayed grass on the engineered slope, rainforest on the natural hill, an oil-palm estate across a river, and distant hills.
- Civil details:
  - Concrete crest, berm, cascade and toe drains (water flows when it rains)
  - Retaining wall with weep holes
  - Asphalt road with markings, guardrail, street lamps and "AWAS TANAH RUNTUH" signs
- **Live weather.** The rain plate reading drives rain streaks, an overcast sky, wet reflective asphalt and darker wet turf.
- Traffic queues at a closed barrier or red light and turns on headlights at night.

**Equipment drawn as the real devices in your proposal**
- **Dry-area station (N1):** ESP32-C6 enclosure, solar panel, antenna, and a DHT11 radiation shield (S6). The status LED shows ONLINE, OFFLINE or FAULT.
- **Sensors:**
  - S1: rain plate on the crest
  - S2: soil probe on the upper face
  - S3: MPU6050 on a steel stake that leans by the measured tilt
  - S4: SW-420 at the toe, with ripples sized to the vibration count
  - S5: ESP32-CAM with its view cone
- **Actuators:**
  - A2: 3-LED traffic lights on both approaches
  - A1: SG90 boom barriers
  - A3: buzzer and A4: ISD1820 horn, with sound rings when on

## Honest data rules (examiner-safe)

- Actuators show **only real `actuator_states` telemetry no older than 45 s**. Otherwise the lights are dark and the panel says NOT REPORTED.
- **OFFLINE** (no reading for over 45 s) and **FAULT** (a required channel is missing) show as banners. The system never falls back to showing NORMAL.
- Scenario, failure and demo modes are always labelled.
- No geotechnical Factor of Safety is shown, because the proposal places it out of scope. The slip zone is labelled illustrative.

## MLR forecast in 3D

- The panel shows **tilt now → t+10 min**. A violet "ghost" stake leans to the forecast angle, and a sparkline continues the trend line into the forecast.
- Where the forecast comes from:
  - **Live:** the saved row in `tilt_predictions`. If there is none, a preview computed from the **active** `mlr_models` coefficients.
  - **What-if:** a forecast from the active model, using the three proposal scenes (dry stable / water applied / tilt + vibration).
  - **Replay:** the forecast for a past reading next to the **actual tilt measured 10 minutes later**, when that reading is in the loaded history.
- With no active model, the panel says **NOT TRAINED**.

## Presentation tools

- **Guided tour:** 8 steps of about 6 s each. It flies the camera and opens each junction.
- Camera views: Crest, Station, Road, Section and Network.
- Cross-section through the soil strata.
- Snapshot PNG.
- Compact mode turns on automatically in small dashboard cards.

## Flutter changes

| File | Change |
|---|---|
| `lib/slope_twin_view.dart` | New optional `prediction` and `model` parameters. The model is sent only when `active == true` |
| `lib/digital_twin_page.dart` | Loads the latest `tilt_predictions` and the active `mlr_models`, then passes both to the twin |
| `lib/command_dashboard_page.dart` | Passes its existing `prediction` and `model` values to the twin |
| `python/train_mlr.py` | Adds leave-one-run-out validation and a "beats no-change baseline?" verdict |

The message format is otherwise unchanged: selecting `S3` still opens the accelerometer and `S5` the camera, and `E|type|id` still opens recorded events.

## Testing status

- JavaScript syntax was checked.
- Every mode was exercised headless with a stand-in 3D library, with no errors: demo, three scenes, failure, tour, replay, FAULT, OFFLINE with telemetry, and saved forecasts.
- The real WebGL rendering could not be viewed in the build environment.
- Run `flutter analyze` and check the 3D view in Chrome. Three.js loads from cdn.jsdelivr.net.
