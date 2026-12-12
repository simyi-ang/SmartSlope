-- Apply after SQL 10, with the original SmartSlope schema installed.
-- Illustrative coordinates are in the viewer's local frame, never latitude or longitude.
BEGIN;
CREATE TABLE IF NOT EXISTS public.smartslope_twin_zones (
  zone_id text PRIMARY KEY CHECK (zone_id ~ '^[A-Z0-9][A-Z0-9-]{0,19}$'),
  device_id text NOT NULL UNIQUE CHECK (length(device_id) BETWEEN 1 AND 100),
  label text NOT NULL CHECK (length(label) BETWEEN 1 AND 80),
  map_x double precision NOT NULL CHECK (map_x BETWEEN 5 AND 95),
  map_y double precision NOT NULL CHECK (map_y BETWEEN 5 AND 85),
  twin_x double precision NOT NULL CHECK (twin_x BETWEEN -30 AND 30),
  twin_z double precision NOT NULL CHECK (twin_z BETWEEN -35 AND 35)
);
INSERT INTO public.smartslope_twin_zones(zone_id,device_id,label,map_x,map_y,twin_x,twin_z)
VALUES ('D-02','smartslope-01','Slope station',70,34,-5,-5)
ON CONFLICT DO NOTHING;
ALTER TABLE public.smartslope_twin_zones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_twin_zones FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.smartslope_twin_zones TO authenticated;
DROP POLICY IF EXISTS smartslope_zone_read ON public.smartslope_twin_zones;
CREATE POLICY smartslope_zone_read ON public.smartslope_twin_zones FOR SELECT TO authenticated
USING (device_id='smartslope-01' OR EXISTS (
  SELECT 1 FROM public.smartslope_roles r
  WHERE r.user_id=auth.uid() AND r.role IN ('operator','admin')
));
ALTER TABLE public.slope_readings ADD COLUMN IF NOT EXISTS console_sample_at timestamptz
  GENERATED ALWAYS AS (coalesce(sampled_at, created_at)) STORED;
CREATE INDEX IF NOT EXISTS smartslope_readings_console_time_idx
ON public.slope_readings(device_id,console_sample_at DESC,id DESC);
DO $$
DECLARE item text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime') THEN
    RETURN;
  END IF;
  FOREACH item IN ARRAY ARRAY['slope_readings','smartslope_alert_cases']
  LOOP
    IF NOT EXISTS(
      SELECT 1 FROM pg_publication_tables
      WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename=item
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', item);
    END IF;
  END LOOP;
END $$;
-- Join actual readings by capture time. A missing observation cannot block the queue.
CREATE OR REPLACE FUNCTION public.smartslope_match_due_forecasts(p_device_id text)
RETURNS integer
LANGUAGE sql
SET search_path = public, pg_temp
AS $$
  WITH matched AS MATERIALIZED (
    SELECT p.id, actual.tilt_deg, actual.console_sample_at
    FROM public.tilt_predictions p
    JOIN LATERAL (
      SELECT r.tilt_deg, r.console_sample_at
      FROM public.slope_readings r
      WHERE r.device_id = p.device_id AND r.sensor_status = 'OK'
        AND r.tilt_deg BETWEEN -90 AND 90
        AND r.console_sample_at >= p.due_at
        AND r.console_sample_at <= p.due_at + interval '60 seconds'
        AND r.console_sample_at <= now()
      ORDER BY r.console_sample_at, r.id
      LIMIT 1
    ) actual ON true
    WHERE p.device_id = p_device_id AND p.actual_tilt_deg IS NULL AND p.due_at <= now()
    ORDER BY p.due_at, p.id
    LIMIT 200
  ), updated AS (
    UPDATE public.tilt_predictions p
    SET actual_tilt_deg = m.tilt_deg, actual_at = m.console_sample_at
    FROM matched m
    WHERE p.id = m.id AND p.actual_tilt_deg IS NULL
    RETURNING p.id
  )
  SELECT count(*)::integer FROM updated;
$$;
REVOKE ALL ON FUNCTION public.smartslope_match_due_forecasts(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.smartslope_match_due_forecasts(text) TO service_role;
COMMIT;
