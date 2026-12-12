-- Optional policies for existing tables; review with the project owner.
-- Enables signed-in SmartSlope accounts to see camera configuration and images.
-- Note: existing anon policies remain and should be audited separately.
GRANT SELECT ON public.camera_info TO authenticated;
GRANT SELECT ON public.high_risk_photos TO authenticated;
GRANT SELECT ON public.warning_events TO authenticated;
GRANT SELECT ON public.high_risk_events TO authenticated;

ALTER TABLE public.camera_info ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.high_risk_photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.warning_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.high_risk_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "SmartSlope authenticated camera read" ON public.camera_info;
CREATE POLICY "SmartSlope authenticated camera read" ON public.camera_info
  FOR SELECT TO authenticated USING (device_id = 'smartslope-01');
DROP POLICY IF EXISTS "SmartSlope authenticated high risk photos read" ON public.high_risk_photos;
CREATE POLICY "SmartSlope authenticated high risk photos read" ON public.high_risk_photos
  FOR SELECT TO authenticated USING (device_id = 'smartslope-01');
DROP POLICY IF EXISTS "SmartSlope authenticated warning events read" ON public.warning_events;
CREATE POLICY "SmartSlope authenticated warning events read" ON public.warning_events
  FOR SELECT TO authenticated USING (device_id = 'smartslope-01');
DROP POLICY IF EXISTS "SmartSlope authenticated high risk events read" ON public.high_risk_events;
CREATE POLICY "SmartSlope authenticated high risk events read" ON public.high_risk_events
  FOR SELECT TO authenticated USING (device_id = 'smartslope-01');
