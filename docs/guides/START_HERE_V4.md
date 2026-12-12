# SmartSlope v4.0 — Real-time Operations and 3D Monitoring Upgrade

**For your existing Android Studio SmartSlope project (`smartslope-01`).**
**Latest basis:** user-supplied v3.2 project (`SmartSlope_2026_v3.2(2).zip`), including the newer detailed Three.js prototype. This is **real code**, not screenshots used as a webpage. Mockup images describe the desired aesthetic, NOT current data or guaranteed pixel-perfect rendering.

## A. The safe installation path (start here)

1. Back up `C:\Users\User\StudioProjects\SmartSlope` (including `.env`, any local configuration, and your ESP32 firmware). **Do not delete the existing Supabase tables.**
2. Copy all ZIP `lib/*.dart` into existing project `lib/`. Copy `web/slope_twin.html`, `web/gps_map.html`, `web/public_status.html` into `web/`. Keep your existing `web/index.html` and Flutter-generated platform files. Copy `pubspec.yaml` only after reviewing existing dependencies; add the ZIP's listed dependencies individually if you have extras.
3. From Android Studio Terminal/PowerShell, run:
   ```powershell
   flutter pub get
   flutter analyze
   flutter test
   flutter run -d chrome
   ```
   If a `flutter run` is stuck, press Ctrl+C. Compile errors are NOT automatically solved by overwriting `analysis_options.yaml`; fix each error at its source. This environment did not include the Flutter SDK, so we could not run `flutter analyze` ourselves.
4. Test the dashboard with your historical Supabase rows. Your ESP32 and camera can remain switched off for UI tests: data older than 45 seconds MUST appear as **OFFLINE**, and missing `tilt_deg` MUST appear **FAULT/Unavailable**. Missing data is never replaced with fake 0.50° values.
5. For the extra operator features, an authorized Supabase administrator first reviews and runs existing additive migrations **01 → 03 → 08** only if they have NOT been applied, then **`sql/10_operations_secure_additive.sql` once**. This makes no destructive changes to stored history; always have a Supabase backup and check compatibility first.
6. After migration, only the authorized project administrator assigns themself as `admin` using the UUID from **Authentication → Users**, not an email address. Run in SQL Editor (replace the example placeholder with actual UUID):
   ```sql
   INSERT INTO public.smartslope_roles (user_id, role)
   VALUES ('YOUR-AUTH-USER-UUID-HERE'::uuid, 'admin')
   ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role;
   ```
   This is highly privileged. Do not assign admin roles to anonymous or visitor accounts. Other signed-in users can be assigned `operator` or `viewer` by a project administrator.
7. Optionally run `sql/13_optional_realtime_publication.sql` after migration 10 for immediate RLS-scoped operator-case updates (if your Supabase Realtime publication exists). Historical dashboard records continue to load without this.
8. Run `sql/12_verify_v4_read_only.sql` to check table/cron state. Verify RLS SELECT for the signed-in user on `slope_readings`, `gps_logs`, `ai_risk_assessments`, `warning_events`, `high_risk_events`, `camera_info`, relevant media and existing model tables.

## B. What you get immediately after merging the Flutter files

| Area | Implemented source | Data fidelity |
|---|---|---|
| Dashboard | `lib/command_dashboard_page.dart` | Actual logged sensor events and device data; 40s supplemental refresh; snapshot is never promoted to "live" if stale |
| 3D Twin | `lib/digital_twin_page.dart`, `lib/slope_twin_view.dart`, `web/slope_twin.html` | Your newer actual miniature-road engineering model, clickable sensors/events with source ID and readings, evidence links, live/history replay; risk overlay, geometry, pin coordinates and what-if scenarios are **illustrations**, NOT calibrated landslide-spread/affected-area predictions |
| Sensor Monitoring | `lib/monitoring_page.dart` | Real soil/rain **percent**, SW-420 **counts/60s**, tilt **degrees**, accel **g**, DHT11 °C/%RH. Neat charts with timestamp space and unavailable states; no fictitious mm/h or displacement speed |
| Alerts | `lib/alerts_page.dart`, `lib/smartslope_operations.dart` | New auditable acknowledge/assign/note/close/escalate workflow; historical events remain; notifications have actual queued/sent/failed states |
| AI Insights | `lib/ai_insights_page.dart`, existing prediction service | MLR 10-minute forecasts need validated model + current tilt + real t+10 follow-up; Groq only explains observations; no fabricated accuracy/confidence |
| Reports | `lib/report_center_page.dart`, `lib/operations_lab_page.dart` | A4 PDF with available real data, incident outcomes, notifications, calibration records, 7 validation tests, and evidence inventory; unperformed tests remain unperformed |
| Sensor calibration & tests | `lib/sensor_calibration_page.dart` | Physical reference readings logged with identity + time; admin-only threshold change audit; safe output TEST command queued, not claimed performed without hardware confirmation |
| Rain pre-warning | `lib/weather_pre_warning.dart`, `supabase/functions/smartslope-weather/index.ts` | Actual GPS-required Open-Meteo rainfall forecast (mm), shown separately from rain-plate percent; no "slide probability" or certified landslide prediction |
| Read-only QR status | `web/public_status.html`, `smartslope_public_snapshot()` SQL | Disabled by default and never exposes GPS/camera/device command; designed for a demonstration, **not public emergency communications** |

