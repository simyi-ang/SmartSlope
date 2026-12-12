-- SmartSlope AI assessment storage: additive only (does not change teammate tables).
-- Run in the SAME Supabase project containing public.slope_readings.
BEGIN;
CREATE TABLE IF NOT EXISTS public.ai_risk_assessments (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id TEXT NOT NULL,
  latest_reading_id BIGINT NOT NULL REFERENCES public.slope_readings(id) ON DELETE RESTRICT,
  source_sampled_at TIMESTAMPTZ NOT NULL,
  evaluated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  risk_level TEXT NOT NULL CHECK (risk_level IN ('NORMAL','WARNING','HIGH_RISK','INSUFFICIENT_DATA')),
  data_quality TEXT NOT NULL CHECK (data_quality IN ('COMPLETE','INCOMPLETE','STALE','INVALID')),
  explanation TEXT NOT NULL,
  reasons JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(reasons)='array'),
  recommended_action TEXT NOT NULL,
  analyzed_rows INTEGER NOT NULL CHECK (analyzed_rows BETWEEN 1 AND 20),
  model TEXT NOT NULL DEFAULT 'openai/gpt-oss-20b',
  analysis_version TEXT NOT NULL DEFAULT 'groq-prototype-v1',
  CONSTRAINT ai_risk_one_assessment_per_reading UNIQUE (device_id, latest_reading_id)
);
CREATE INDEX IF NOT EXISTS idx_ai_risk_device_time
  ON public.ai_risk_assessments(device_id, evaluated_at DESC);
ALTER TABLE public.ai_risk_assessments ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.ai_risk_assessments TO authenticated;
-- For this single-device classroom project: all signed-in team users can read.
-- For multi-owner deployments, replace with a membership table / device-specific ACL.
DROP POLICY IF EXISTS "SmartSlope authenticated read AI assessments" ON public.ai_risk_assessments;
CREATE POLICY "SmartSlope authenticated read AI assessments"
  ON public.ai_risk_assessments FOR SELECT TO authenticated
  USING (device_id = 'smartslope-01');
-- No INSERT/UPDATE/DELETE privileges/policies for Flutter clients.
REVOKE INSERT, UPDATE, DELETE ON public.ai_risk_assessments FROM anon, authenticated;
-- Publish the new results to Flutter Realtime, without duplicate publication entries.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime')
    AND NOT EXISTS (
      SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime'
      AND schemaname='public' AND tablename='ai_risk_assessments'
    ) THEN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.ai_risk_assessments;
  END IF;
END $$;
COMMIT;
-- Verification:
SELECT id, device_id, risk_level, data_quality, evaluated_at
FROM public.ai_risk_assessments ORDER BY id DESC LIMIT 5;
