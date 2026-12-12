# SmartSlope — Groq AI risk assessment + live 3D twin update

This update is designed for the teammate Supabase project and the **one known ESP32 device** `smartslope-01`.

## What is new

- **Automatic AI pipeline, once enabled with Supabase Cron:** query the most recent 20 `slope_readings` → Groq structured JSON risk analysis → server-side data-quality gate → save one row per newest reading in `ai_risk_assessments` → Flutter Realtime receives result → 3D hillside overlay changes colour.
- **One-click testing:** `AI Insights → Run AI Risk Assessment Now` invokes the *same* Edge Function with the signed-in user's Supabase JWT. It does not send fabricated sensor values.
- **Separate status fields:** `slope_readings.risk_level` remains the **ESP32/backend stored status**, while `ai_risk_assessments.risk_level` is the **experimental Groq AI assessment**. The code does not overwrite the device's risk or operate physical actuators.
- **Quality gate:** if *any* essential field is absent (including `tilt_deg`), latest data is stale (>5 minutes), sensor status isn't `OK`, or values are out of defined input bounds, the **displayed AI category becomes `INSUFFICIENT_DATA`**. Groq can still explain what is missing.
- **Live Digital Twin:** the model uses the latest readings for sensor pin labels; risk-coloured overlay is based on the latest **recent** AI result. Latest devices' new readings are flagged as awaiting next AI assessment. GPS coordinates and physical marker placement are **not inferred**.

## Install in this exact order

1. Back up your **existing** Flutter project and ask your teammate before changing their Supabase database/function. This update is additive; it does not alter `slope_readings` or delete rows.
2. **Supabase SQL Editor:** execute `sql/01_ai_risk_assessments.sql` in the **new** project `fvtlwwowqkgwfyohaolz`. Confirm the `ai_risk_assessments` table appears. It is read-only to Flutter clients, writable only through the Edge Function's server-side service role.
3. **Supabase Edge Functions > Secrets:** confirm the existing `GROQ_API_KEY` is present. **Never** paste the key into Flutter or Arduino.
4. **Edge Functions > smartslope-ai-analysis > Code:** replace `index.ts` with `supabase/functions/smartslope-ai-analysis/index.ts`, then deploy. Keep **Verify JWT OFF only for this function** because this implementation uses `withSupabase({auth:['user','secret']})` and validates caller JWTs or scheduled-job secret API keys inside the handler. Do not set `auth:'none'` or remove the wrapper.
5. **Flutter Web:** copy all supplied `lib/*.dart` files into the existing project's `lib` directory. Copy `web/slope_twin.html` into the existing `web/` directory (keep `web/index.html`). On Android Studio terminal: `flutter pub add supabase_flutter fl_chart`, `flutter pub get`, `flutter analyze`, `flutter run -d chrome`. Re-login using the new project's Supabase Auth account.
6. **Test manually first:** open AI Insights, click **Run AI Risk Assessment Now**. If the newest reading has `tilt_deg = null`, expect `INSUFFICIENT_DATA` (this is correct). Check new table:

```sql
SELECT id, device_id, latest_reading_id, risk_level, data_quality, explanation, evaluated_at
FROM public.ai_risk_assessments ORDER BY id DESC LIMIT 5;
```

7. **Optional fully automatic mode:** after manual testing succeeds, create a *private* Supabase secret API key for internal scheduled calls. Store it in Supabase **Vault** with name `smartslope_ai_cron_secret` (do **not** confuse this with the Groq key). Enable `pg_cron` and `pg_net`, then execute `sql/02_schedule_ai_every_3_minutes_template.sql`. The Cron job calls the Edge Function once every three minutes using the `apikey` secret header; `withSupabase` validates it in `auth:'secret'` mode. **Never use the publishable key** for the scheduled privileged call. Monitor `Cron → Jobs → History` and `Edge Functions → Logs`. Pause the job when you finish testing to avoid unnecessary free-tier usage. See [Supabase scheduling docs](https://supabase.com/docs/guides/functions/schedule-functions).

## How the 3D Digital Twin works

The 3D viewer at `web/slope_twin.html` is a **procedural demonstration hillside** built with Three.js and embedded into Flutter Web through `lib/slope_twin_view.dart` using an iframe/HTML platform view. It is a *visual twin* of the prototype's conceptual sensor layout, **not** a measured physical terrain reconstruction.

- Flutter subscribes to `public.slope_readings` for live sensors and `public.ai_risk_assessments` for Groq results. Supabase Auth + RLS must allow the user to SELECT each table.
- Flutter passes the newest readings and last AI result to the iframe using `postMessage` (same-origin). JavaScript updates the sensor labels and the risk-colour overlay.
- Overlay: green **NORMAL**, amber **WARNING**, red **HIGH_RISK**, grey **PENDING, STALE, or INSUFFICIENT_DATA**. Separate text preserves the older ESP32/backend stored risk.
- Drag to orbit, wheel to zoom, click sensor pins to inspect readings, toggle overlays. GPS fix in `gps_logs` is displayed in a separate panel; it does not reposition the illustrative terrain or markers.
- Latest ESP32 readings may arrive every 10 seconds, while AI runs every 3 minutes. The UI labels AI assessments as **last assessed** and indicates when newer readings have arrived.
- `camera_info` has a camera URL, but an HTTP ESP32-CAM live feed can be blocked from an HTTPS page by mixed-content/security rules. Use local same-network testing or a secured relay rather than exposing the camera publicly.

## What this implementation does *not* claim

1. It does **not** train a model on your dataset. Groq GPT-OSS 20B is a pre-trained language model giving experimental interpretations, not a validated landslide probability or 10-minute tilt forecast.
2. It does **not** automatically operate the barrier, pump, or warning buzzer from AI results. Maintain tested on-device fail-safe rules independently.
3. It does **not** infer GPS-sampled hillside geometry; the digital twin has illustrative terrain and pin positions only.
4. A successful compilation or database write is **not** evidence of physically reliable risk prediction. Validate with real, independent experimental runs and show measurement limitations in your report.

## Troubleshooting

- **No sensor readings:** ensure `slope_readings` has records for `smartslope-01` and a suitable authenticated `SELECT` RLS policy.
- **AI row missing:** run `sql/01_ai_risk_assessments.sql`, check authenticated read policy, deploy function, and check Edge Function logs.
- **401:** check login or scheduled private secret-key header. **403:** RLS read permission. **429:** Groq free-tier rate limit. **502:** Groq returned an error/unparseable response. **503:** missing server configuration.
- **AI says INSUFFICIENT_DATA:** inspect the latest `tilt_deg`, `sensor_status`, null fields, timestamp and calibration; your earlier records had `tilt_deg = null`.
- **3D viewer blank:** check the file is exactly `web/slope_twin.html`, restart Flutter, verify internet access to Three.js CDN, and check browser console for WebGL errors.
- **AI always PENDING:** the scheduling job has not been enabled, the latest analysis was older than five minutes, or Realtime permissions are missing. Manual button is available to test the function.

All files are provided as source code; **this environment has no Flutter/Dart or Supabase account access**, so end-to-end deployment must be tested in Android Studio/Supabase.
