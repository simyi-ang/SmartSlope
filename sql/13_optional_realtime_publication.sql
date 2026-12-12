-- OPTIONAL for faster incident workflow updates in Flutter.
-- Run after 10_operations_secure_additive.sql. Supabase Realtime must be enabled.
-- The RLS SELECT policies on smartslope_alert_cases still apply to viewers.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime') AND
     NOT EXISTS(SELECT 1 FROM pg_publication_tables
       WHERE pubname='supabase_realtime' AND schemaname='public'
         AND tablename='smartslope_alert_cases') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.smartslope_alert_cases;
  END IF;
END $$;
-- Confirm:
SELECT pubname,schemaname,tablename FROM pg_publication_tables
WHERE pubname='supabase_realtime'
 AND tablename IN ('slope_readings','ai_risk_assessments','smartslope_alert_cases');
