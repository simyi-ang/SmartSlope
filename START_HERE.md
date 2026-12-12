# SmartSlope – start here

SmartSlope is a landslide early-warning prototype:
- **ESP32-C6 sensors** (soil moisture, rain plate, MPU6050 tilt, SW-420 vibration, DHT11) and an **ESP32-CAM** send data to **Supabase**.
- A **Flutter Web** app displays it, with a **3D digital twin** of the slope.
- The twin shows what the sensors and the camera see, explains its decision, and closes the virtual road when a landslide or flood is detected.

The full list of technologies and where each lives is in **[FEATURES.md](FEATURES.md)**. Older release notes are in `docs/guides/`.

---

## 1. See it in one minute (no login, no hardware)

From this folder:

```powershell
python -m http.server 8080 --bind 127.0.0.1 --directory web
```

Open `http://127.0.0.1:8080/slope_twin.html`. It runs on clearly labelled **DEMO DATA**, and the demo keeps producing fresh readings, so it never drifts into OFFLINE during a talk.

## 2. Run the full app

```powershell
flutter pub get
flutter analyze
flutter run -d chrome
```

Sign in and open **3D Twin**.

## 3. What you see in the 3D twin

The twin opens in **Simple view**. **Expert view** (top bar) shows every engineering panel. Your choice is remembered.

| Area | What it tells you |
|---|---|
| **Status card** (top right) | The level: NORMAL, WARNING, HIGH RISK, OFFLINE or FAULT. One line saying **why**. The traffic light, barrier and traffic state. |
| **Why this level?** | Every check with a coloured dot: data freshness, camera photo, tilt, rain + vibration, soil + rain, vibration, the ESP32's stored risk. |
| **ESP32-CAM box** | The newest photo, its age and badges: lighting, rain, how much darker the soil is, FLOOD or LANDSLIDE, crack/shift, mud runoff. Click the photo to enlarge it. |
| **Camera screen in 3D** | The same photo on a screen mounted on the camera pole. Green border = fresh, amber = stale, red = hazard. Click it to enlarge. |
| **Views / Day–Night / Tools** | Camera positions, lighting, guided tour, what-if sliders, slope-failure simulation, snapshot. |
| **Timeline** | LIVE, or drag back to replay recorded readings. Recorded camera photos are matched within ±15 s. |

## 4. How a camera photo drives the twin

```
ESP32-CAM ──JPEG every 10 s──► bridge PC (python/live_camera_bridge.py)
   │  pixel measures: brightness, contrast, flash ratio, soil darkening vs dry baseline, marker creep
   │  Gemini vision (free tier): situation, weather, crack/shift, mud runoff, people/vehicles
   ▼
Supabase (private bucket + camera events, Realtime) ──► Flutter ──► 3D twin
```

What the twin mirrors from each photo (with smooth transitions). Full logic: `web/live_camera.js`; 3D effects: section 25 of `web/slope_twin.html`.

**Weather (Gemini `weather`, plus pixel measures)**

| Photo shows | 3D twin | Level from the camera alone |
|---|---|---|
| Clear / bright | Sun follows the photo's brightness | NORMAL |
| Cloudy | Darker, overcast sky | NORMAL |
| Drizzle | Light, thin rain | NORMAL |
| Rain | Rain, wet road, sheen on the slope | NORMAL |
| Heavy rain | Dense rain, **muddy water in every drain** | **WARNING** |
| Thunderstorm | Dense rain, **lightning flashes and bolts**, muddy drains | **WARNING** |
| Fog | Thick fog | **WARNING** (low visibility) |
| Dark, bright centre (LED flash) | Camera spotlight turns on | – |
| Soil darker than the dry baseline | Wet, darker ground | – |

**Natural disasters (Gemini `situation`)** – a confident photo closes the road on its own: signal RED, barrier CLOSED, traffic stopped.

| Situation | 3D twin |
|---|---|
| `slide` – landslide | Slope mass slides, scar and debris reach the road, crest crack opens |
| `debris_flow` – landslide + flood | Slide **and** muddy water over the road, muddy drains |
| `flood` | Muddy water across the road, river rises, muddy drains |
| `rockfall` | Rocks fall from the slope and bounce onto the road |
| `earthquake` | View shakes (strong, then aftershocks), road cracks, some rocks fall, crest crack opens |
| `road_collapse` | Cracked road, broken slabs, sunken section, traffic cones |
| `tsunami` | A breaking wave front rolls in from the river side and floods the site |
| `fallen_tree` | A tree falls across both lanes |
| `wildfire` | Flames, rising smoke and a flickering orange glow on the crest |

