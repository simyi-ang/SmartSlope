# SmartSlope

Landslide early-warning prototype with an ESP32 sensor station, an ESP32-CAM, Supabase, a Flutter Web dashboard and a 3D digital twin.

- **[START_HERE.md](START_HERE.md)**: run it, understand the screen, the camera-to-3D logic and a presentation script.
- **[FEATURES.md](FEATURES.md)**: every technology, where it lives and how to demonstrate it.
- `docs/guides/`: detailed setup guides and earlier release notes (live camera, operations, engineering tools, AI training).

| Folder | Contents |
|---|---|
| `lib/` | Flutter app (dashboard, monitoring, alerts, AI insights, reports, 3D twin page) |
| `web/` | 3D twin (`slope_twin.html`), camera logic, engineering tools, GIS, AR, operations console |
| `supabase/functions/` | Edge Functions (AI analysis, MLR prediction, weather, device ingest/commands, operations worker) |
| `sql/` | Numbered migrations and read-only checks. Apply in order and only the ones you need. |
| `python/` | Camera bridge and model training scripts |
| `firmware/` | ESP32 integration notes, offline queue and edge-motion station |
| `ai_training/` | External dataset experiment (Mendeley) |
