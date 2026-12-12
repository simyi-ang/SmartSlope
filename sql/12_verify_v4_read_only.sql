-- Safe read-only verification for SmartSlope v4. Do NOT paste any keys here.
SELECT table_name FROM information_schema.tables WHERE table_schema='public'
  AND table_name IN ('slope_readings','smartslope_roles','smartslope_alert_cases',
    'smartslope_alert_audit','smartslope_notification_queue','smartslope_calibration',
    'smartslope_thresholds','smartslope_threshold_audit','smartslope_actuator_test_commands',
    'smartslope_public_settings','mlr_models','tilt_predictions','experiment_runs')
ORDER BY table_name;
SELECT count(*) AS total_recorded_samples,
       max(created_at) AS newest_uploaded_at,
       max(sampled_at) AS newest_acquired_at
FROM public.slope_readings WHERE device_id='smartslope-01';
SELECT source_kind,state,count(*) FROM public.smartslope_alert_cases
GROUP BY source_kind,state ORDER BY source_kind,state;
SELECT destination,purpose,status,count(*) FROM public.smartslope_notification_queue
GROUP BY destination,purpose,status ORDER BY destination,purpose,status;
SELECT name FROM vault.decrypted_secrets WHERE name='smartslope_ai_cron_secret';
SELECT jobname,schedule,active FROM cron.job
WHERE jobname IN ('smartslope-ai-every-3-minutes','smartslope-operations-every-minute');
-- Verify the user's own role only; an administrator can view the roles table directly.
SELECT user_id,role FROM public.smartslope_roles LIMIT 10;
