# SmartSlope — Interactive 3D Incident & Real-Media Upgrade

**Designed for the existing Flutter Web project and teammate's Supabase database** (`smartslope-01`).

## What changed

- **Modern interactive 3D viewer:** Procedural Three.js terrain, sensor markers for soil/rain/vibration/MPU6050 tilt+accelerometer/camera, color-coded AI condition, and clickable incident markers (high-risk red, warning amber).
- **Click a marker:** Flutter opens a native evidence dialog showing the incident row from Supabase, latest real sensor values, associated high-risk photographs, privately stored recorded video, and buttons opening the camera's actual live stream/current snapshot.
- **Automatic event timeline:** The viewer loads the latest real rows from `high_risk_events` and `warning_events`, refreshes every 30 s, and displays up to six as 3D markers. These map to one prototype device. Marker **positions are illustrative**, NOT actual GPS points.
- **Accelerometer:** Adds optional `accel_x_g`, `accel_y_g`, `accel_z_g` columns to `slope_readings`, displays them in the Dashboard, Monitoring, Reports, 3D inspector, and includes them in the Groq input analysis. **The ESP32 must actually send these readings.** They remain `NULL` until firmware is updated.
- **Real media:** Supports your **existing** `high_risk_photos.image_url` (linked using `event_id`) and a new **private** `incident_media` table and Storage bucket for real JPG/PNG/WebP and MP4/WebM recordings. Signed URLs are valid for 15 minutes. A signed-in team user can click "Attach real photo or video" on an existing incident.
- **Sensor-off friendly:** You can open the 3D Digital Twin and existing event records even when there are zero readable current `slope_readings` rows. No readings or photos are fabricated.
- **Safety:** The AI colour is the latest **experimental Groq** result from `ai_risk_assessments`, never an independently verified landslide risk. The ESP32's stored risk is shown separately; it must run independent local rules for any actuator.

## Install (in order)

**0. Back up the project.** The ZIP is an **overlay/source update**: it intentionally contains the changed `lib/`, `web/`, SQL and Edge Function files, not a full Flutter SDK-generated app with platform folders. Do not delete `web/index.html` or overwrite your existing Android/iOS/Windows project files.

**1. Ask the Supabase project owner, then open SQL Editor:** Run `sql/03_accelerometer_and_incident_media.sql`. It only adds columns, a new table and private evidence bucket. It does not delete prior sensor records, event rows, or photos. This allows signed-in prototype team accounts to upload and read all one-device evidence; for real-world school deployments add per-member authorization.

**2. Optional existing-table SELECT grants:** If camera, event rows, or existing photos aren't visible to a logged-in Flutter user, review and run `sql/04_existing_media_read_policies_optional.sql` with your teammate. It adds authenticated SELECT policies to existing tables; it does not delete current `anon` policies, which should be separately audited. Check that your camera source is appropriately protected.

**3. Flutter Web:** Merge the ZIP's `lib/*.dart` into the project's `lib/` and copy `web/slope_twin.html` to `web/slope_twin.html`. Keep `web/index.html`. The app is **Flutter Web**, because the 3D viewer and video player use browser platform views. It won't compile as-is for Android/iOS without conditional web platform adapters.

**4. Flutter packages:** In your Android Studio terminal, run:

```sh
flutter pub add supabase_flutter fl_chart
flutter pub get
flutter analyze
flutter run -d chrome
```

**5. Optional Groq accelerometer update:** Only **after SQL 03 succeeds**, deploy the updated `supabase/functions/smartslope-ai-analysis/index.ts` to your existing `smartslope-ai-analysis` Edge Function. Keep your Groq secret in Edge Functions → Secrets, not in Flutter. The existing Supabase Cron schedule can keep invoking this same function name (no need to recreate it). The AI reads the latest 20 real readings; optional axes supplement the prompt. Missing core tilt data still forces the quality gate to INSUFFICIENT_DATA.

**6. Firmware:** Add MPU6050 readings to the existing ESP32 firmware. `firmware/MPU6050_integration_example.ino` is a standalone *integration snippet*, not a replacement for the team's full sensor/HTTP loop. Set correct SDA/SCL pins and physically calibrate the module before treating its tilt as meaningful. Adafruit reports acceleration in m/s²; the snippet converts to `g` (9.80665 m/s²).