**People and vehicles** (`people_count`, `vehicle_count`): figures and cars appear on the road with a label *"Camera counted: 3 people · 2 vehicles"*. During a hazard they get pulsing red danger rings and the card says *"… in the danger zone – clear the road now"*.

**Decision rules** (same code for live photos and the camera demo):

| Condition | Result |
|---|---|
| Fresh relevant photo with a hazard situation, confidence high or medium (or not given) | **HIGH RISK** – road closed |
| Same, but confidence **low** | **WARNING** "Possible … – verify on site". Road NOT closed by the photo alone |
| Crack/shift seen **and** vibration ≥ 80/60 s within 15 s | HIGH RISK (earthquake) |
| Crack/shift seen **and** tilt ≥ 5° within 15 s | HIGH RISK (slide) |
| Mud runoff seen **and** rain ≥ 70% **and** vibration ≥ 80 within 15 s | HIGH RISK (slide) |
| Crack/shift only, or mud runoff only | WARNING (early warning banner) |
| Heavy rain, storm or fog | WARNING |
| `situation: uncertain` (blurred, dark, blocked lens) | WARNING + amber banner "Photo unclear" |
| `relevant: false` (document, screenshot, covered lens) | Red banner **"Unrelated image – check the camera"**. Can never close or reopen the road |
| AI check failed (`vision.error`) | Red banner "AI check unavailable" – sensors still protect the slope |
| Photo older than 45 s | Ignored ("older than 45 s") |
| A later fresh, relevant, **confident**, clear photo with no crack/runoff | Reopens the road |
| Sensor rules (always on) | Tilt ≥ 5° or rain ≥ 70% with vibration ≥ 80 → HIGH RISK. Tilt ≥ 3°, vibration ≥ 40, or soil ≥ 65% with rain ≥ 55% → WARNING. No reading for 45 s → OFFLINE. A missing channel → FAULT. |

**Try every condition without a camera:** status card → *Camera demo* → choose any of the 24 conditions (weather, disasters, early warnings, camera problems). The same decision code runs; photos are labelled DEMO.

### Disaster & weather simulator (left panel → 🌪)

Site profile: **Tanjung Bungah, Penang** – Lengkok Lembah Permai cut slope (2017 failure site; coordinates approximate, edit `SITE` in `web/engineering/simlab.js`).

| Tab | What it does |
|---|---|
| Scenario | Pick 1 of 11 weathers (clear, cloudy, drizzle, rain, heavy rain, thunderstorm, windstorm, hailstorm, fog, haze, drought) and **any number** of 9 hazards (landslide, debris flow, flood, rockfall, earthquake, road collapse, tsunami, fallen tree, fire). Or choose one of 11 ready-made combinations. **Apply now** shows the developed state; **▶ Run storm** plays it (1 s = 2 simulated minutes). |
| Physics | Rain infiltrates → water table rises → infinite-slope Factor of Safety falls (c′ 10 kPa, φ′ 33°, 3 m deep, 30° slope; earthquake adds pseudo-static load kh = 0.12 × intensity). FoS < 1 → landslide starts automatically (debris flow if it is pouring). Sensors are generated from the state, so the normal warning rules react. |
| Mitigation | Drains, soil nails + shotcrete, reforestation, regrading – FoS table (dry / wet / saturated / saturated + quake) and 3D measures. |
| Tools | Rain brush (drag on the slope), seismic pulse (green = traffic, filtered; amber = tremor; red = strong), sensor fault (click near S1–S4; a failed soil probe switches to *virtual moisture*). |
| Benchmark | 50–200 random storms/earthquakes through the same rules + camera logic → detection rate, false-alarm rate, warning lead time, CSV. |
| Challenge | 60-second monsoon: close the road before the slope fails, without a false alarm. Scored. |

Everything is labelled **SIMULATION** and never written to Supabase. **■ Stop & reset** returns to live monitoring.

### Prevention & Rescue Lab (simulator → 🚑 Rescue, and the card on the Flutter 3D Twin page)

