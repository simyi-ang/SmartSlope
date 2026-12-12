# ESP32-C6 integration — record real actuator states

The Flutter UI cannot prove an SG90 servo barrier moved, or that a traffic light, buzzer or ISD1820 voice message actually activated, unless the actual ESP32 firmware reports the state at the time it commanded each output.

**Recommended flow**

1. Your ESP32 reads soil moisture, rain plate, MPU6050 acceleration/tilt, SW-420 vibration and DHT11 climate inputs.
2. Local firmware applies the team's tested **NORMAL / WARNING / HIGH_RISK / FAULT / OFFLINE** policy, independent of Groq and remote networking.
3. The ESP32 commands the physical servo barrier, 3-LED traffic light, buzzer and ISD1820.
4. Using the team's **existing authenticated device-ingestion pathway**, upload a row to `public.actuator_states` with the state that firmware actually commanded. Do not add the Supabase service-role/secret key to firmware.
5. The Flutter UI checks `recorded_at`; if telemetry is older than 45 seconds or absent, it displays **NOT REPORTED**.

Example payload structure (illustrative values, **do not** post as real observations):

```json
{
  "device_id":"smartslope-01",
  "source_reading_id":123,
  "traffic_light":"YELLOW",
  "barrier":"OPEN",
  "servo_angle_deg":90,
  "buzzer_on":true,
  "voice_on":false,
  "control_source":"ESP32_LOCAL",
  "note":"Example warning-level local response"
}
```

The existing `slope_readings` table remains intact. Add optional MPU6050 `accel_x_g`, `accel_y_g`, and `accel_z_g` (expressed in **g**) only after updating ESP32 firmware and calibration. `tilt_deg` is an angle in degrees, not displacement in mm.

Thresholds proposed for lab demonstrations: below 3 degrees NORMAL, 3 to below 5 WARNING, 5 or above HIGH RISK. Real on-device code must also handle missing/invalid sensor data as **FAULT** instead of treating it as zero. Use controlled test runs before trusting thresholds.

Do not send LLM output straight to physical GPIO actuators. For the classroom, the road barrier is a demonstration device only.
