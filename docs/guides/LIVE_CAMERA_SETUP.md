# SmartSlope live ESP32-CAM

Run the following from the extracted SmartSlope project. Keep the existing camera firmware serving its verified JPEG snapshot URL. The capture bridge runs on one computer on the camera Wi-Fi. It requests a new JPEG automatically at the configured interval and publishes a private immutable object followed by a device-specific database event. Flutter subscribes to inserts and vision updates. Opening or uploading a photo manually is unnecessary.

## Set up once

1. Apply `sql/16_live_camera.sql` in the Supabase SQL Editor after the existing migrations, including SQL 10. It adds a private bucket, the camera event and baseline request tables, policies and Realtime publication membership. Use the same Supabase project as the Flutter app.
2. Use an existing signed-in SmartSlope **operator or admin** for the bridge (role in `smartslope_roles`). The viewer needs a signed-in account with read access. The migration is scoped to your existing `smartslope-01` device.
3. Test the camera snapshot URL in Chrome from the bridge PC. It must return a fresh JPEG. Keep the camera and bridge running. This setup uses the ESP32-CAM over Wi-Fi.
4. Install Python 3 and run the following in PowerShell from the project root. Replace example values. Keep camera login details and the Gemini API key on the bridge PC. Gemini receives the current JPEG and dry baseline for analysis.

```powershell
python -m pip install requests pillow
$env:CAMERA_CAPTURE_URL = 'http://YOUR-CAMERA-IP/capture'
$env:SUPABASE_URL = 'https://YOUR-PROJECT.supabase.co'
$env:SUPABASE_ANON_KEY = 'YOUR-PUBLISHABLE-OR-ANON-KEY'
$env:CAMERA_EMAIL = 'YOUR-OPERATOR-EMAIL'
$env:CAMERA_PASSWORD = [System.Net.NetworkCredential]::new('', (Read-Host 'SmartSlope operator password' -AsSecureString)).Password
$env:GEMINI_API_KEY = [System.Net.NetworkCredential]::new('', (Read-Host 'Gemini API key' -AsSecureString)).Password
# $env:GEMINI_MODEL = 'gemini-3.8-flash'   # optional – by default the newest Flash model your key can use is chosen
$env:CAPTURE_SECONDS = '10'
python python/live_camera_bridge.py
```

5. In another PowerShell window run `flutter run -d chrome`. Sign in and open **3D Twin → Live**. The Live camera card shows the capture time, image appearance, visual cues and the assessment time. You can close the browser and the bridge continues publishing. Stop capture with Ctrl+C in the bridge terminal. JPEGs accumulate in private storage while capture runs.

## What to test on the bench

- Start with the tray flat and dry. A fresh sensor sample (at most 45 seconds old), absolute tilt below 2° and soil below 35% qualify it for a dry reference; rain-wet or stored high-risk samples are excluded. If the MPU6050 is missing, photos and visual hazard detection still operate. Soil darkening and baseline-dependent shift detection wait for a reference. Calibration → **Re-capture dry camera baseline** requests the next eligible frame.
- Change the lighting. Confirm the photo timestamp advances, daylight intensity follows image brightness, and a dim frame with centre/corner brightness above 2.2 turns on the virtual camera spotlight. Low-contrast grey imagery produces a haze/rain illustration. Soil darkening uses the calibrated soil polygon and gray reference. Complete the camera calibration in START_ENGINEERING.md.
- Present clear flood or landslide evidence to the fixed camera. A fresh relevant Gemini classification of flood or slide closes the **virtual** road and displays HIGH RISK. A crack/shift alone requires absolute tilt ≥5°. Mud runoff alone requires rain plate ≥70% and vibration ≥80 counts/60 seconds. For these two combined rules the sensor and assessed frame must be within 15 seconds. Existing sensor-only rules continue to work.
- The last assessed frame may precede the latest displayed JPEG. Read both timestamps. Only fresh assessments (≤45 seconds old) can start a new photo response. A fresh relevant clear assessment without crack/shift or runoff clears a photo closure. Unknown, irrelevant, failed and stale assessments cannot clear it. A continuing sensor high-risk condition still controls the twin.
- Disconnect the camera. After 45 seconds the last frame is marked stale. Existing photo closures are held for the viewer session until a qualifying clear assessment. This latch is local to the viewer and is not a durable incident record.
- Replay/manual photo demonstrations and historical telemetry do not command the physical road equipment. Physical barrier and light confirmation require device telemetry. The update controls the Three.js barrier, traffic lights and vehicles only.
- Gemini processes one capture at a time on a background worker; intervening images still appear in Flutter. Without a working key, model quota or access to the configured model, pixel effects and sensor rules still operate but a camera-only hazard cannot be assessed. Choose a model available to your Gemini account with `GEMINI_MODEL`.
- Measure capture-to-display and capture-to-assessment on your own hotspot. The capture interval, network, model, quota and JPEG decode affect latency. Requests are issued at 10-second intervals by default. The 15 ms/250 ms/1.2 s figures are targets, not measured guarantees.

## Test the real pipeline without an ESP32-CAM

`python/fake_esp32_cam.py` pretends to be the camera: it serves any photo at a snapshot URL, and the normal bridge does the rest (upload to Storage → `camera_frames` row → Gemini judgement → Flutter → 3D twin). Nothing is typed into Supabase by hand.

```powershell
# window 1 – the fake camera (a single photo, or a folder: the newest photo in it is served)
python python/fake_esp32_cam.py C:\SmartSlope\test_photos
# window 2 – the normal bridge, pointed at the fake camera (other variables as above)
$env:CAMERA_CAPTURE_URL = 'http://127.0.0.1:8090/capture'
python python/live_camera_bridge.py
```

Copy a different photo into the folder to change what the "camera" sees; the next capture (every `CAPTURE_SECONDS`) uses it. Gemini decides the situation (several hazards at once go into `also`), so this also tests the AI prompt.