- **A/B:** *With SmartSlope* vs *Without (unmonitored)*. Without it, the barrier stays open, traffic keeps driving and the twin marks the people and cars in the debris zone **IN DANGER**.
- **Safety layers:** 10-min forecast (lead time), barrier + red light, voice siren, V2X / detour – switch each off to see what it contributes. A forecast alone saves nobody unless people are told.
- **Physics:** wet-road stopping distance d = v·t_r + v²/(2μg); vehicles in the zone = flow × crossing time (Little's law).
- **Manifest:** debris volume, clearance hours, response tier, personnel (Bomba SAR / USAR-K9, KKM paramedics, APM, JKR, traffic marshals), fleet (excavators, tipper lorries and trips, ambulances, floodlights, pumps), materials (tarpaulin, sandbags, jersey barriers, toe rock). Differences vs the other scenario are shown.
- After a failure the twin deploys the response in 3D: exclusion zone, green safe-approach arrows, jersey barriers, blue tarpaulin on the scar, working excavators and tipper lorries.
- Planning model with stated assumptions (open *Model assumptions*) – not an official JBPM / JKR / NADMA standard.

### Incident decision support (pops up on every HIGH RISK; simulator → 🚑 Response; Flutter 3D Twin card)

When HIGH RISK starts (live sensors, camera or simulation) a red pop-up offers the **response plan**. Choose the conditions – hazards (any mix), still raining, night, people trapped, minutes since the event, SAR / excavators / ambulances available, which road ends are passable, detour – and the system:

1. rates the **second-failure risk** (Factor of Safety, rain, earthquake, rockfall, night);
2. compares **5 strategies** – enter now · monitored entry (lookout + SmartSlope tilt alarm) · wait for the slope to stabilise · clear now · keep closed until daylight – with people saved (survival falls over time), responder risk, road-closure hours and shortages; strategies that are unsafe or pointless are blocked with the reason;
3. **recommends** the lowest-harm plan and explains why (score = 100 × (people not saved + responders hurt) + 2 × closure hours × traffic + shortage penalty);
4. picks the **safest approach** end (avoids blocked ends, the downhill side in floods, low ground in a tsunami), staging distance, lookout, escape route and stop-work triggers;
5. writes a **timeline plan** (T+0 close both ends … reopen after JKR inspection), adds **hazard-specific** teams/equipment (boats, structural USAR, crane, fire engines, rock scaling …) and shows **what happens if nobody acts**.

Typical results: stable slope + people trapped → *enter now*; raining + unstable → *monitored entry*; the same **without SmartSlope → wait** (no live tilt alarm to warn the crew); nobody trapped in heavy rain → *wait, then clear*; tsunami → *wait for the all-clear*. In 3D the excavators, lorries, arrows, staging ring and lookout appear on the recommended side.

### Public alert, CAP v1.2 and explainable AI (status card → 🧠 / 📢 box)

- **Language:** English, Bahasa Melayu or 中文. The alert text, the CAP file and the 🔊 voice use the chosen language (tick *auto* to announce every new WARNING / HIGH RISK).
- **⤓ CAP XML / JSON:** an OASIS Common Alerting Protocol 1.2 message with one `<info>` block per language, urgency / severity / certainty, sensor values as parameters and the runout fan as `<polygon>`. Status is *Exercise* during simulation, *Test* in demo data and *Actual* only for live data.
- **Why is the risk at this level?** – each input's share of the "risk pressure" (how close it is to its threshold). Rule-based attribution, not SHAP.
- **Forecast band:** ŷ ± 1.96 × validation RMSE. **Drift check:** forecasts made 10 minutes ago vs what the tilt sensor measured, compared with a "no change" guess.
- **Barrier marker:** dashed amber = command sent, waiting for the ESP32 to confirm; solid red = ESP32 reported the barrier closed.
- **Views:** 🚗 Driver, 🛸 Drone, 📷 ESP32-CAM, ⇆ Photo/twin wipe (drag the slider to compare the real photo with the twin from the same angle), ◎ sensor coverage zones.

### Map, AR, community reports, privacy, firmware

- **Map** (`web/engineering/gis.html`): opens at the Tanjung Bungah station. *Runout fan & impact* draws the debris fan (travel-angle model) for the soil wetness and FoS you enter and lists the infrastructure at risk. Set the real bearing, slope height and road offset in `web/engineering/runout.js`.
- **AR**: twin → 📱 *AR on phone* shows a QR code. Needs HTTPS (Firebase Hosting / Vercel / GitHub Pages, or `cloudflared tunnel`). Android Chrome places the hillside on the table; the phone shows the live status from Supabase; iPhone opens the model in Quick Look.
- **Community reports**: run `sql/19_public_hazard_reports.sql`; the public status page gets a trilingual *Report a hazard* form. Operators read them in Supabase (`smartslope_public_reports`).
- **Privacy**: start the bridge with `$env:PRIVACY_BLUR = '1'` – stored photos have the road blurred (calibrated road polygon, else the bottom 35%).
- **Firmware**: `firmware/SmartSlopeAdaptive.h` + `ADAPTIVE_SAMPLING_AND_DRIFT.md`.

## 4f. v13 – one lab, AI rescue adviser, new models, impact, report and public mode

**Lab ⇄ 3D twin are linked.** The Flutter *Prevention & Rescue Lab* and the twin's 🚑 Response tab share the same settings
(scenario, SmartSlope ON/OFF, layers, traffic, speed, pedestrians, trapped, resources, passable ends) **and the same incident
context** (wetness, tilt, FoS, level, hazards). Change either one → the other follows, and both show the same numbers
(e.g. 2.2 / 0.2). The banner "🔗 Linked to the 3D twin" confirms it.

**🤖 AI rescue adviser (Gemini).** Button in both places. The rule engine ranks the options; Gemini (server-side Edge Function
`smartslope-rescue-ai`) picks the best *allowed* option, orders the steps for the fastest safe access, lists extra risks and
resources, and summarises in EN/BM/中文. If the AI ever picks a strategy the safety rules blocked, the function overrides it.
Deploy once:
```
supabase functions deploy smartslope-rescue-ai --no-verify-jwt
supabase secrets set GROQ_API_KEY=your-groq-key        # same key as smartslope-ai-analysis; optional backup: GEMINI_API_KEY
```
(Uses withSupabase auth:'user' like smartslope-weather, so only signed-in users can call it.)

**🧠 Models (AI Insights page + twin → Explainable AI).** Kalman filter (smooth tilt + creep velocity), Fukuzono
inverse-velocity time-to-failure (only when the slope is accelerating with a good fit; ⏱ badge over the slope),
trained gradient-boosted trees, and an inverse-variance **ensemble**. Every model is scored live against the reading
10 minutes later, next to the "no change" baseline. Train the GBDT on your data (same flags as train_mlr.py):
```
py python/train_gbdt.py Raw_Sensor_Data_Landslide_Monitoring.xlsx --sheet RawData --timeseries --group Name ^
   --tilt-from-xy "Rotation X,Rotation Y" --rename "Date=created_at,Soil20cm=soil_pct,Raindrop=rain_pct,Vibration=vib_last_60s" ^
   --max-change 3 --output web/engineering/models/gbdt_model.json
```
It proves the exported JSON reproduces scikit-learn, writes `models/manifest.json`, and tells you honestly whether it beats
the baseline and the MLR. The camera bridge now also stores **SSIM** vs the dry reference (`ssim_vs_baseline`).

**💰🌱💧 Impact (both places).** Cost-benefit in RM (MIROS casualty values, closure/detour, operations), benefit-cost ratio,
carbon (excavators, lorries, detour traffic vs a preventive sandbag + tarpaulin response), and **drainage health** – the
moisture decay time after rain; slow drainage raises a *"Clogged subsoil drain / longkang"* maintenance ticket.

**📄 JKR / MBPP inspection report.** Response tab → 📄 (or the Flutter button). Opens a printable A4 report: status,
FoS and sensor charts, evidence photo, life safety, decision table + plan, AI advice, manifest, civil repair works,
drainage ticket, cost and carbon, CAP v1.2 log, limitations, signatures → *Print → Save as PDF*.

**🚗 Commuter mode** (`public_status.html`, also linked from the Visitor page): CLEAR / CAUTION / CLOSED in EN/BM/中文,
stale data never shows CLEAR, share to WhatsApp / Waze / Telegram, report a hazard **with a photo** (EXIF/GPS removed in
the browser, private bucket, upload-only). Run `sql/21_public_report_photos.sql`, then
`python python/public_report_analyzer.py` – Gemini checks each photo; consistent reports appear in the lab's
"Incident detected" box as *citizen photo* evidence (advisory, never an automatic alarm).

**3D additions:** vetiver grass bio-engineering (+3 kPa root cohesion, −10% infiltration; Mitigation tab), weep holes
discharging water when the slope is saturated, guardrail damage when a long runout crosses the road, ambulances with
flashing light bars, lorries shuttling debris, excavators that keep facing the chosen approach side. Orbit / zoom with the
mouse was already built in (drag = rotate, wheel = zoom, right-drag = pan).

## 4g. v14 – two tabs (verified twin · public-report map) and live AI CCTV

**Design rule:** Tab 1 (3D twin) shows only what SmartSlope measures, plus public evidence that an operator has
verified. Tab 2 (Public reports map) holds every citizen report and the triage workflow. Public reports can raise
**WARNING** at most; **HIGH RISK, the barrier and the siren come only from the ESP32 sensors / station camera.**
The live CCTV is an advisory sensor and never closes the road by itself.

### Setup (once)
1. Supabase SQL editor: run `sql/22_report_triage_and_snapshots.sql` (after 19 and 21). It is safe to re-run.
2. Keep `python/public_report_analyzer.py` running (same variables as before). It now also stores a photo
   fingerprint (dHash) and links forwarded copies of the same photo (`duplicate_of`).
3. Live CCTV: flash `firmware/CameraStream/CameraStream.ino` to the ESP32-CAM (put your Wi-Fi in the two
   constants), then type `http://<camera-ip>:81/stream` in the CCTV panel and press **Connect**.
   Open the app over **http on the same LAN** – an https page cannot show an http camera (mixed content).
   No camera? Press **Demo**: a synthetic scene with *scripted* boxes, clearly labelled, never stored as evidence.

### Tab 2 – Public reports map (new nav item)
| Feature | How it works |
|---|---|
| Zones | inner danger zone = max(35 m, run-out length) · outer corridor 250 m · run-out fan |
| Clusters | reports < 30 m and < 20 min apart → one pin with count, devices, radius, % AI-consistent. *Apply to all in cluster* is opt-in |
| Duplicates | dHash Hamming ≤ 6 → "same photo as N other report(s)"; a forwarded photo never counts as a 2nd witness |
| Escalation (WARNING only) | ≥ 2 AI-consistent reports from ≥ 2 non-muted devices, inner zone, < 30 min, GPS ≤ 50 m or a pin placed by the reporter, **and** a matching sensor: water/mud → rain ≥ 55 or soil ≥ 80; crack/wall/tree/rock → tilt ≥ 2° or vibration ≥ 40. Or 1 verified report + matching sensor |
| Triage | **V** verify · **D** dismiss · **U** duplicate · **P** patrol · **R** resolved · **J/K** next/prev · Esc. Hazard tag chips drive the twin and the rescue plan |
| Patrol | WhatsApp field ticket with Google Maps navigation and a 24 h photo link; pin pulses blue |
| Evidence | citizen photo beside the ESP32-CAM frame captured nearest after the report |
| Layers | satellite · terrain shading · drains & culverts (illustrative – survey and replace) · Bomba / police stations with ETA |
| Ageing | unverified reports fade over 30 min and leave the map after 24 h; verified stay until Resolved |
| Accountability | every status change → `smartslope_report_audit` (trigger). The reviewer and time are stamped by the database from the signed-in operator – the browser cannot fake them |
| Trust | per hashed device: verified / dismissed counts; muted after ≥ 2 dismissals (and more dismissals than verifications) |

### Public page (`web/public_status.html`)
* One report per phone per 10 min (the device ID is a random value kept on the phone; only its SHA-256 is sent).
* If GPS accuracy is worse than 50 m, the reporter must drag or tap the pin before sending (`location_source = pin`).
* **My reports** shows the live status of the reporter's own tickets (Received → Being checked → Confirmed →
  Patrol on the way → Resolved) in EN / BM / 中文 – through `smartslope_report_status(ticket)`, nothing else.

