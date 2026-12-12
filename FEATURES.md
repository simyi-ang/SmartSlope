# SmartSlope feature map

Every technology in the project, where it lives, and how to show it.

**Status:**
- **Ready**: works now, including in the stand-alone demo.
- **Needs hardware**: needs the ESP32 / ESP32-CAM / bridge PC.
- **Needs your data**: code is ready, but it must be trained or calibrated on your own experiments before it means anything.

## Live camera → 3D twin

| Feature | Status | Where | How to show |
|---|---|---|---|
| Automatic ESP32-CAM capture → Supabase private bucket → Realtime event | Needs hardware | `python/live_camera_bridge.py`, `sql/16_live_camera.sql`, `lib/live_camera_feed_web.dart` | `docs/guides/LIVE_CAMERA_SETUP.md` |
| Instant pixel analysis: brightness, contrast, flash ratio, soil darkening vs dry baseline | Ready | bridge; the twin's `photoMetrics()` for the demo | Camera demo → Rain (soil "% darker") |
| Gemini vision (free tier): 10 situations (landslide, debris flow, flood, rockfall, earthquake, road collapse, tsunami, fallen tree, fire, unclear), 7 weather types, confidence, crack/shift, mud runoff, people/vehicles | Needs hardware + Gemini key | bridge `refine()` | Show a disaster picture to the camera |
| Automatic dry baseline (tilt < 2°, soil < 35%) + "Re-capture baseline" | Needs hardware | bridge, Flutter Calibration | Calibration page |
| **Photo shown inside the 3D model** (screen on the camera pole, click to enlarge) | Ready | `web/slope_twin.html` §24a | Camera demo, any step |
| **Photo conditions mirrored into the scene** (light, flash spotlight, fog, drizzle → storm rain, lightning, wet ground, muddy drains, flood water, tsunami surge, landslide, rockfall, earthquake shake + road cracks, road collapse, fallen tree, fire & smoke, people & vehicles with danger rings) | Ready | `slope_twin.html` §25 `hazardFX` + `web/photo_scene.js` | Camera demo → any condition |
| **Auto HIGH RISK on every confident disaster photo → red signal, barrier closed, traffic stopped**; low-confidence → WARNING "verify"; heavy rain / storm / fog / crack / runoff → WARNING | Ready | `web/live_camera.js` `cameraAssess()` (13 Node tests) | Camera demo → Natural disasters |
| **Clear error and warning banners**: unrelated image, AI check failed, blurred / blocked lens, possible hazard, early warnings | Ready | status card `#camBanner` | Camera demo → Camera problems |
| **"Why this level?" explainer** (every rule with ✓/✗) | Ready | `slope_twin.html` §24d | Status card |
| Camera demo – 24 conditions in 4 groups (scripted, labelled, same decision code as live) | Ready | `slope_twin.html` §24c | Status card → Camera demo |
| Region-of-interest calibration, gray reference, optical soil-pin creep | Needs hardware | `web/engineering/calibrate.html`, `python/camera_regions.py` | Calibration file → bridge |
| Replay: recorded photo matched to a historical reading (±15 s) | Needs hardware | twin + Flutter | Drag the timeline |

## Sensors, rules and AI

| Feature | Status | Where |
|---|---|---|
| OFFLINE (> 45 s) and FAULT (missing channel) guardrails | Ready | twin, dashboard, `lib/ai_engine.dart` |
| Rule engine: 3° / 5° tilt, rain + vibration, soil + rain | Ready | `ai_engine.dart`, twin `ruleLevel()` |
| MLR 10-minute tilt forecast + starter fallback | Needs your data | `python/train_mlr.py`, `supabase/functions/smartslope-mlr-predict`, `lib/starter_forecast.dart` |
| Groq explanation (not a predictor) | Needs key | `supabase/functions/smartslope-ai-analysis` |
| Open-Meteo rainfall pre-warning | Needs GPS | `supabase/functions/smartslope-weather` |
| TinyML motion classifier on the edge + INMP441 acoustic features | Needs your data | `firmware/EdgeStation`, `python/train_edge_motion.py` |
| Pressure-diffusion PINN + coupled Factor of Safety scenario | Needs your data | `python/train_pressure_pinn.py`, Expert → Engineering controls |
| Factor of Safety (infinite slope), 5/15-min rain-plate exposure | Ready (classroom scenario) | Expert → Engineering controls |