**7. ESP32-CAM:** See `sql/06_register_camera_template.sql` for an example (intentionally commented out). Register real `stream_url` and `capture_url` in existing `camera_info` (your previous table had no rows). Camera must be on, reachable on the **same Wi-Fi** for local HTTP endpoints. Local HTTP streams may be blocked inside HTTPS web pages; the viewer opens these URLs separately rather than pretending to relay them. Never expose an unauthenticated camera directly to the public internet.

**8. Link actual evidence:**
- If your ESP32-CAM already wrote an image to `high_risk_photos` with an `event_id`, clicking that high-risk event will show the actual `image_url` if accessible.
- For a recorded video (or photo) saved on your laptop, open a real event from **3D Twin** or **Alerts**, choose **Attach real photo or video**, and select JPG/PNG/WebP/MP4/WebM (≤25 MB). The app uploads it to private Supabase Storage and creates an `incident_media` record for that event.
- There is **no automatic historical MP4 recording** from a normal MJPEG ESP32-CAM feed. To have automatic incident video, firmware/gateway/recording software must explicitly capture video and upload it when an event occurs.

## How the digital twin works

1. **Read**: Flutter subscribes to `slope_readings` and `ai_risk_assessments` via Supabase Realtime. Its 3D page also fetches `warning_events`, `high_risk_events`, `camera_info` and `gps_logs`.
2. **Draw**: `web/slope_twin.html` draws a terrain and illustrative sensor locations in Three.js. Flutter `slope_twin_view.dart` posts a small data packet into its iframe via same-origin `postMessage`.
3. **Select**: A click on a marker sends a `smartslope-select` message *back* to Flutter. Flutter opens `incident_evidence_dialog.dart` for that sensor/event, querying the **actual** event ID and media from Supabase.
4. **Play**: Images load from accessible `high_risk_photos.image_url` or signed private Storage URLs. Uploaded video is played using an HTML5 video player inside the Flutter Web dialog. For live ESP32-CAM video, click **Open live camera**.
5. **Refresh**: Live sensor numbers update when rows arrive; event pins refresh every 30 seconds. When the ESP32 is off, historical event/media views remain accessible if your account has permission.

## Known limitations / status

- Camera configuration has **no row** in your current project (based on your last query); no live camera image can display until it is configured and the hardware runs.
- The ESP32 is currently **not switched on**. Real-time readings and fresh Groq classifications will not appear until measurements resume.
- Existing `slope_readings` only has `tilt_deg` (may be null). After SQL, X/Y/Z acceleration columns exist but will be empty until uploaded from the actual MPU6050.
- Only `high_risk_photos` is linked to existing incident photos. Recorded videos need to be uploaded (or captured by a new recording workflow) into `incident_media`.
- There is just **one recorded device** `smartslope-01`, so 3D markers correspond to the same model. Never interpret their 3D placement as an actual mapped GPS location.
- The provided source has been checked for JavaScript syntax and file consistency, but Flutter compilation and live Supabase media permission tests are needed in your Android Studio/Supabase environment.

## Read-only verification

Run `sql/05_verify_incident_features_read_only.sql` to inspect schema, actual MPU6050 axis readings, media records, linked photos, and configured camera endpoints.

## Privacy and security

- Bucket `smartslope-evidence` is **private**. The sample policies let any **authenticated SmartSlope project user** read/upload prototype evidence. Restrict membership further before using real identifying footage.
- `image_url` in the legacy table may itself be public; the private bucket policy does not protect an external public URL.
- Store no secret/service-role/Groq credentials in Flutter or ESP32-CAM HTML endpoints.
- Avoid storing real people's images in the prototype without appropriate permission. Add retention/deletion, audit logging, and authorized roles before wider deployment.

**Anonymous camera access:** `sql/07_harden_camera_anonymous_access_optional.sql` contains intentionally commented-out SQL for removing the existing broad `anon` camera SELECT policy. Only the project owner should enable it after confirming authenticated reads work and any ESP32 dependencies.