### Tab 1 – 3D twin additions
* Badge "📸 N unverified public reports nearby · ✅ M verified – open map" → opens Tab 2 on the top report.
  It turns amber with "⚠️ WARNING advisory" when the escalation rule fires.
* Verified reports appear as green evidence cards with the photo at the tagged spot; the rescue plan adds the
  matching step and equipment (drain jetter, structural engineer, chainsaw crew, sweeper, tarpaulin, scaling
  team, pumps). Fallen tree / slope crack / rockfall / flooding become incident hazards.
* Section view = X-ray: water table inside the slip mass and shear arrows coloured by FoS (τ/τf = 1/FoS).
* 📹 chip: live CCTV vehicles / people in the road danger zone. During an incident they feed the
  people-at-risk estimate (vehicles × 1.5 + people).
* The inspection report (PDF) now carries the 3D twin snapshot (3b), verified field evidence (3c) and the CCTV
  counts (3d).

### Live AI CCTV (Digital Twin page, right of the 3D twin)
* ESP32-CAM MJPEG → TensorFlow.js COCO-SSD in the browser. Only car, truck, bus, motorcycle, bicycle and person,
  score ≥ 0.55 (so false labels such as "cell phone" are ignored). Red box = tyres / feet inside the road
  danger zone, yellow = outside. Counts are the median of the last 3 analyses.
