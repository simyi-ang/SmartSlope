# SmartSlope engineering project

Start with [START_ENGINEERING.md](START_ENGINEERING.md) for this complete archive, camera calibration, cloud setup, optional hardware and demonstration controls. The following notes describe earlier releases.

# SmartSlope Flutter workspace

Start with **START_HERE_V8.md** for this release. The sections below describe earlier versions.

# SmartSlope — Integrated Flutter Web Upgrade (December 2026)

**A complete Flutter Web source package for your existing Android Studio SmartSlope project.** It builds on the latest incident/media code but **uses the user's newer `SmartSlope 3D Twin demo.html`** as `web/slope_twin.html`, not the old generic hill-and-pins model. It follows the lavender operational dashboard layout in `docs/requested_dashboard_style_reference.webp`, without using fake live statistics.

## Architectural truth — matches your proposal

- **ESP32-C6:** soil moisture, rain plate, MPU6050 (tilt + acceleration X/Y/Z), SW-420 vibration, DHT11 temperature/humidity; writes actual sensor records to `slope_readings` and actual physical actuator responses to `actuator_states` when firmware is updated.
- **Numerical AI:** Multiple Linear Regression trained on **real, completed controlled experiment runs**, predicts `tilt_deg` exactly **10 minutes ahead** using `soil_pct`, `rain_pct`, `tilt_deg` and `vib_last_60s`. The `python/train_mlr.py` script performs chronological train/held-out validation and computes MAE/RMSE against a no-change baseline. Deploy only **reviewed** models; the model will show **NOT TRAINED** beforehand.
- **Groq:** remains **experimental language-model explanation/classification**, not a replacement for MLR numerical forecasting, and never the only path to physical actuator operation.
- **Thresholds:** prototype example below 3° NORMAL / 3–5° WARNING / >=5° HIGH RISK; add contextual sensor checks but calibrate/validate in controlled lab tests. This is not field safety validation.
- **Emergency response:** ESP32 local rules run independently; if telemetry is absent, 3D UI displays **NOT REPORTED** rather than falsely asserting that lights/barriers physically operated. `OFFLINE` after 45 s; `FAULT` for essential missing channels.
- **3D engineering twin:** user's latest Three.js model: slope, crest, berm, road, sensor network, rain/tilt animation, DHT11, MPU6050 X/Y/Z, chronological replay, clickable real event-ID markers, incident photo/video access. Model shape and sensor/event pin positions are **illustrative**, not measured geometry.
- **Report:** polished multi-page A4 report with document reference, executive summary, sample table, validation metrics, actuator data, test results, media inventory, caveats and reviewer sign-off.
- **Non-production caveats:** no certified landslide prediction, geological Factor-of-Safety analysis, real-road controls or general-public camera streaming.

## What's in the project

| Flutter feature | Source |
|---|---|
| Updated authentication/navigation | `lib/main.dart` |
| Operations Center dashboard | `lib/command_dashboard_page.dart` |
| Interactive user's 3D engineering viewer | `web/slope_twin.html`, `lib/slope_twin_view.dart`, `lib/digital_twin_page.dart` |
| Real GPS map (requires fix + tile internet) | `web/gps_map.html`, `lib/gps_map_view.dart` |
| Sensor trends & comparison | `lib/monitoring_page.dart`, `lib/history_page.dart` |
| Risk incidents, real photos, MP4/WebM | `lib/alerts_page.dart`, `lib/incident_evidence_dialog.dart`, `lib/incident_evidence_service.dart` |
| Before/after photo slider | `lib/incident_evidence_dialog.dart` |
| MLR metrics/predicted vs actual | `lib/prediction_panel.dart` |
| AI explanation and demonstration decision rule | `lib/ai_insights_page.dart`, `lib/ai_engine.dart` |
| Professional report & PDF export | `lib/report_center_page.dart` |
| Controlled experiment & 7 test evidence screens | `lib/operations_lab_page.dart` |
| Read-only visitor synthetic demo (no private data) | `lib/visitor_demo_page.dart` |
| Project SQL additive migrations | `sql/` |
| Train actual MLR & generate SQL model row | `python/train_mlr.py` |
| Server-persisted forecast and matching actual result | `supabase/functions/smartslope-mlr-predict/index.ts` |
| Existing Groq Edge Function code | `supabase/functions/smartslope-ai-analysis/index.ts` |

## Installation in Android Studio — recommended path

1. **Back up your current SmartSlope folder.** Do not replace the teammate's Supabase project or delete its readings.
2. Open your existing Flutter project's root folder (the directory containing `pubspec.yaml`).
3. Copy **all `lib/` source files** from this package into the existing project's `lib/`. Copy **`web/slope_twin.html` and `web/gps_map.html`** into `web/` — **keep your existing `web/index.html`**. The one in this ZIP is provided for a new Flutter web scaffold only.
4. Run:

   ```sh
   flutter pub add supabase_flutter fl_chart pdf printing
   flutter pub get
   flutter analyze
   flutter run -d chrome
   ```

