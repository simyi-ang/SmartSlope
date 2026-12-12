-- Read-only audit for the most recent 180 inserts for one station.
-- Requires the sample_uid and sampled_at columns from migration 10.
WITH recent AS (
  SELECT device_id, sample_uid, sampled_at, created_at, sensor_status,
         soil_pct, rain_pct, vib_last_60s, tilt_deg
  FROM public.slope_readings
  WHERE device_id = 'smartslope-01'
  ORDER BY created_at DESC, id DESC
  LIMIT 180
)
SELECT count(*) AS readings_examined,
       count(*) FILTER (WHERE sample_uid IS NULL) AS missing_sample_ids,
       count(sample_uid) - count(DISTINCT sample_uid) AS repeated_sample_ids,
       count(*) FILTER (WHERE sampled_at IS NULL) AS missing_acquisition_times,
       count(*) FILTER (WHERE created_at - sampled_at > interval '45 seconds')
         AS arrivals_delayed_over_45_seconds,
       count(*) FILTER (WHERE tilt_deg IS NULL) AS missing_tilt,
       count(*) FILTER (WHERE sensor_status = 'OK'
         AND coalesce(sampled_at, created_at) IS NOT NULL
         AND soil_pct BETWEEN 0 AND 100 AND rain_pct BETWEEN 0 AND 100
         AND tilt_deg BETWEEN -90 AND 90 AND vib_last_60s >= 0)
         AS usable_model_frames
FROM recent;
