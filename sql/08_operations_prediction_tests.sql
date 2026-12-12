-- SmartSlope 2026: additive, review with project administrator before running.
-- Run SQL 01 and 03 from this bundle first. No existing table is dropped.
-- Intended for one classroom device, not a publicly deployed safety service.
BEGIN;
CREATE TABLE IF NOT EXISTS public.mlr_models (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  version text NOT NULL,
  intercept double precision NOT NULL,
  coef_soil double precision NOT NULL,
  coef_rain double precision NOT NULL,
  coef_tilt double precision NOT NULL,
  coef_vibration double precision NOT NULL,
  mae double precision,
  rmse double precision,
  baseline_mae double precision,
  baseline_rmse double precision,
  training_samples integer NOT NULL DEFAULT 0,
  validation_samples integer NOT NULL DEFAULT 0,
  trained_at timestamptz NOT NULL DEFAULT now(),
  active boolean NOT NULL DEFAULT false,
  notes text,
  UNIQUE (device_id, version)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_smartslope_one_active_model
  ON public.mlr_models (device_id) WHERE active;

CREATE TABLE IF NOT EXISTS public.tilt_predictions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  model_id bigint REFERENCES public.mlr_models(id),
  source_reading_id bigint NOT NULL REFERENCES public.slope_readings(id),
  issued_at timestamptz NOT NULL DEFAULT now(),
  due_at timestamptz NOT NULL,
  current_tilt_deg double precision NOT NULL,
  predicted_tilt_deg double precision NOT NULL,
  no_change_baseline_deg double precision NOT NULL,
  actual_tilt_deg double precision,
  actual_at timestamptz,
  UNIQUE (source_reading_id, model_id)
);
CREATE INDEX IF NOT EXISTS idx_tilt_predictions_due ON public.tilt_predictions(device_id,due_at DESC);

CREATE TABLE IF NOT EXISTS public.experiment_runs (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  started_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  started_at timestamptz NOT NULL DEFAULT now(),
  target_due_at timestamptz NOT NULL,
  completed_at timestamptz,
  source_reading_id bigint REFERENCES public.slope_readings(id),
  soil_pct double precision,
  rain_pct double precision,
  tilt_t0_deg double precision,
  vib_last_60s double precision,
  actual_t10_deg double precision,
  scenario text NOT NULL DEFAULT 'controlled experiment',
  notes text,
  status text NOT NULL DEFAULT 'RUNNING' CHECK(status IN('RUNNING','COMPLETED','CANCELLED'))
);
CREATE INDEX IF NOT EXISTS idx_exp_runs_time ON public.experiment_runs(device_id,started_at DESC);

CREATE TABLE IF NOT EXISTS public.actuator_states (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  recorded_at timestamptz NOT NULL DEFAULT now(),
  source_reading_id bigint REFERENCES public.slope_readings(id),
  traffic_light text NOT NULL DEFAULT 'UNKNOWN'
    CHECK(traffic_light IN('GREEN','YELLOW','RED','UNKNOWN')),
  barrier text NOT NULL DEFAULT 'UNKNOWN' CHECK(barrier IN('OPEN','CLOSED','UNKNOWN')),
  servo_angle_deg double precision,
  buzzer_on boolean,
  voice_on boolean,
  control_source text NOT NULL DEFAULT 'ESP32_LOCAL',
  note text
);
CREATE INDEX IF NOT EXISTS idx_actuator_states_time ON public.actuator_states(device_id,recorded_at DESC);

CREATE TABLE IF NOT EXISTS public.test_evidence (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  case_number integer NOT NULL CHECK(case_number BETWEEN 1 AND 7),
  expected_result text NOT NULL,
  observed_result text NOT NULL,
  passed boolean,
  source_reading_id bigint REFERENCES public.slope_readings(id),
  warning_delay_ms integer,
  notes text,
  tested_at timestamptz NOT NULL DEFAULT now(),
  tested_by uuid REFERENCES auth.users(id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS idx_test_evidence_time ON public.test_evidence(device_id,tested_at DESC);

-- Authenticated demo-team users may read the prototype's one-device records.
-- Review access policies before deploying to a broader audience.
DO $$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['mlr_models','tilt_predictions','experiment_runs','actuator_states','test_evidence'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
    EXECUTE format('GRANT SELECT ON public.%I TO authenticated',t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', 'read '||t, t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (device_id = ''smartslope-01'')', 'read '||t, t);
  END LOOP;
END $$;
-- Model deployment and actuator writes are for authorized administrators / device backend ONLY.
-- User-entered test evidence and controlled-run records may be written by authenticated prototype users.
GRANT INSERT, UPDATE ON public.experiment_runs TO authenticated;
GRANT INSERT ON public.test_evidence TO authenticated;
GRANT USAGE, SELECT ON SEQUENCE public.experiment_runs_id_seq, public.test_evidence_id_seq TO authenticated;
DROP POLICY IF EXISTS "experiment run insert" ON public.experiment_runs;
CREATE POLICY "experiment run insert" ON public.experiment_runs FOR INSERT TO authenticated
 WITH CHECK(device_id='smartslope-01' AND started_by=auth.uid());
DROP POLICY IF EXISTS "experiment run update" ON public.experiment_runs;
CREATE POLICY "experiment run update" ON public.experiment_runs FOR UPDATE TO authenticated
 USING(device_id='smartslope-01' AND started_by=auth.uid())
 WITH CHECK(device_id='smartslope-01' AND started_by=auth.uid());
DROP POLICY IF EXISTS "test evidence insert" ON public.test_evidence;
CREATE POLICY "test evidence insert" ON public.test_evidence FOR INSERT TO authenticated
 WITH CHECK(device_id='smartslope-01' AND tested_by=auth.uid());
-- Do not enable client INSERT or UPDATE on mlr_models / actuator_states / tilt_predictions.
-- Prediction writes should be made by an authenticated scheduled Edge Function or administrator.
COMMIT;