## C. Optional live backend deployment (admin only)

### C1. Weather endpoint
- Deploy `supabase/functions/smartslope-weather/index.ts` under name **`smartslope-weather`**. With Supabase server helpers `withSupabase({ auth: 'user' })` it authenticates the signed-in user internally. Configure gateway JWT verification accordingly (function code/doc comments), enable a SELECT RLS policy for valid GPS, and test from a signed-in Flutter session. If no fresh GPS fix, the UI shows **Forecast unavailable**. Open-Meteo availability and noncommercial usage terms should be reviewed before broader hosting.

### C2. Notification delivery and five-minute escalation
- **Before sending real notifications:** harden device/event ingress. Existing anon ESP32 insert policies could allow spoofed alarms. Move ESP32 uploads to the authenticated device gateway (`smartslope-device-ingest`), verify, then remove the old anonymous insert grants/policies. Do this with your teammate; otherwise keep the operations worker **undeployed/unscheduled**.
- Create a Telegram bot, add it to a **consenting operator's private operations group**, and set Edge Function Secrets: `TELEGRAM_BOT_TOKEN`, `TELEGRAM_OPS_CHAT_ID`. Optionally configure Resend `RESEND_API_KEY`, `ALERT_EMAIL_FROM` (verified sender), `ALERT_EMAIL_TO` (authorized consenting operator email). Do not invent or share these values. No residents are contacted automatically by default.
- Deploy `supabase/functions/smartslope-operations-worker/index.ts` as **`smartslope-operations-worker`** with gateway JWT verification OFF but `withSupabase({auth:'secret'})` enforcing a **private sb_secret_… API key** through request `apikey`; this endpoint must NEVER be called by Flutter directly. Run `sql/11_operations_worker_schedule_optional.sql` only once after the existing **Vault secret `smartslope_ai_cron_secret`** (private Supabase key, **not** `GROQ_API_KEY`) is confirmed.
- The worker runs **once a minute**, sends to Telegram/email (at-least-once with retries), and flags HIGH_RISK cases not acknowledged after **five minutes**; notification delivery is not guaranteed instant, and provider `SENT` means provider acceptance, not human reading. A separate urgent push/webhook architecture is needed for truly instant delivery. Review audit+queue logs before any publicity.
- An operator can acknowledge/assign, add case notes, close with reason; rows in `smartslope_alert_audit` and `smartslope_notification_queue` persist evidence. The worker does not physically control any road equipment.

### C3. Secure ESP32-C6 uploads + local buffering
- Deploy `smartslope-device-ingest` from bundled Edge Function, gateway JWT verification OFF but **strong 24+-character `SMARTSLOPE_DEVICE_TOKEN`** (random token generated by admin). Keep token in ESP32 firmware and Edge Function Secrets; never in Dart, browser, or SQL. Protected Service-role access remains server-side.
- Integrate `firmware/SmartSlopeOfflineQueue.h` into the real teammate ESP32 firmware; it is a **reference queue library** not a flashed complete Arduino program. Stable sample ID and acquisition timestamp allow idempotent upsert on reconnect; no fake data. Test reboot/interruption, storage exhaustion, retries and flash write integrity. **LittleFS mount failure no longer auto-formats flash.**
- Firmware must actually read MPU6050 axes/tilt, configure local GPIO for 3-LED traffic lights, barrier servo, buzzer, voice. Cloud thresholds changes alone do not change firmware; local safety rules must be separately maintained.

