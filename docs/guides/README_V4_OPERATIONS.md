# SmartSlope v4 additions

**Start with `START_HERE_V4.md`.** This package is based on the latest v3.2 user source, preserving the newer Three.js engineering model; it does not ship a real topographic GIS survey or a fully commissioned public warning system.

Primary additions:
- `lib/smartslope_operations.dart` role-aware operations and data health utilities
- `lib/alerts_page.dart` operator actions and notification status
- `lib/monitoring_page.dart` responsive charts and calibration access
- `lib/sensor_calibration_page.dart` physical calibration evidence, audited thresholds and supervised output test requests
- `lib/weather_pre_warning.dart` authentic rain forecast and data-validity warnings
- `lib/ai_insights_page.dart` ML training/evaluation-centered analytics
- `web/slope_twin.html` source-linked marker detail popovers, GPS option and explicit illustrative scenario explanation
- `web/public_status.html` opt-in limited public status / QR
- `sql/10_operations_secure_additive.sql` secure backend schema and audit logic
- `sql/11_operations_worker_schedule_optional.sql` optional one-minute Telegram/email/escalation worker
- `sql/12_verify_v4_read_only.sql` safe status queries
- `supabase/functions/smartslope-weather/` actual GPS-located weather forecast
- `supabase/functions/smartslope-operations-worker/` sends authorized operator notifications from outbox
- `supabase/functions/smartslope-device-ingest/` device token secured batch uploads with stable sample IDs
- `supabase/functions/smartslope-device-command/` supervised test command polling/acknowledgment
- `firmware/SmartSlopeOfflineQueue.h`, `firmware/DEVICE_COMMANDS_AND_BUFFERING.md` board integration examples
- `test/operations_logic_test.dart` basic stale/fault/risk assertions

Reference UI screenshots show example values from design studies; the app does not substitute them for actual Supabase samples. Scores such as 92% confidence, 72% slide probability, actual affected area, and fake photos are deliberately NOT coded as real data.