## 3D realism and interaction

| Feature | Status | Where |
|---|---|---|
| Textured ground: grass, soil, gravel, leaf litter; wet darkening and sheen | Ready | `slope_twin.html` §4 + §6 (splat shader with automatic fallback) |
| Wind-swayed grass blades; leaf-card rainforest trees; oil-palm estate; ferns | Ready | §9, `engineering/render-quality.js` |
| Sky with Day / Dusk / Night, moving clouds, rain streaks, forest HDRI lighting | Ready | §5, `engineering/forest.rgba16f` |
| Blender GLB with 20 sliding chunks + Cannon-ES rigid-body physics, mud stains | Ready | `engineering/hillside.glb`, `engineering/detail.js` |
| Optional bloom | Ready | Expert → Engineering controls |
| Camera POV (66°), shear-zone view, subsurface moisture cut-away | Ready | Expert → Engineering controls |
| Clickable sensor/actuator labels with live values; label decluttering | Ready | §10, §24f |
| Simple / Expert view | Ready | top bar |
| Guided tour, what-if sliders, history replay, snapshot PNG | Ready | left panel, timeline |
| **Disaster & weather simulator** – 11 weather types × 9 hazards in any combination, intensity, 11 ready-made combinations (incl. Tanjung Bungah 2017-type failure), physics: rain → saturation → Factor of Safety (+ earthquake pseudo-static load) → automatic landslide | Ready | `web/engineering/simlab.js` | Left panel → 🌪 Disaster & weather simulator |
| Mitigation what-if: horizontal drains, soil nails + shotcrete, reforestation, regrading – FoS table + 3D | Ready | simulator → Mitigation | |
| Sandbox tools: rain brush, seismic pulse (traffic vs tremor classification), sensor fault with virtual-moisture degraded mode | Ready | simulator → Tools | |
| Monte Carlo benchmark (detection rate, false alarms, warning lead time, CSV) and 60-s Emergency Commander challenge | Ready | simulator → Benchmark / Challenge | |
| **Prevention & Rescue Lab** – with vs without SmartSlope (4 safety layers), wet-road stopping distance, expected people at risk / injuries, rescue & recovery manifest (Bomba SAR / USAR, KKM, APM, JKR, PDRM; excavators, lorries, pumps, floodlights; tarpaulin, sandbags, jersey barriers, toe rock; clearance hours; response tier) | Ready (planning model) | `web/engineering/rescue.js`, `lib/emergency_response.dart`, `lib/emergency_response_panel.dart` | 3D Twin page card; simulator → 🚑 Rescue |
| **Incident decision support** – conditions you choose → second-failure risk, 5 strategies ranked (lives saved, responder risk, closure, shortages), recommended plan with reasons, safest approach/staging/lookout, timeline, hazard-specific resources, no-action outcome; pop-up on HIGH RISK | Ready (expert-system planning aid) | `web/engineering/response.js`, `lib/incident_decision.dart` | Pop-up / simulator → 🚑 Response / Flutter card |
| 3D rescue deployment: unmonitored slope keeps barrier open and traffic moving, people/cars IN DANGER, exclusion zone, safe-approach arrows, jersey barriers, tarpaulin, excavators, tipper lorries | Ready | simulator → 🚑 Rescue | ▶ Run monsoon A/B demo |
| **OASIS CAP v1.2 alert export** (XML + JSON; EN / BM / 中文 info blocks; urgency, severity, certainty; runout polygon + circle; status Actual / Exercise / Test) | Ready | `web/engineering/ops_plus.js` | Status card → 🧠/📢 box → ⤓ CAP XML |
| Trilingual public alert text + voice announcement (auto on WARNING / HIGH RISK) | Ready (voice depends on browser voices) | same | Choose language → 🔊 Announce |
| Explainable AI: share of risk pressure per input, 95% forecast band (± 1.96 × validation RMSE), live forecast-drift check vs "no change" | Ready | same | Status card box |
| Runout & infrastructure at risk (travel-angle model, Tanjung Bungah site profile) | Ready (teaching model) | `web/engineering/runout.js` | Status card box |
| "Command sent – awaiting ESP32" (dashed amber) vs "Confirmed closed by ESP32" (solid red) barrier marker | Ready | `ops_plus.js` | Any closure |
| Driver / drone / ESP32-CAM views, photo-vs-twin wipe comparison, sensor coverage zones | Ready | left panel under Views | |
| Drone survey simulation + debris volume (scene units) | Ready | after a slide |

