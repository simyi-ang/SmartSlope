# SmartSlope V6 Operations Console

## Run the complete project

1. Extract the ZIP. Open a terminal inside the extracted project folder.
2. Run `python start_console.py` (`py start_console.py` on Windows if needed).
3. Open [http://127.0.0.1:8080](http://127.0.0.1:8080). The console starts with clearly marked synthetic data. No npm build step or external JavaScript CDN is needed.
4. In **3D Twin**, select a sensor zone, drag to rotate the terrain, use the mouse wheel to zoom, and use the history slider or replay button. Open **Scenario & Predictive Simulation** to replay a chosen series of stored observations, vary the rain plate input, and compare results.

The original Flutter project, Supabase Edge Functions, Python training tools, and ESP32 firmware examples are included. The redesigned console is served from `web/operations/`. For an existing Flutter build, the console can also be opened at `/operations/` under the same deployed base path.

## Connect a real station

- Use your existing SmartSlope Supabase schema and migrations. Review `START_HERE_V4.md` and install the missing prerequisites in order, including SQL 01, 03, 08, and 10. Apply `sql/14_twin_zone_registry.sql` after SQL 10. It creates the zone registry and an indexed acquisition timestamp, and adds the existing tables to Realtime if the publication exists.
- Create a signed-in viewer or operator through the existing Auth workflow. Assign operational roles through SQL 10. Under **Connect Supabase**, enter the HTTPS project URL, the `sb_publishable_` key and a SmartSlope account. Use a service role only on the server. Confirm authenticated grants and RLS for all data sources.
- Map actual device IDs to surveyed or site-approved local positions. SQL 14 seeds one illustrative zone for `smartslope-01`. For additional zones, the console reads each registered device's permitted readings, active MLR model and thresholds. The supplied device gateway, manual forecast endpoint, weather endpoint and alert case RPCs retain the original single-device scope. Extend their device authorisation and RLS deliberately before deploying additional stations.
- Deploy the included `smartslope-mlr-predict` after applying SQL 14. The function uses its authenticated handler and responds to browser preflights. Activate an MLR model for the station with the existing training workflow and install the appropriate threshold values. Past results are scored from paired actual tilt observations. No matched readings means the validation cards remain empty.
- Configure the existing camera registry with browser-reachable HTTPS endpoints. For an MJPEG stream use `stream_url`. A direct MP4/WebM URL also works. Configure `capture_url` for photos. Serve RTSP and private HTTP camera streams through an authorised HTTPS gateway. **Alerts → Review** reads the event's existing photo records and signs private clips from `smartslope-evidence` for five minutes. The console plays supplied recordings and displays captures, while recording and retention stay with the camera/backend.
- Install and configure the existing Supabase operations worker for Telegram/email delivery, using the provided queue and worker schedule. Cases come from the original warning/high-risk incident workflows. The console displays actual queue status and calls the existing audited permission-checked RPC when an operator acknowledges, escalates, or closes a case.

## Data and decisions

| Function | Behaviour |
| --- | --- |
| Live monitoring | Realtime inserts refresh plots and linked zone markers. A 30-second read backs up the subscription and refreshes case history and device metadata. Latest sample age is computed from `sampled_at`, falling back to `created_at` for legacy records. |
| Historical replay | Steps through the selected device's observation timestamps. Other zone pins use their most recent eligible reading at or before that frame, with a bounded age check. No future readings fill gaps. |
| Offline | The cached web shell and locally bundled Three.js can reload after an initial successful online visit. An opt-in authenticated snapshot is held in that browser tab for up to 24 hours on restore. It contains readings, models and thresholds. Media, contact details and notification/audit records are excluded from the snapshot. It is cleared on sign-out. |
| Simulation | Each eligible observation is evaluated independently with the zone's active MLR coefficients. The output is estimated tilt in degrees 10 minutes ahead. Rain adjustments are percentage points of rain plate wetness and are clamped to 0–100. Zone colour uses observed classes in replay or forecast threshold crossings in scenarios. The total counts represent readings crossing a threshold, not independent failure events. |
| Warning sound | Enable sound with a click. Incoming high-risk live readings and new incident cases display local warnings. Simulated high-threshold crossings use a separate short tone when sound is enabled. A scenario creates no operational incident, hardware commands, or outbound messages. |
| Photo processing | Browser-only screening measures exposure and edge contrast in one photo. Aligned before/after comparison produces a change overlay and changed-pixel percentage. Use the same camera viewpoint and framing. This is evidence for human review, with no trained image classifier or geotechnical diagnosis. |
| Reports and validation | Export CSV, print an A4 PDF from the report view, or compare scenario runs in the current session. MAE, RMSE and R² use available paired observations for the active model. R² is omitted when the observations have no variation. |

A live heat map covers instrumented zones in representative model geometry. The current console does not infer the failure footprint, probability, runout distance, or volume. The MLR is a tilt forecast and the threshold tiers support operator review. Field deployment requires surveyed site geometry, calibrated sensors, site-specific model validation, camera/network checks, an authorised warning procedure, and staging acceptance tests. See the USGS [real-time monitoring overview](https://www.usgs.gov/programs/landslide-hazards/science/real-time-monitoring-potential-landslides) for the field measurements that inform slope stability.

## Validation

The local Chromium checks exercised the six screens, 3D zone pins, scenario replay, image comparison, CSV export and offline shell reload. A simulated Supabase API exercised sign-in, sensor hydration, live warning display, forecast invocation and switching to an offline snapshot. These checks use test data.

- `node --test test/operations_console.test.mjs`
- `flutter pub get`, `flutter analyze` and `flutter test` for the original Flutter client.
- Use your staging project to exercise buffered sensor replay, RLS for viewer and operator roles, media playback, forecast pairing, and notification delivery. Confirm the baseline case workflow on the real sensor before sending operational notifications.

## Bundled client dependencies

Three.js 0.178.0, Supabase JS 2.89.0, and morphdom 2.7.7 are pinned in `web/operations/vendor/` with their respective licenses.
