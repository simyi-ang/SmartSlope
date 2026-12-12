# Run SmartSlope and verify the changes

## 1. Open the Flutter project

Extract the archive into a separate folder. In Android Studio open SmartSlope, the folder containing pubspec.yaml. The supplied lockfile specifies Dart 3.13 or newer (below 4) and Flutter 3.44 or newer. Choose a Flutter installation that meets both constraints.

Run in PowerShell from this folder.

```powershell
flutter --version
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
```

Chrome runs the interactive Three.js twin. Python is only used for the separate console or model training. The existing Flutter app uses the supplied Supabase project URL and public client key. Sign in with your existing account.

## 2. Review real input quality

Open Monitoring. Pick Last 10 min, Last hour or All loaded. The window ends at the most recent acquisition in the loaded set, so a disconnected station can still be reviewed. The live stream supplies up to 180 recent inserts. Sensor quality review shows valid counts, the most recent field state and model-ready input counts. Hover or long-press a channel for its last valid timestamp. Copy the quality report to include it in the test log. An eligible observation only indicates usable inputs. Confirm the active model separately in AI Insights.

## 3. Reproduce a warning in the twin

Open 3D Twin, sync the latest data and open What-if. Choose Review latest warning to jump to the newest complete warning or high-risk observation. Read the replay timestamp and the D-02 heat-map label. Select Use replay frame and change the rain plate percentage. Run loaded series uses the active station model and the available history through the selected frame. Record the baseline time, adjustment, peak forecast tilt and threshold crossing count. Live returns to the incoming stream. A single station provides evidence for its monitored location. Broader geographic assessment requires mapped sensor coverage and surveyed terrain.

## 4. Check Supabase and device recovery

The sql and supabase/functions folders are restored from the earlier V7 project. Existing V7 installations need no schema migration or Edge Function redeployment for this update. The new optional sql/15_reading_quality_review.sql is a SELECT query. Run it in SQL Editor after migration 10 is available to inspect recent inserts for missing acquisition times, repeated sample IDs and late arrivals. Existing installations may have different schema histories. Check the earlier setup instructions before applying individual migrations.

The ESP32 queue helper requires integration into the actual firmware. Use stable sample IDs, acquisition timestamps and a single caller for queue operations. Run a supervised Wi-Fi interruption, reconnect, compare the recorded IDs with Supabase, and retry a known ID. Keep logs from both sides. Test a full buffer and a reset during upload on the actual board, including recovery from a partial record. The operator must see failed queue operations.

## 5. Collect assessment evidence

| Demonstration | Evidence to keep |
|---|---|
| Real acquisition and cloud retrieval | Device log, sample ID, acquisition time, matching Supabase row and Flutter detail |
| A missing sensor and subsequent recovery | Chart gap, copied quality summary and subsequent valid sample |
| Historical simulation | Source frame, model version, scenario adjustment and resulting tilt |
| Incident response | Event ID, evidence attachment, actual actuator status and operator acknowledgment |
| Report integrity | Reporting period, PDF and reconciliation of its counts with source records |

Alerts can filter acknowledged and escalated cases. Reports identify unavailable sources in the builder and PDF. For the practical evaluation, each team member should show one action in their own module, its stored evidence and one failure case. Prepare a subtitled clip of up to 90 seconds for each module.

## Verification in this release

The five Node risk-model tests passed. A separate executable check exercised the twin warning lookup, missing-field rejection, selected replay baseline and historical cutoff using fixture records. The twin module passed JavaScript syntax and local module-path checks. Flutter regression tests for quality and time filtering are included. Run the Flutter checks above and verify on your connected station before deployment. Qualification for operational landslide warning requires site calibration, mapped installations and independent field validation.
