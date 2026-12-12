# SmartSlope ESP32-C6 firmware integration checklist

**Status:** Integration reference; not a complete hardware-flashed sketch. Do not report tests as passed until you have verified the ESP32 logs and physical outputs.

## Ingestion / offline buffering
1. Deploy `smartslope-device-ingest` (gateway JWT verification OFF; endpoint validates its own `X-Device-Token`). Store a 32+-character randomly generated device token under Edge Functions Secrets `SMARTSLOPE_DEVICE_TOKEN`. Never copy Supabase `sb_secret_...` or Telegram/Groq keys into firmware.
2. Have the ESP32 obtain a trusted timestamp (NTP or RTC) and form a stable `sample_uid` once **per acquisition**; it MUST NOT generate a new UID every retry.
3. Include `sampled_at` acquisition timestamp, sensor values, and `buffered_count`; upload via this gateway, not directly with an `anon` INSERT. When offline, append each sample using the `SmartSlopeOfflineQueue.h` sample. Check storage-full and corruption states visibly; an ESP32 power failure can still lose the most recent buffered event without testing and wear-aware storage.
4. After the gateway is confirmed working, have the Supabase project owner **revoke old anonymous direct INSERT permissions/policies** on `slope_readings` and event tables, and replace any related device write channels with authenticated server-side writes. This prevents malicious traffic manufacturing events and triggering external notifications.
5. Replay and verify dedupe: disconnect Wi-Fi during 10 readings; reconnect; compare `sample_uid`, `sampled_at` vs `created_at`. Count missing/duplicate samples, not just final screen updates.

## Supervised output tests
1. Deploy `smartslope-device-command`. Both this function and ingest require the same device token. Admin-only Flutter controls create **15-second requests** in `smartslope_actuator_test_commands`.
2. Device polls `POST /functions/v1/smartslope-device-command`, header `X-Device-Token`, JSON `{"device_id":"smartslope-01","action":"poll"}`.
3. Device must verify a **physical supervised TEST-mode switch**, clear road/barrier area, local sensor health and its **own local emergency rules**, then reject or apply a momentary safe test. Never treat server `poll` as authorization to override local safety.
4. Device sends `{"device_id":"smartslope-01","action":"ack","command_id":123,"result":"ACKNOWLEDGED","measured_delay_ms":420}` if physically performed, or `"REJECTED"` if not. `measured_delay_ms` must be measured by the **ESP32**, not simulated in Flutter. Test requests expire after 15 seconds.
5. Separately upload actual `actuator_states` telemetry with recorded timestamp. A pending test command alone does **not** mean a servo, traffic lamp, buzzer or voice played.

## Other hardware constraints
- MPU6050 should send `tilt_deg`, `accel_x_g`, `accel_y_g`, `accel_z_g` after calibration; make sure tilt is physically measured, not random/demo data.
- Rain plate uses wet/dry flag and relative `%`; it does **not** measure mm/h. Only Open-Meteo returns mm forecast precipitation.
- Vibration from SW-420 is event counts/60sec, **not** RMS vibration speed or measured ground displacement.
- Do not allow cloud commands to initiate barrier closure on public roads: this is a miniature test setup.