* Slope ROI against a **locked baseline** (press 🔒 once in dry daylight): darkening (wetness) corrected for
  lighting, texture change (1 − normalised cross-correlation), light ratio. Flags need 3 analyses in a row and
  are switched off when the light changes too much or it is too dark.
* Edit ROI: drag the corners; saved in the browser. Snapshot downloads the annotated frame.
* Watchdog: no new frame for 8 s → reconnect (2, 4, 8, 15 s back-off) → OFFLINE after 3 tries, keeps retrying.
* **HIGH RISK evidence:** when the sensors (or the live twin – never a simulation) go HIGH RISK, the annotated
  frame is uploaded once per episode to the private bucket `smartslope-incident-snapshots` and logged in
  `smartslope_incident_snapshots` (≤ 1 per 10 min, episode ends after 2 min below HIGH RISK, 3 retries).
  The ☁ button stores a frame manually. Operators only.

### CCTV sources (v14.1)
| Source | What it is | Real AI? | Used for decisions / evidence? |
|---|---|---|---|
| ESP32-CAM stream | the station camera, `http://<ip>:81/stream` | yes (COCO-SSD) | yes |
| Laptop webcam | test the real AI without hardware – stand in front of it | yes | no (marked TEST) |
| Video file | any clip, e.g. traffic filmed on a phone | yes | no (marked TEST) |
| Demo – 3D twin camera | a virtual ESP32-CAM inside the 3D twin: same position, same world – rain, landslide, cars stopping all appear | twin ground truth | no |