### C4. Supervised admin actuator test
- Deploy **`smartslope-device-command`** with same secure device token. Admin Flutter UI queues short-lived requests, the ESP32 polls and explicitly ACKs/REJECTs after applying its **physical TEST-mode interlock**. Tests are not executed by Flutter or SQL alone. Read `firmware/DEVICE_COMMANDS_AND_BUFFERING.md` for the poll/ack protocol. NEVER use cloud commands to control real public-road barriers.

### C5. Public status/QR
- `smartslope_public_snapshot` exposes only sanitized device condition; default setting is `enabled=false`. After review, an administrator may opt in with `UPDATE public.smartslope_public_settings SET enabled=true WHERE device_id='smartslope-01';`. To keep this DB update admin-only, ordinary authenticated users have no write grants.
- Host `web/public_status.html` under an HTTPS project URL and print QR generated from the deployed URL. It is not a public emergency alert service, and no GPS, camera or personal information is on this page.

## D. Prediction training must be real, reproducible and measured

- Collect controlled 10-minute runs with starting moisture, rain plate %, vibration count, and **actual MPU6050 tilt**. After precisely ten minutes, pair with a real target tilt. Keep **whole experiment runs together** in chronological train/validation/test partitions (no train/test leakage); inspect results and compare MAE, RMSE to a **no-change baseline**. Do not train tilt prediction from examples that have `tilt_deg = NULL`.
- Use `Reports → 10-Min Experiments`, export the actual CSV, and run `python/train_mlr.py`. If no reviewed model yet, AI Insights must show **MODEL NOT TRAINED**, not made-up 92% forecast confidence or 0.51° predictions.
- The user's Mendeley experiments bundled with v3.2 are a separate dataset demonstration and not proof of device-specific calibrated forecasting. Model selection should be based on actual project experiment data and held-out testing. Groq can explain the result; it does **not** train MLR coefficients nor trigger a real-world evacuation.
- `slide spread probability`, affected area (m²), slide volume, road displacement and Factor of Safety are **out of assessed scope** without measured terrain/geology and an independently validated spatial model. An animated heatmap is an **illustrative scenario**, not an AI landslide map. More code does not make a fabricated safety claim valid.

## E. Acceptance test checklist

1. Flutter source: `flutter pub get`, `flutter analyze`, `flutter test`, `flutter run -d chrome`; run `flutter build web --release` for publication.
2. With sensors OFF: header shows OFFLINE; tilt NULL displays unavailable/FAULT; historic charts retain dates; no automatic high-risk actuation from Groq.
3. With sensor ON: a new `slope_readings.created_at` timestamp appears; dashboard + 3D read the same row; Supabase Realtime publication includes `slope_readings`, `ai_risk_assessments` and, optionally, `smartslope_alert_cases`. Fallback refresh covers permitted views.
4. Log a real HIGH_RISK event through **secured firmware**; exactly one case created with two operator notifications queued. Confirm delivery status in outbox; do not spam genuine recipients during tests.
5. Acknowledge, assign, note, close with reason. Unauthorized viewer RPC must fail; conflicting repeated ACK must fail; close before ACK must fail. Verify audit log actor and timestamps.
6. Leave one fresh high-risk case unacknowledged for five minutes and check **server-side** escalation; verify no escalation of historic backfilled closed events.
7. Unplug Wi-Fi: local ESP32 rules still show valid fault/offline indication; actual readings buffered/replayed with stable IDs; no duplicate samples, with observed counts in the report.
8. Calibrate with physical references and check audit; threshold changes require actual admin and do not override local failsafes.
9. Admin output test only in safe supervised mode; cloud command expires; firmware sends measured delay or rejection. UI must not show successful physical actuation on mere queue creation.
10. Train MLR only after labeled runs; compare no-change baseline and test predictions 10min later; show MAE/RMSE in report. Do not invent results.
11. Generate real PDF and verify there are no label overlaps; all event photos come from authorized private storage; no actual camera stream in HTTPS without secured proxy.

## F. What has and has not been verified

**Static checks performed:** checked Dart delimiters/import file presence, checked Three.js with `node --check`, transpiled bundled TS functions with local TypeScript, checked Python script with `py_compile`. Checked archive integrity after generation. 

**Not verified in this environment:** Flutter compilation (`flutter` and `dart` SDK unavailable), Postgres migration execution on your teammate's project, Edge Function deployment, ESP32 firmware upload, connected camera playback, email/Telegram delivery, or remote production site functionality. Your source files are deliverable; real-time success and zero compile/runtime errors cannot honestly be guaranteed without your local build and hardware tests. Stop at each step if a test fails rather than running later migrations blindly.
