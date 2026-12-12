-- SmartSlope additive upgrade. Run on the teammate's Supabase project.
-- Does NOT remove or rewrite sensor readings, existing events, or photos.
BEGIN;
-- MPU6050 acceleration axes expressed as g. The ESP32 must send these fields.
ALTER TABLE public.slope_readings
  ADD COLUMN IF NOT EXISTS accel_x_g DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS accel_y_g DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS accel_z_g DOUBLE PRECISION;

-- Recorded media metadata. Files stay in a PRIVATE Supabase Storage bucket.
-- An event_type/event_id pair refers to the existing high_risk_events or warning_events table.
CREATE TABLE IF NOT EXISTS public.incident_media (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id TEXT NOT NULL,
  event_type TEXT NOT NULL CHECK (event_type IN ('high_risk', 'warning')),
  event_id BIGINT NOT NULL,
  media_type TEXT NOT NULL CHECK (media_type IN ('photo', 'video')),
  storage_path TEXT NOT NULL UNIQUE,
  caption TEXT,
  captured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  uploaded_by UUID REFERENCES auth.users(id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS idx_incident_media_event
  ON public.incident_media (device_id, event_type, event_id, captured_at DESC);

-- Validate that media is associated with a genuine event for this device.
CREATE OR REPLACE FUNCTION public.smartslope_validate_media_event()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NEW.device_id <> 'smartslope-01' THEN
    RAISE EXCEPTION 'Unknown SmartSlope device';
  END IF;
  IF NEW.event_type = 'high_risk' THEN
    IF NOT EXISTS (SELECT 1 FROM public.high_risk_events
                   WHERE id = NEW.event_id AND device_id = NEW.device_id) THEN
      RAISE EXCEPTION 'High-risk event not found';
    END IF;
  ELSIF NEW.event_type = 'warning' THEN
    IF NOT EXISTS (SELECT 1 FROM public.warning_events
                   WHERE id = NEW.event_id AND device_id = NEW.device_id) THEN
      RAISE EXCEPTION 'Warning event not found';
    END IF;
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_smartslope_validate_media_event ON public.incident_media;
CREATE TRIGGER trg_smartslope_validate_media_event
  BEFORE INSERT OR UPDATE ON public.incident_media
  FOR EACH ROW EXECUTE FUNCTION public.smartslope_validate_media_event();

ALTER TABLE public.incident_media ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON public.incident_media TO authenticated;
GRANT USAGE, SELECT ON SEQUENCE public.incident_media_id_seq TO authenticated;
DROP POLICY IF EXISTS "SmartSlope team read incident media" ON public.incident_media;
CREATE POLICY "SmartSlope team read incident media"
  ON public.incident_media FOR SELECT TO authenticated
  USING (device_id = 'smartslope-01');
DROP POLICY IF EXISTS "SmartSlope team upload incident media" ON public.incident_media;
CREATE POLICY "SmartSlope team upload incident media"
  ON public.incident_media FOR INSERT TO authenticated
  WITH CHECK (device_id = 'smartslope-01' AND uploaded_by = auth.uid());
REVOKE UPDATE, DELETE ON public.incident_media FROM anon, authenticated;
-- Private bucket: stored recordings are NOT world-readable.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('smartslope-evidence', 'smartslope-evidence', FALSE, 26214400,
        ARRAY['image/jpeg','image/png','image/webp','video/mp4','video/webm'])
ON CONFLICT (id) DO NOTHING;
DROP POLICY IF EXISTS "SmartSlope team read evidence files" ON storage.objects;
CREATE POLICY "SmartSlope team read evidence files"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'smartslope-evidence'
         AND (storage.foldername(name))[1] = 'smartslope-01');
DROP POLICY IF EXISTS "SmartSlope team upload evidence files" ON storage.objects;
CREATE POLICY "SmartSlope team upload evidence files"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'smartslope-evidence'
         AND (storage.foldername(name))[1] = 'smartslope-01');
COMMIT;

-- OPTIONAL: the existing camera and high-risk-photo tables need separate
-- authenticated SELECT policies for signed-in Flutter users. Review policies
-- with your teammate before running the separate file below.