* The webcam needs `http://localhost:<port>` (or https) – browsers block cameras on other http addresses.
* With a live ESP32-CAM the 3D twin mirrors it: it shows as many vehicles as the camera sees, vehicles in the
  danger zone glow red, and *Environment → Auto* follows the camera's light (day / dusk / night).
* ⛶ opens the CCTV full screen. The **Live situation** card (Digital Twin page) combines sensors, twin, CCTV
  and public reports with what the operator should do now.

### CCTV → incident → 3D twin (v14.5)
The live CCTV (station camera only – not demo / webcam / video tests) recognises incidents and the twin treats them
as observed incidents (WARNING advisory, never HIGH RISK on its own) and can replay them in 3D:

| CCTV observes (needs ~3 s, 3 analyses in a row) | How | Twin incident |
|---|---|---|
| Landslide / slope movement | slope texture vs locked baseline (1 − NCC ≥ 0.25) | slide |
| Flood on the road | ≥ 30 % of road cells turned muddy-brown | flood |
| Debris / rocks on the road | ≥ 10 % of road cells changed (vehicle / person boxes excluded, light-corrected) | rockfall |
| Fallen tree on the road | same, and the changed cells are leaf-green | fallen_tree |
| Fire on the hillside | ≥ 3 % of slope cells flame-coloured (slope-change alarm paused while burning) | wildfire |
| Earthquake | whole picture moves between frames (fine grid) in 3 of 5 analyses **and** vibration sensor ≥ 40/60 s | earthquake |
| Wet slope | slope darker than background vs baseline ≥ 30 % | wetness advisory |

* A red **📹 OBSERVED: …** banner appears on the video; the twin's 📹 chip names the incident – **click it** to
  open the rescue plan and replay exactly that incident in 3D (*Simulate the real incident*), with the CCTV's
  people / vehicle counts.
* Shaking without the vibration sensor = "wind or a passing lorry" – not an earthquake.
* Texture flags are paused while the picture shakes, and wait for the camera to settle.

