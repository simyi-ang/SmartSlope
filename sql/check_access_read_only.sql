-- READ-ONLY CHECKS: run in your teammate's Supabase SQL Editor.
-- Does not change the schema, permissions, readings, or ESP32 upload process.
SELECT table_name FROM information_schema.tables
WHERE table_schema='public' AND table_name IN
('slope_readings','gps_logs','camera_info','warning_events','high_risk_events','high_risk_photos')
ORDER BY table_name;

SELECT tablename, policyname, cmd, roles, qual
FROM pg_policies WHERE schemaname='public'
AND tablename IN
('slope_readings','gps_logs','camera_info','warning_events','high_risk_events','high_risk_photos')
ORDER BY tablename, policyname;

SELECT schemaname, tablename FROM pg_publication_tables
WHERE pubname='supabase_realtime' AND schemaname='public';

SELECT device_id, COUNT(*) AS samples, MAX(created_at) AS most_recent
FROM public.slope_readings GROUP BY device_id ORDER BY most_recent DESC;