## Road safety, GIS and operations

| Feature | Status | Where |
|---|---|---|
| Virtual traffic light, SG90 barrier, buzzer/voice; cars stop on red | Ready | twin §12 |
| Real actuator state from device telemetry ("NOT REPORTED" otherwise) | Needs hardware | `firmware/ACTUATOR_TELEMETRY_INTEGRATION.md` |
| V2X STOP broadcast simulation (500 m zone) | Ready (simulation) | Expert → Engineering info |
| Penang 3D terrain (bundled DEM), runout trace, InSAR GeoJSON import, official weather warnings | Ready / online | `web/engineering/gis.html` |
| **Tanjung Bungah station profile + runout fan & infrastructure impact on the map** (static georeferencing – no GPS sensor) | Ready (teaching model) | `gis.html` → Runout fan & impact, `engineering/runout.js` |
| WebXR / AR hillside (phone, HTTPS) – **now shows the live Supabase status in AR on any phone; QR code from the twin** | Needs a compatible phone + HTTPS | `web/engineering/ar.html`, twin → 📱 AR on phone |
| **Community hazard reports** (trilingual form on the public page; operators review; anti-flood limit) | Needs `sql/19` | `web/public_status.html`, `sql/19_public_hazard_reports.sql` |
| **Privacy blur (PDPA)**: stored photos have the road blurred; AI sees the original in memory only | Optional (`PRIVACY_BLUR=1`) | `python/camera_regions.py`, bridge |
| **Adaptive sampling ECO 10 s / STORM 250 ms + tilt drift compensation** | Firmware helper (tested on PC) | `firmware/SmartSlopeAdaptive.h` |
| Degraded mode: virtual moisture from the rain plate when the soil probe is missing | Ready | twin status card box; simulator → Tools |
| Alerts: acknowledge, assign, close, 5-minute escalation; Telegram/email | Needs deployment | `lib/alerts_page.dart`, `supabase/functions/smartslope-operations-worker`, `sql/10–11` |
| Secure device ingest token, offline queue, supervised actuator test | Needs firmware | `smartslope-device-ingest`, `smartslope-device-command`, `firmware/SmartSlopeOfflineQueue.h` |
| Tamper-evident audit chain (hash-linked records) | Needs `sql/17` | `sql/17_evidence_chain.sql` |
| Incident closure report (twin frame + photo + moisture chart), A4 PDF reports | Ready | Expert → Open last closure report; Flutter Reports |
| Public read-only status page with QR | Optional | `web/public_status.html` |
| Operations console (stand-alone web) | Ready | `web/operations/index.html` |

## Not included (needs something only you can provide)

- A photogrammetry scan of your physical tray. Scan it with Polycam / Kiri, export a `.glb` and replace `engineering/hillside.glb`.
- Trained model weights: MLR, edge motion and PINN. These come from your own experiments.
- Live JKR radar or Sentinel-1 InSAR data. The importers are there; the data must come from an authorised source.