### Everything the CCTV sees → the 3D twin (v14.6)
| In the picture | In the 3D twin |
|---|---|
| car, motorcycle, bicycle / truck, bus | the same number of traffic vehicles by type (lorry models for trucks / buses); in-zone vehicles glow red |
| people | the same number of people beside the road ("Camera counted: …") |
| dog, cat, bird, cow, horse, sheep, elephant, bear (COCO-SSD) | 3D animals with a label; in the danger zone they stand on the carriageway; "animal on the road – warn drivers" in the plan (the barrier is not closed for animals) |
| weather: clear · cloudy · rain · heavy rain · fog · night | rain streaks / clouds / fog in the 3D scene, night lighting (Environment → Auto); rain plate stays the measurement |
| landslide · flood · rocks · fallen tree · fire · earthquake | the incident in the 3D scene + the plan + ▶ 3D replay |

Fog and night pause the texture-based alarms (the camera cannot see well); fire pauses the slope-change alarm;
shake = the whole picture moving (flicker of flames or rain is not a shake). No monkey class exists in COCO-SSD.

### CCTV ↔ 3D twin: selective mirroring + corroborated escalation (v14.9)
| CCTV event | 3D twin | Level |
|---|---|---|
| Vehicles / people / animals **inside** the danger zone | mirrored live (same count, red glow, stop at the closed barrier) | – |
| Traffic, people outside the zone; glare, light changes, AI "clear" | **log only** (📋 in the CCTV) – not drawn | – |
| Slope shift / mud runoff, CCTV only | wet mud terrain, cracks, first slump of the slope + "CCTV ALERT" banner | **WARNING** |
| Slope shift + a matching sensor (tilt ≥ 2°, vibration ≥ 40, soil ≥ 80 or rain ≥ 55) | **full 3D collapse**, twin barrier closed, red light, siren | **HIGH RISK** |
| Flood (pixels or 🧠 AI) alone / + rain ≥ 55 or soil ≥ 80 | water on the road / + barrier, siren | WARNING / **HIGH RISK** |
| Rocks · fallen tree alone / + vibration, tilt or rain | in 3D / + barrier, siren | WARNING / **HIGH RISK** |
| Shaking + vibration ≥ 40 | earthquake | **HIGH RISK** |
| Fire | in 3D (no matching sensor) | WARNING |
| Heavy rain, fog, night (CCTV) | rain, fog, night lighting in 3D | – |

* The **physical** barrier and siren stay under the ESP32's own firmware interlock (it acts on its own sensors; the
  command endpoint does not drive outputs). The twin shows "command sent – awaiting ESP32 confirmation".
* At HIGH RISK the annotated CCTV frame is stored automatically (Supabase Storage, once per episode).
* 🧠 AI: the function asks Groq which models your key can use and picks a vision model. If it still fails,
  set the model you use for the photo analyzer: `supabase secrets set GROQ_VISION_MODEL=<model id>`.

### 🧠 CCTV AI scene check (v14.7) – any picture, no baseline needed
The pixel rules compare the camera with its own dry baseline. The **AI check** sends one frame to a vision model
(Groq Llama-4 / Qwen vision, Gemini as backup) through `supabase/functions/smartslope-cctv-vision` and gets the same
answer format as the station camera AI: situation (flood, landslide, rockfall, fallen tree, wildfire, road collapse,
earthquake damage, debris flow, tsunami), confidence, people / people in water, vehicles, weather, one-line summary.
It understands grey flood water, people wading, collapsed roads – things pixel rules cannot.
* Deploy once: `supabase functions deploy smartslope-cctv-vision --no-verify-jwt` (uses the same GROQ_API_KEY /
  GEMINI_API_KEY secrets as smartslope-rescue-ai). Signed-in users only; keys never reach the browser.
* Runs: 🧠 AI button, ~8 s after the stream goes LIVE, on every new pixel alarm, when people / vehicles enter the
  danger zone, and every 5 min – never more than once per 30 s (free-tier friendly).
* The twin uses a fresh (≤ 5 min), not-low-confidence answer as a CCTV-observed incident (WARNING at most), shows it in
  the 3D scene, and ▶ replays it with the AI's people-in-water count. Demo frames are never sent.