5. SQL Editor: if you have not already run the earlier migrations, run **`sql/01_ai_risk_assessments.sql`** and **`sql/03_accelerometer_and_incident_media.sql`** before **`sql/08_operations_prediction_tests.sql`**. The new SQL creates model, prediction, experiment, actuator and test-evidence tables. It is additive; doesn't alter existing `slope_readings` values or event rows. Do not run `sql/02_schedule_ai_every_3_minutes_template.sql` again if its Cron job already exists.
6. Deploy `supabase/functions/smartslope-mlr-predict/index.ts` as **`smartslope-mlr-predict`**. Configure its authenticated Edge Function access according to the code comments, and run on logged-in users only. **Do not deploy MLR forecasting as working until trained coefficients are stored and tests pass.**
7. Set the regular ESP32 firmware to **actually upload the accelerometer fields** and (separately) insert actuator telemetry through your secure device backend; merely creating the fields does not produce data.
8. To use camera recording, register an **actual tested ESP32-CAM address** in `camera_info`, or use secure saved recordings. The public HTTPS site cannot directly embed a plain HTTP local camera stream. Existing `high_risk_photos` and private `incident_media` are supported.
9. Test Dashboard, 3D Twin, Monitoring, Alerts, AI Insights and Reports. The 3D twin still opens offline; risk is not shown as safe if sensor data is stale.

### For a fresh Flutter Web scaffold

If you do **not** already have a Flutter app, create a new Flutter Web project (or run `flutter create . --platforms=web` in a copy of this folder), then use the package's `pubspec.yaml` and assets. This package is source-complete for the web app but **does not include Flutter SDK-generated platform folders or a locked package resolution**; those are created locally by Flutter. Flutter Web is required due to `dart:html` platform views for 3D/video.

## How to get a real 10-minute forecast

1. Connect the ESP32-C6 and MPU6050, calibrate sensors and collect timestamped readings.
2. Open **Reports → 10-Min Experiments**, enter a controlled scenario, and click **Start real 10-minute run**. This stores t=0 readings and the exact target time.
3. After t+10, choose **Match actual t+10**. The screen finds an **actual recorded tilt** in the next 60 seconds. It does **not** invent the value if no sample exists.
4. Use **Download completed training CSV** in Reports → 10-Min Experiments, or export completed `experiment_runs` records from Supabase (at least 20 valid runs).
5. Run:

   ```sh
   python -m pip install pandas numpy scikit-learn
   python python/train_mlr.py completed_experiment_runs.csv --version mlr-lab-v1
   ```

6. This creates `mlr_model.json` and `mlr_model.sql`. Review coefficients and metrics; execute the generated SQL in the admin's SQL Editor, then **activate one validated model** by administratively marking it active. Do not claim model accuracy merely because it fits a training set.
7. Open **AI Insights → 10-minute Tilt Prediction → Generate verified model forecast**. A fresh full set of sensor readings is required; the server stores the prediction. After the target time, invoke the function again to match real tilt to the forecast. Its holdout MAE/RMSE are shown next to the baseline.
8. Groq's separate Edge Function may continue to explain the sensor patterns; numerical forecasts come only from the fitted MLR coefficients.

## Show examiners the proposal's 7 tests

Under **Reports → 7 Validation Tests**, log actual observations for: dry stable model; simulated rain; tilt/vibration; high-risk combination; warning-level case; Wi-Fi/backend loss; missing sensor. Mark pass/fail from observed hardware, enter warning-response latency if measured, and save records. These records appear in the professional PDF output.

## Dashboard while ESP32 is off

- 3D geometry still loads, rotates and zooms.
- Historical readings and incident records may be visible if RLS permits access.
- Camera feed is not claimed live if the camera is off/unconfigured.
- Real **actuator state is NOT REPORTED** unless recent values exist in `actuator_states`.
- AI stays pending/unavailable for old readings (no made-up scores).
- Visitor demonstration is visibly **SYNTHETIC** and never reads or writes private tables.

## Publication / access hardening checklist

- Before sharing the site publicly, review **all** RLS grants on `slope_readings`, `camera_info`, `high_risk_photos`, `incident_media`, `mlr_models`, `test_evidence`, etc. The supplied classroom policies permit all authenticated prototype users, which is **not adequate for a broader multi-school service**. Use team membership/roles and an admin-only training/deployment workflow.
- Review `sql/07_harden_camera_anonymous_access_optional.sql` with the owner; do not expose live camera IPs to `anon` users. Use private Storage, signed URLs, retention rules, and permission/consent for any identifiable footage.
- Public visitors should use the **synthetic visitor demo** until a proper restricted published-data endpoint is designed; don't weaken RLS just for convenience.
- Keep `GROQ_API_KEY` in Supabase Edge Function secrets; Cron `smartslope_ai_cron_secret` must live in **Vault** (a different place). Never commit private `sb_secret_*` or service-role values into Flutter.
- For hosting: run `flutter build web --release` and publish **`build/web/`** on a TLS-supported static host such as Netlify/Vercel/Firebase Hosting. Register the production URL under Supabase Authentication redirect settings. Local camera MJPEG over HTTP will not embed in HTTPS; use authorized captured photos instead.
- Before real publication: add CSP, CORS, explicit access control, automated tests, performance monitoring, incident moderation and security review. This package is a **prototype implementation, not certified or proven production-grade**.

## Verification performed here

- Compared the final package's source with the provided proposal and desired dashboard reference.
- Ensured the newer user-supplied 3D model is in the bundle, with added DHT11, accelerometer axes and incident-ID pins.
- Checked the 3D JavaScript module syntax, the bundled Python script syntax, file presence, SQL/additive structure, and archives.
- **Not** compiled with Flutter or deployed to your teammate's Supabase project in this environment; you must run `flutter analyze`, `flutter test`, manual browser tests and actual sensor/actuator experiments locally. This package does not automatically configure your teammates' hardware or host the website.
