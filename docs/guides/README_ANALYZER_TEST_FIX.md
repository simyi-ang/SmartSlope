# SmartSlope v4 — Flutter analyzer and test-runner fixes

This patch is based on **SmartSlope_2026_v4_Complete_RealTime_Operations_Flutter.zip** and the PowerShell errors supplied on 4 December 2026.

## Installation (Windows / Android Studio)

1. Stop your currently running `flutter run` session with Ctrl+C.
2. Back up `C:\Users\User\StudioProjects\SmartSlope` before changing source files.
3. Unzip **SmartSlope_v4_Flutter_Analyze_Test_Fix_Patch.zip**.
4. Copy the patch's complete `lib` folder **contents** into your existing `SmartSlope/lib/` folder, agreeing to overwrite matching filenames. **Do not delete your existing `lib` folder**, since the patch contains only changed/new files.
5. From the SmartSlope project root, run these commands in Android Studio Terminal:

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
```

## What changed

- Fixes invalid nested ternaries in `monitoring_page.dart` for actual actuator telemetry: `fresh ? (a?['field'] ?? 'UNKNOWN') : 'UNKNOWN'`.
- Allows normal Dart VM `flutter test` compilation using conditional exports in `slope_twin_view.dart`, `gps_map_view.dart`, `incident_evidence_dialog.dart`.
- Keeps original browser-based Three.js, GPS iframe and HTML video implementations in corresponding `_web.dart` files.
- Isolates browser-only evidence pickers and CSV downloads behind conditional adapters; Supabase incident queries and real evidence storage remain unchanged.
- Addresses reported `curly_braces_in_flow_control_structures` and an unnecessary interpolation-braces lint.

## Platform behavior

On **Chrome** the original Three.js, camera-video inspector, photo comparison, CSV download and GPS map are retained. On the native VM `flutter test`, the browser UI elements become informative placeholders; they are not intended to be a native application.

### Verification caveat

Static code, import-path, conditional-export reachability, and ZIP integrity checks were performed. **Flutter SDK is not available here, so `flutter analyze`, `flutter test`, and Chrome runtime were not executed in this environment**. If they report further errors, capture the full output.

### No database or AI changes

The patch does not alter your Supabase project, firmware, SQL migrations, ML model, camera storage, or cron jobs. Do not reapply SQL migrations for these Dart-only fixes.
