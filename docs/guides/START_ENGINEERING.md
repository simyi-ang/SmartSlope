# SmartSlope engineering twin

## Try the demonstration on Windows

Extract the whole ZIP. Open the SmartSlope folder containing pubspec.yaml. In PowerShell run:

```powershell
flutter pub get
flutter analyze
flutter run -d chrome
```

Open **3D Twin**, scroll the viewer's **Tools** menu and expand **Engineering controls**. Select **Demo · dry**, then **Demo · heavy rain**, **Demo · creep**, and **Demo · collapse**. Collapse should turn the virtual signal red, lower the barrier, stop approaching vehicles, release the soil fragments and launch a simulated survey. Use **Open last closure report** to view or print the captured frame. Return to **Live hardware** to resume telemetry. Cinematic bloom is optional. The dashboard preview is deliberately simpler.

For a first test with **no login, hardware or cloud connection**, run this from the extracted project and open the displayed local URL with the indicated page:

```powershell
python -m http.server 8080 --bind 127.0.0.1 --directory web
```

Open `http://127.0.0.1:8080/slope_twin.html`. This viewer generates labelled demo readings when opened alone. The GLB, renderer, physics, textures and forest lighting ship in the ZIP. Operating-system AR viewers, online maps and cloud vision may require connectivity.

## Live camera and firmware

Use **LIVE_CAMERA_SETUP.md** (same folder) for the camera LAN bridge, authenticated private bucket, Supabase Realtime and Gemini key setup. `sql/16_live_camera.sql` enables the photo pipeline. Apply `sql/17_evidence_chain.sql` after 08, 10 and 16 to enable hashing for newly recorded incidents, faults and closures. Existing deployments that already have migration 16 only need 17 for the audit addition. This package includes the project's existing Supabase Edge Functions. The new camera processing runs on the bridge PC. No changes were applied to a hosted Supabase project or an ESP32.

- Upload one real test photo through **Photo demo** to test the existing manual illustrative workspace. To test the automatic camera path, present a printed scene to the fixed camera or use the local JPEG test server below. Gemini classifies imagery into a supported scene. The model illustrates that category using existing terrain geometry.
- A fresh, relevant visual assessment of a slide or flood triggers a **virtual HIGH RISK** response. Slide releases debris. Flood shows water on the road. Both close the virtual barrier and turn the signal red. Documents, user interfaces, ambiguous images and provider failures cannot initiate a visual closure. An existing closure remains latched until relevant clear evidence.
- A visual crack/shift can trigger a slide with absolute tilt ≥5°. Mud runoff can trigger it with rain plate ≥70% and vibration ≥80 events/60 s. Those combinations require a measurement within 15 seconds of the assessed photo. A live assessment must be no more than 45 seconds old. Without the MPU6050, tilt-dependent triggers and the automatic dry reference remain unavailable. These are prototype rules.
- A photo response only changes the twin. Physical actuator state comes from device telemetry. Field or public-road actuation requires a separately engineered controller. The microphone extension uses audible-band signal features. It requires bench validation for the specific substrate.
- For replay, sign in, select a historical reading and pause. The viewer searches the same device's camera records within ±15 seconds. Missing evidence is labelled. Fast scrubbing can skip individual photo downloads. Brightness and flash are image appearance cues. Gray or dark pixels alone cannot confirm rain or a landslide.

### Test the automatic upload pipeline without the camera board

Put one actual JPEG called `capture.jpg` into an otherwise empty local test folder. Run `python -m http.server 8090 --bind 127.0.0.1` from that folder. On the bridge PC set `CAMERA_CAPTURE_URL=http://127.0.0.1:8090/capture.jpg` and follow the bridge setup. Use a **test Supabase project** for this test because each capture creates an actual camera record. Replace the image with a flood, hillside or irrelevant screenshot converted to JPEG and observe the next assessment. The image capture times in this test are publication times of a supplied still. Stop the bridge after testing. Gemini access is needed for semantic detection.

## Camera setup for displacement

Choose **Engineering controls → Calibrate photo regions**. Load a representative fixed-camera JPEG. Outline the soil and road individually. Mark two opposite corners of a neutral gray reference, one fixed anchor and three or more contrasting soil pins. Download the calibration file to **web/engineering/calibration.json**, rebuild the web app and restart the bridge. Request a dry reference in Calibration. Use a scale measured on the same plane and calibrated against the 160×120 analysis grid before enabling the optional mm conversion. An uncertain match, obscured pin, displaced camera anchor or clipped reference can yield unavailable values. One anchor corrects small translation only. Camera rotation, parallax and movement outside the local search need recalibration.

## Engineering outputs

