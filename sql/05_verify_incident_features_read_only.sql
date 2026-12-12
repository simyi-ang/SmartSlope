-- Read-only verification queries after upgrade.
SELECT column_name, data_type FROM information_schema.columns
WHERE table_schema='public' AND table_name='slope_readings'
  AND column_name IN ('tilt_deg','accel_x_g','accel_y_g','accel_z_g')
ORDER BY column_name;

SELECT device_id, created_at, tilt_deg, accel_x_g, accel_y_g, accel_z_g
FROM public.slope_readings WHERE device_id='smartslope-01'
ORDER BY created_at DESC LIMIT 5;

SELECT id, event_type, event_id, media_type, storage_path, captured_at
FROM public.incident_media ORDER BY captured_at DESC LIMIT 10;

SELECT id, event_id, image_url, created_at
FROM public.high_risk_photos WHERE device_id='smartslope-01'
ORDER BY created_at DESC LIMIT 10;

SELECT id, device_id, stream_url, capture_url
FROM public.camera_info WHERE device_id='smartslope-01';