### Fake ESP32-CAM (no hardware)
`python python/fake_esp32cam.py` (needs Pillow) behaves exactly like the real camera – same `/capture`, `/stream`
(MJPEG) and CORS header. Default picture: a real photo with people and motorbikes, so the real AI detects them.
* CCTV → **ESP32-CAM stream** → `http://localhost:8090/stream`; photo bridge → `CAMERA_CAPTURE_URL=http://localhost:8090/capture`.
* Control page `http://localhost:8090/`: 🌧 rain, ⛰ landslide, 🌊 flood, 🌍 earthquake, 🪨 rocks on road, 🌳 fallen tree, 🔥 fire, 🌫 fog, 🌙 night, ⏸ freeze 20 s (→ RECONNECTING), 🔌 camera off 25 s (→ OFFLINE → LIVE).
* For incident tests start it with `--source synthetic` (dry grey road): the default photo already shows a flood.
* Other pictures: `--source webcam`, `--source video --file clip.mp4` (both need `pip install opencv-python`), `--source synthetic`.
* `--no-cors` reproduces a camera without the CORS header (→ "view only"). `--port 8095` if 8090 is taken.

### How to test v14
1. `node --test test/*.cjs` → 75 pass. `flutter test test/report_triage_test.dart` (Dart copy of the rule).
2. CCTV without hardware: open `engineering/cctv.html?demo` – after ~30 s the scripted scar triggers
   *slope change* and the red boxes show vehicles in the zone.
3. Public page on a phone: send a report with location → check **My reports**; send a second within 10 min →
   "one report per 10 minutes".
4. Operator: Public reports tab → press V on the report → the twin badge shows ✅ 1 verified and the green card.

## 5. Presentation script

 (works without hardware)

1. **Overview.** Status card is WARNING because tilt is 3.7°. Open *Why this level?*.
2. **Camera demo → Dry.** The twin renders a baseline photo from the camera position, and the screen on the pole shows it.
3. **Camera demo → Rain.** The photo is darker and wet. The twin adds haze and rain and darkens the soil. The level stays WARNING because rain alone is not a closure.
4. **Camera demo → Flood.** HIGH RISK: the signal turns red, the barrier closes, cars stop and water covers the road.
5. **Camera demo → Landslide.** The slide animation runs and debris reaches the road. Click the 3D screen to show the evidence photo.
6. **Stop.** Then use the timeline to replay recorded readings. **Expert view** shows the engineering tools (Factor of Safety, subsurface view, GIS, AR).

Camera-demo photos carry a "DEMO" stamp and the label *"Scripted demo label (not an AI result)"*. The demo is disabled automatically while a real camera is reporting.

## 6. Go live with hardware

| Step | Guide |
|---|---|
| Camera bridge, private bucket, Realtime, Gemini key | `docs/guides/LIVE_CAMERA_SETUP.md` + `sql/16_live_camera.sql` |
| Operations, alerts, roles, device ingest token | `docs/guides/START_HERE_V4.md` + `sql/10…13` |
| Audit chain | `sql/17_evidence_chain.sql` |
| Camera regions / soil pins / gray reference | `web/engineering/calibrate.html` (see `docs/guides/START_ENGINEERING.md`) |
| Firmware: zero tilt, offline queue, actuator telemetry | `firmware/*.md` |
| Train models (MLR, edge motion, pressure PINN) | `README` sections in `docs/guides/` + `python/` |

## 7. Reliability built in

- **OFFLINE and FAULT** are explicit states and are never shown as NORMAL.
- **Camera freshness and safety:**
  - Photos older than 45 s are marked STALE and cannot start a closure.
  - Only a relevant clear photo can clear a closure.
- **Graphics safety:**
  - If an advanced shader fails on a device, the twin switches to simple materials automatically.
  - If the graphics driver resets, a **Reload** button appears.
- **Frame-rate watchdog:** on slow laptops the twin reduces grass density, shadow resolution and pixel ratio once, and shows **PERFORMANCE MODE**. Add `?quality=high` to the URL to disable this.
- **Demo isolation:**
  - The demo data stays fresh.
  - The camera demo never runs while a real camera reports.
  - Every simulated state is labelled.

## 8. Honest limits

- Terrain, strata and sensor positions are a representative design model, not a survey of your tray.
- Risk rules and thresholds are prototype values. Calibrate them in your bench tests.
- Factor of Safety and the PINN are classroom scenarios.
- MLR forecasts need your own trained model; until then the twin shows a labelled starter forecast.
- The twin's barrier and lights are virtual. Real actuator state comes only from device telemetry.
