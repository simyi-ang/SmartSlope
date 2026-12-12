# SmartSlope v5: physical sensor firmware integration

This v5 package **does not flash the ESP32 for you**. Merge these steps into the teammate's real sensor sketch. Never put `SMARTSLOPE_DEVICE_TOKEN` in Flutter or public GitHub. Test on a disconnected, supervised miniature with barrier movement area clear.

## 1. MPU6050 zero baseline

1. Compute a stable average of MPU6050 tilt from accelerometer/gyro fusion; apply sensor orientation compensation and gyro drift management.
2. Poll `smartslope-device-command` securely. New `zero_tilt_command` is independent of existing `command` for BARRIER/LIGHT tests.
3. Accept only when physical calibration interlock is active, unit is stationary and level, data quality is valid, and command `expires_at` has not passed.
4. Persist the **measured raw mounting-angle offset** in nonvolatile preferences with a version/checksum; verify readback before responding. Do not reset the system's safety state during calibration.
5. Report relative `tilt_deg = measured_angle_deg - persisted_baseline_deg` in all new `slope_readings` samples; send `ack_zero_tilt` with `result=ACKNOWLEDGED`, `command_id` and `baseline_saved_deg` only after flash readback succeeds. Otherwise send `REJECTED`.
6. On reboot, reload the baseline; if unreadable, announce `FAULT` and inhibit normal/safe claims. Do **not** auto-accept any request.
7. Preserve independent firmware 3° / 5° action thresholds unless authorized, verified calibration and threshold updates are deployed and tested. **Never derive GPIO actions from Groq or an unvalidated external model.**

## 2. Ten-minute movement warning

The backend trigger in SQL 14 watches recent, valid `tilt_deg` (after zeroing), compares t and t-10 minutes within 90 seconds, and requires sample continuity. A >0.3° change adds a `MOVEMENT_WARNING` and a warning-event case, plus operator-notification jobs. A sudden jump after a >90 second gap is marked `SENSOR_DISTURBED` for manual inspection, not silently classified as a landslide.

**The 0.3° threshold is a classroom starting point only.** Establish empirical MPU6050 noise / drift on a stationary fixture and test vibration/temperature before treating it as meaningful. Tune the threshold with the audited admin function after measurement.

## 3. Network outage buffering

Use `SmartSlopeOfflineQueue.h`: store each sample with unique `sample_uid` and original `sampled_at`; do not discard queued samples until backend ACK. A board power-cycle experiment must verify LittleFS atomic rename behavior. Offline historical uploads are prevented from retroactively creating new urgent movement warnings by the SQL-14 `t >= now() - 60 seconds` guard.

## 4. Actuator tests

Physical barrier/light buttons only enqueue a **15-second** command. Device firmware must check TEST-mode interlock, local actual risk and command expiry before moving GPIO; report response delay and state through `ack`. The Flutter UI never directly actuates servo pins.
