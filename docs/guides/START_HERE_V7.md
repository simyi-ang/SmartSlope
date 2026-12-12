# SmartSlope V7 Flutter workspace

Use a Flutter SDK that includes Dart 3.12 or newer, as required by the existing PDF dependencies. Run these commands in the extracted folder containing `pubspec.yaml`.

```powershell
flutter pub get
flutter run -d chrome
```

Use the root URL that Flutter opens. The redesigned 3D Twin, Monitoring, Alerts, AI Insights and Reports pages are part of the Flutter app. The bundled standalone console is also available if you choose to run `python start_console.py`.

## Run a scenario using Supabase observations

1. Sign in and open **3D Twin**.
2. Select **Sync latest data** to request the most recent stored readings. The twin also receives new readings from the existing Flutter Supabase stream when Realtime is enabled.
3. In the 3D viewer, leave **Risk heat map** enabled. The station marker and terrain overlay show the recorded class in Live and Replay. Stale live data is marked unknown.
4. Open **What-if scenario** and choose **Latest complete reading**. Its timestamp and recent or historical status appear below the controls.
5. Adjust **Rain plate** and select **Run loaded series**. The app applies that rain adjustment to each eligible reading and shows the peak 10-minute tilt forecast and number of warning and high-threshold crossings. It keeps the chosen scenario fixed while live readings continue to arrive. Choose **Latest complete reading** again to use a newer baseline.

The series requires an active station MLR model. Threshold classification requires the station's configured tilt thresholds. Apply the existing `sql/14_twin_zone_registry.sql` migration after SQL 10 for acquisition-time queries and Realtime publication. Legacy schemas can still refresh by the stored insertion timestamp.

The Flutter map represents the existing single monitoring station. Terrain geometry and zone position are illustrative. Uninstrumented areas have no inferred site risk. A simulated threshold crossing is an input for review and does not create a live incident.