| Control | Interpretation |
| --- | --- |
| Camera POV | A nominal 66° virtual camera at the illustrated camera station. Survey the mounting pose to align it precisely. |
| Subsurface mode | A cutaway and moisture colour at the probe, driven by the selected reading. Pore-water pressure needs independent measurement. |
| 5/15 min plate exposure | Integral of calibrated plate fraction over observed time, in wet-equivalent minutes. Coverage excludes missing values and gaps longer than 45 s. Rainfall depth and intensity require a rain gauge. |
| FoS | Enter effective cohesion (kPa), friction angle, unit weight (kN/m³), vertical depth (m), physical slope angle and pore pressure (kPa). Uses [c′ + (γz cos²β − u) tan φ′] / [γz sinβ cosβ]. Bands are classroom scenarios. No JKR design certification is implied. |
| MLR and pressure PINN | The existing MLR estimates instrument tilt at t+10. The optional 1D pressure-diffusion PINN estimates pressure for a calibrated trial. An explicit angle-transfer ratio links predicted tilt change to physical slope angle for a coupled FoS scenario. The viewer rejects PINN time/depth outside the training range. |
| V2X / occupancy | The simulated approaching receiver gets a STOP event on entering the 500 m zone. Road ROI vision can identify people and vehicles. Counts are estimates and priority is a review cue. Navigation services receive no messages. |
| Drone grid | A virtual survey after simulated collapse. Volume sums signed-tetrahedron mesh volumes for virtual fragments that reached the road. Output is in cubic scene units. A drone, calibrated scale and surveyed before/after surfaces would be required for field volume. |
| Reports | While this viewer is open, a transition to virtual red captures a scene image and available photo. The viewer report includes a moisture history chart and labelled tilt forecast. The Reports PDF can include the latest live closure captured in the current login session and reporting window. This is session evidence. |
| Audit | SQL 17 serializes selected inserts and links their canonical JSON hashes. Its verification query checks sequence and link integrity. Export and independently retain the chain head to detect truncation or privileged rewrites. |
| Health | Reports sample age and, when both device and insert timestamps exist, sample-to-ingest time. Clock alignment affects this measurement. Camera and vision timestamps are separate. |

## Penang terrain and AR

Open **Penang terrain and runout** from Engineering controls or **Open 3D terrain** from the GPS map. The station map uses the reported GPS fix. Named Penang locations are examples. **Bundled Penang terrain** loads an included AWS Terrarium elevation tile near Bukit Bendera. The traced line follows local steepest downhill DEM samples. It illustrates drainage direction. Material volume, entrainment, barriers and runout distance require calibration. **Place 3D study at centre** positions the illustrative GLB. The 500 m map advisory uses a chosen upstream bearing.

The map can request official weather warnings, display an authorized HTTPS XYZ radar feed and import an InSAR point GeoJSON with numeric `velocity_mm_yr`. Supply a georeferenced satellite product with a documented observation period, reference point and sign convention. The package contains no current JKR radar feed or Sentinel-1 deformation survey. External layers show availability or errors. Open **Open hillside in AR** from a compatible phone over HTTPS. **Place connected twin in AR** receives wetness and slide state from the open twin in the same browser. Standalone model viewing remains available. AR requires hardware testing.

## Train the optional models

**Motion.** Set actual pin assignments in `firmware/EdgeStation/BoardConfig.h`. The EdgeStation sketch is an independent bench logger using Arduino ESP32 3.x, Adafruit MPU6050 and INMP441 I²S. It emits four one-second features. Record multiple independent mixed-condition trials, add `trial_id` and observed `label` (0 background, 1 intended movement), then train, e.g.:

```powershell
python -m pip install numpy
python python/train_edge_motion.py motion.csv held_out_trial firmware/EdgeStation/trained_motion.h
```

Flash after reviewing the held-out confusion counts. The generated MLP has 228 bytes of parameters, excluding code and runtime. Alternatively import an Edge Impulse Arduino library trained for the same four features and define SMARTSLOPE_EI_HEADER in BoardConfig.h. The positive class must be named movement. The size of an exported Edge Impulse binary depends on that export. Missing inputs yield no score. No trained motion classifier or board-specific main-station firmware was supplied.

**Pressure.** Use multiple instrumented experiments with `trial_id,time_s,depth_m,pressure_kpa` and a measured hydraulic diffusivity. Example syntax:

```powershell
python -m pip install numpy torch
python python/train_pressure_pinn.py measurements.csv held_out_trial pressure.json --cv YOUR_DIFFUSIVITY
```

Review the held-out MAE. Load the JSON under **10-minute coupled scenario**, enter elapsed trial time, measured slope parameters and a calibrated angular transfer ratio. The PINN fits a 1D constant-diffusivity pressure residual and observed pressure. This combination requires matching material, drainage and boundary conditions. The app ships without fabricated PINN weights, training scores or substitute tilt readings.

## Asset and data provenance

The illustrated road, soil chunks and authored material textures are procedural. The forest environment is a converted Blender studio HDRI credited to Greg Zaal / Poly Haven (CC0). The GLB was authored in Blender, with 20 individually named chunks. It is not a scan of the user's tray. Third-party runtime licenses accompany Three.js, MapLibre, model-viewer and Cannon ES. The offline elevation tile source coordinates are in web/engineering/dem/source.json.

- Elevation: https://registry.opendata.aws/terrain-tiles/
- Weather API: https://developer.data.gov.my/realtime-api/weather
- Infinite-slope analysis background: USACE EM 1110-2-1902, Appendix C.
