-- SmartSlope v4: review and run ONLY after migrations 01, 03 and 08.
-- Additive. Does not modify/delete existing readings or incident records.
-- Classroom/prototype system: NOT a certified public warning service.
BEGIN;

-- Preserve both acquisition and upload time when offline logs are replayed.
ALTER TABLE public.slope_readings ADD COLUMN IF NOT EXISTS sample_uid text;
ALTER TABLE public.slope_readings ADD COLUMN IF NOT EXISTS sampled_at timestamptz;
ALTER TABLE public.slope_readings ADD COLUMN IF NOT EXISTS wifi_rssi_dbm integer;
ALTER TABLE public.slope_readings ADD COLUMN IF NOT EXISTS buffered_count integer;
CREATE UNIQUE INDEX IF NOT EXISTS slope_readings_device_sample_uid
  ON public.slope_readings(device_id, sample_uid);

CREATE TABLE IF NOT EXISTS public.smartslope_roles (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('admin','operator','viewer')),
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.smartslope_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_roles FROM anon, authenticated;
GRANT SELECT ON public.smartslope_roles TO authenticated;
DROP POLICY IF EXISTS "read my role" ON public.smartslope_roles;
CREATE POLICY "read my role" ON public.smartslope_roles FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
-- IMPORTANT: Only the project administrator assigns roles in SQL/secure backend.
-- For initial operator, an administrator executes:
-- INSERT INTO public.smartslope_roles(user_id, role) VALUES ('<auth-uid>', 'admin');

CREATE TABLE IF NOT EXISTS public.smartslope_alert_cases (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL,
  source_kind text NOT NULL CHECK (source_kind IN ('warning','high_risk')),
  source_id bigint NOT NULL,
  source_started_at timestamptz NOT NULL,
  state text NOT NULL DEFAULT 'OPEN' CHECK (state IN ('OPEN','ACKNOWLEDGED','ESCALATED','CLOSED')),
  assigned_to uuid REFERENCES auth.users(id),
  acknowledged_by uuid REFERENCES auth.users(id),
  acknowledged_at timestamptz,
  escalated_at timestamptz,
  closed_by uuid REFERENCES auth.users(id),
  closed_at timestamptz,
  note text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (source_kind,source_id)
);
CREATE INDEX IF NOT EXISTS smartslope_case_dashboard_idx
  ON public.smartslope_alert_cases(device_id,source_started_at DESC);
ALTER TABLE public.smartslope_alert_cases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_alert_cases FROM anon, authenticated;
GRANT SELECT ON public.smartslope_alert_cases TO authenticated;
DROP POLICY IF EXISTS "signed in read alert cases" ON public.smartslope_alert_cases;
CREATE POLICY "signed in read alert cases" ON public.smartslope_alert_cases
  FOR SELECT TO authenticated USING (device_id = 'smartslope-01');

CREATE TABLE IF NOT EXISTS public.smartslope_alert_audit (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  case_id bigint NOT NULL REFERENCES public.smartslope_alert_cases(id),
  action text NOT NULL,
  actor_id uuid REFERENCES auth.users(id),
  detail text,
  occurred_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.smartslope_alert_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_alert_audit FROM anon, authenticated;
GRANT SELECT ON public.smartslope_alert_audit TO authenticated;
DROP POLICY IF EXISTS "signed in read alert audit" ON public.smartslope_alert_audit;
CREATE POLICY "signed in read alert audit" ON public.smartslope_alert_audit
  FOR SELECT TO authenticated USING (
    EXISTS (SELECT 1 FROM public.smartslope_alert_cases c
            WHERE c.id = case_id AND c.device_id = 'smartslope-01')
  );

CREATE TABLE IF NOT EXISTS public.smartslope_notification_queue (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  case_id bigint NOT NULL REFERENCES public.smartslope_alert_cases(id),
  destination text NOT NULL CHECK (destination IN ('telegram_ops','email_ops')),
  purpose text NOT NULL CHECK (purpose IN ('HIGH_RISK','ESCALATION')),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','SENDING','SENT','FAILED')),
  attempt_count integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  last_error text,
  UNIQUE(case_id,destination,purpose)
);
ALTER TABLE public.smartslope_notification_queue ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_notification_queue FROM anon,authenticated;
GRANT SELECT ON public.smartslope_notification_queue TO authenticated;
DROP POLICY IF EXISTS "signed in read notification status" ON public.smartslope_notification_queue;
CREATE POLICY "signed in read notification status" ON public.smartslope_notification_queue
  FOR SELECT TO authenticated USING (
    EXISTS(SELECT 1 FROM public.smartslope_alert_cases c
           WHERE c.id=case_id AND c.device_id='smartslope-01')
  );

-- An event creates exactly one case, even when the device retries its message.
CREATE OR REPLACE FUNCTION public.smartslope_sync_case() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE k text; c_id bigint;
BEGIN
  k := CASE WHEN TG_TABLE_NAME = 'high_risk_events' THEN 'high_risk' ELSE 'warning' END;
  IF NEW.device_id IS DISTINCT FROM 'smartslope-01' THEN RETURN NEW; END IF;
  INSERT INTO public.smartslope_alert_cases(device_id,source_kind,source_id,source_started_at)
  VALUES (NEW.device_id,k,NEW.id,COALESCE(NEW.started_at,now()))
  ON CONFLICT(source_kind,source_id) DO NOTHING;
  IF k = 'high_risk' THEN
    SELECT id INTO c_id FROM public.smartslope_alert_cases WHERE source_kind=k AND source_id=NEW.id;
    INSERT INTO public.smartslope_notification_queue(case_id,destination,purpose)
    VALUES (c_id,'telegram_ops','HIGH_RISK'),(c_id,'email_ops','HIGH_RISK')
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS smartslope_case_from_warning ON public.warning_events;
CREATE TRIGGER smartslope_case_from_warning AFTER INSERT ON public.warning_events
  FOR EACH ROW EXECUTE FUNCTION public.smartslope_sync_case();
DROP TRIGGER IF EXISTS smartslope_case_from_highrisk ON public.high_risk_events;
CREATE TRIGGER smartslope_case_from_highrisk AFTER INSERT ON public.high_risk_events
  FOR EACH ROW EXECUTE FUNCTION public.smartslope_sync_case();
-- Backfill existing records, without treating past cases as freshly received emergencies.
INSERT INTO public.smartslope_alert_cases(device_id,source_kind,source_id,source_started_at,state)
SELECT device_id,'warning',id,COALESCE(started_at,now()),
       CASE WHEN ended_at IS NULL THEN 'OPEN' ELSE 'CLOSED' END
FROM public.warning_events WHERE device_id='smartslope-01'
ON CONFLICT DO NOTHING;
INSERT INTO public.smartslope_alert_cases(device_id,source_kind,source_id,source_started_at,state)
SELECT device_id,'high_risk',id,COALESCE(started_at,now()),
       CASE WHEN ended_at IS NULL THEN 'OPEN' ELSE 'CLOSED' END
FROM public.high_risk_events WHERE device_id='smartslope-01'
ON CONFLICT DO NOTHING;

-- Operators can act only on an existing event. Every state change is audited.
CREATE OR REPLACE FUNCTION public.smartslope_case_action(
  p_kind text,p_source_id bigint,p_action text,p_note text DEFAULT NULL,p_assignee uuid DEFAULT NULL
) RETURNS public.smartslope_alert_cases
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE current_user_id uuid := auth.uid(); role_name text; c public.smartslope_alert_cases;
BEGIN
  IF current_user_id IS NULL THEN RAISE EXCEPTION 'Sign-in required'; END IF;
  SELECT role INTO role_name FROM public.smartslope_roles WHERE user_id=current_user_id;
  IF role_name NOT IN ('admin','operator') OR role_name IS NULL THEN
    RAISE EXCEPTION 'Operator permission required'; END IF;
  IF p_action NOT IN ('ACKNOWLEDGE','ASSIGN','ESCALATE','CLOSE','NOTE')
     OR p_kind NOT IN ('warning','high_risk') THEN RAISE EXCEPTION 'Invalid action'; END IF;
  IF length(COALESCE(p_note,''))>1000 THEN RAISE EXCEPTION 'Note too long'; END IF;
  SELECT * INTO c FROM public.smartslope_alert_cases
  WHERE source_kind=p_kind AND source_id=p_source_id AND device_id='smartslope-01'
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown event'; END IF;
  IF c.state='CLOSED' THEN RAISE EXCEPTION 'Closed alerts cannot be changed'; END IF;
  IF p_action='ACKNOWLEDGE' THEN
    IF c.acknowledged_at IS NOT NULL THEN RAISE EXCEPTION 'Already acknowledged'; END IF;
    UPDATE public.smartslope_alert_cases SET state='ACKNOWLEDGED',
      acknowledged_at=now(), acknowledged_by=current_user_id,
      updated_at=now(),note=COALESCE(p_note,note) WHERE id=c.id RETURNING * INTO c;
  ELSIF p_action='ASSIGN' THEN
    IF p_assignee IS NULL OR NOT EXISTS
      (SELECT 1 FROM public.smartslope_roles WHERE user_id=p_assignee AND role IN('admin','operator')) THEN
      RAISE EXCEPTION 'Assign an existing operator'; END IF;
    UPDATE public.smartslope_alert_cases SET assigned_to=p_assignee,updated_at=now()
      WHERE id=c.id RETURNING * INTO c;
  ELSIF p_action='ESCALATE' THEN
    UPDATE public.smartslope_alert_cases SET state='ESCALATED',escalated_at=now(),
      updated_at=now(),note=COALESCE(p_note,note) WHERE id=c.id RETURNING * INTO c;
    IF p_kind='high_risk' THEN
      INSERT INTO public.smartslope_notification_queue(case_id,destination,purpose)
      VALUES (c.id,'telegram_ops','ESCALATION'),(c.id,'email_ops','ESCALATION')
      ON CONFLICT DO NOTHING;
    END IF;
  ELSIF p_action='CLOSE' THEN
    IF c.acknowledged_at IS NULL THEN RAISE EXCEPTION 'Acknowledge before closing'; END IF;
    IF length(trim(COALESCE(p_note,'')))<5 THEN RAISE EXCEPTION 'Closure reason required (5+ characters)'; END IF;
    UPDATE public.smartslope_alert_cases SET state='CLOSED',closed_by=current_user_id,
      closed_at=now(),updated_at=now(),note=p_note WHERE id=c.id RETURNING * INTO c;
  ELSE
    IF length(trim(COALESCE(p_note,'')))<2 THEN RAISE EXCEPTION 'Note required'; END IF;
    UPDATE public.smartslope_alert_cases SET note=p_note,updated_at=now()
      WHERE id=c.id RETURNING * INTO c;
  END IF;
  INSERT INTO public.smartslope_alert_audit(case_id,action,actor_id,detail)
    VALUES(c.id,p_action,current_user_id,p_note);
  RETURN c;
END; $$;
REVOKE ALL ON FUNCTION public.smartslope_case_action(text,bigint,text,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.smartslope_case_action(text,bigint,text,text,uuid) TO authenticated;

-- Server-side timeout escalation is idempotent, and never fakes human acknowledgement.
CREATE OR REPLACE FUNCTION public.smartslope_escalate_overdue()
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE n integer;
BEGIN
  WITH overdue AS (
    UPDATE public.smartslope_alert_cases
    SET state='ESCALATED',escalated_at=now(),updated_at=now()
    WHERE source_kind='high_risk' AND state='OPEN' AND acknowledged_at IS NULL
      AND source_started_at <= now()-interval '5 minutes'
      AND source_started_at > now()-interval '24 hours'
    RETURNING id
  ), audits AS (
    INSERT INTO public.smartslope_alert_audit(case_id,action,detail)
    SELECT id,'AUTO_ESCALATE','No acknowledgement within 5 minutes' FROM overdue
    RETURNING case_id
  ), queued AS (
    INSERT INTO public.smartslope_notification_queue(case_id,destination,purpose)
    SELECT id,'telegram_ops','ESCALATION' FROM overdue
    UNION ALL SELECT id,'email_ops','ESCALATION' FROM overdue
    ON CONFLICT DO NOTHING RETURNING id
  )
  SELECT count(*)::integer INTO n FROM audits;
  RETURN n;
END; $$;
REVOKE ALL ON FUNCTION public.smartslope_escalate_overdue() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.smartslope_escalate_overdue() TO service_role;

-- Only the trusted backend may claim jobs; the claim and status change are atomic.
CREATE OR REPLACE FUNCTION public.smartslope_claim_notifications(p_limit int DEFAULT 8)
RETURNS SETOF public.smartslope_notification_queue
LANGUAGE sql SECURITY DEFINER SET search_path=public,pg_temp AS $$
  WITH chosen AS (
    SELECT id FROM public.smartslope_notification_queue
    WHERE (status IN ('PENDING','FAILED') AND attempt_count<4)
       OR (status='SENDING' AND claimed_at < now()-interval '3 minutes' AND attempt_count<4)
    ORDER BY id LIMIT LEAST(GREATEST(p_limit,1),20) FOR UPDATE SKIP LOCKED
  ) UPDATE public.smartslope_notification_queue q
    SET status='SENDING',claimed_at=now(),attempt_count=q.attempt_count+1
    FROM chosen WHERE q.id=chosen.id RETURNING q.*;
$$;
REVOKE ALL ON FUNCTION public.smartslope_claim_notifications(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.smartslope_claim_notifications(integer) TO service_role;

CREATE TABLE IF NOT EXISTS public.smartslope_calibration (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL DEFAULT 'smartslope-01',
  sensor text NOT NULL CHECK(sensor IN('SOIL','RAIN','MPU6050','SW420','DHT11')),
  reference_condition text NOT NULL CHECK(reference_condition IN('DRY','SOAKED','LEVEL','CHECK')),
  measured_raw double precision NOT NULL,
  measured_at timestamptz NOT NULL DEFAULT now(),
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  notes text
);
ALTER TABLE public.smartslope_calibration ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_calibration FROM anon,authenticated;
GRANT SELECT,INSERT ON public.smartslope_calibration TO authenticated;
GRANT USAGE,SELECT ON SEQUENCE public.smartslope_calibration_id_seq TO authenticated;
DROP POLICY IF EXISTS "read calibration" ON public.smartslope_calibration;
CREATE POLICY "read calibration" ON public.smartslope_calibration FOR SELECT TO authenticated
  USING(device_id='smartslope-01');
DROP POLICY IF EXISTS "operator calibration" ON public.smartslope_calibration;
CREATE POLICY "operator calibration" ON public.smartslope_calibration FOR INSERT TO authenticated
  WITH CHECK(device_id='smartslope-01' AND recorded_by=auth.uid() AND
    EXISTS(SELECT 1 FROM public.smartslope_roles WHERE user_id=auth.uid() AND role IN('admin','operator')));

CREATE TABLE IF NOT EXISTS public.smartslope_thresholds (
  device_id text PRIMARY KEY,
  tilt_warning_deg double precision NOT NULL DEFAULT 3,
  tilt_high_deg double precision NOT NULL DEFAULT 5,
  changed_at timestamptz NOT NULL DEFAULT now(),
  changed_by uuid REFERENCES auth.users(id),
  CONSTRAINT threshold_range CHECK(tilt_warning_deg>0 AND tilt_high_deg>tilt_warning_deg AND tilt_high_deg<=45)
);
INSERT INTO public.smartslope_thresholds(device_id) VALUES ('smartslope-01') ON CONFLICT DO NOTHING;
ALTER TABLE public.smartslope_thresholds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_thresholds FROM anon,authenticated;
GRANT SELECT ON public.smartslope_thresholds TO authenticated;
DROP POLICY IF EXISTS "read thresholds" ON public.smartslope_thresholds;
CREATE POLICY "read thresholds" ON public.smartslope_thresholds FOR SELECT TO authenticated
 USING(device_id='smartslope-01');
CREATE TABLE IF NOT EXISTS public.smartslope_threshold_audit (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  device_id text NOT NULL,
  old_warning double precision NOT NULL,old_high double precision NOT NULL,
  new_warning double precision NOT NULL,new_high double precision NOT NULL,
  changed_by uuid REFERENCES auth.users(id),changed_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.smartslope_threshold_audit ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_threshold_audit FROM anon,authenticated;
GRANT SELECT ON public.smartslope_threshold_audit TO authenticated;
DROP POLICY IF EXISTS "read threshold audit" ON public.smartslope_threshold_audit;
CREATE POLICY "read threshold audit" ON public.smartslope_threshold_audit FOR SELECT TO authenticated
  USING(device_id='smartslope-01');
CREATE OR REPLACE FUNCTION public.smartslope_set_thresholds(p_warning double precision,p_high double precision)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE r public.smartslope_thresholds;
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.smartslope_roles WHERE user_id=auth.uid() AND role='admin') THEN
   RAISE EXCEPTION 'Admin only'; END IF;
 IF p_warning <= 0 OR p_high <= p_warning OR p_high >45 THEN RAISE EXCEPTION 'Invalid thresholds';END IF;
 SELECT * INTO r FROM public.smartslope_thresholds WHERE device_id='smartslope-01' FOR UPDATE;
 UPDATE public.smartslope_thresholds SET tilt_warning_deg=p_warning,tilt_high_deg=p_high,
  changed_at=now(),changed_by=auth.uid() WHERE device_id='smartslope-01';
 INSERT INTO public.smartslope_threshold_audit(device_id,old_warning,old_high,new_warning,new_high,changed_by)
 VALUES('smartslope-01',r.tilt_warning_deg,r.tilt_high_deg,p_warning,p_high,auth.uid());
END; $$;
REVOKE ALL ON FUNCTION public.smartslope_set_thresholds(double precision,double precision) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.smartslope_set_thresholds(double precision,double precision) TO authenticated;

CREATE TABLE IF NOT EXISTS public.smartslope_actuator_test_commands (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 device_id text NOT NULL,
 target text NOT NULL CHECK(target IN('BARRIER','LIGHT')),
 state text NOT NULL DEFAULT 'PENDING' CHECK(state IN('PENDING','ACKNOWLEDGED','REJECTED','EXPIRED')),
 requested_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL DEFAULT now()+interval '15 seconds',
 acknowledged_at timestamptz,
 measured_delay_ms integer,
 requested_by uuid NOT NULL REFERENCES auth.users(id)
);
ALTER TABLE public.smartslope_actuator_test_commands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.smartslope_actuator_test_commands FROM anon,authenticated;
GRANT SELECT ON public.smartslope_actuator_test_commands TO authenticated;
DROP POLICY IF EXISTS "read test commands" ON public.smartslope_actuator_test_commands;
CREATE POLICY "read test commands" ON public.smartslope_actuator_test_commands FOR SELECT TO authenticated
 USING(device_id='smartslope-01');
CREATE OR REPLACE FUNCTION public.smartslope_request_actuator_test(p_target text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE last_row public.slope_readings; new_id bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.smartslope_roles WHERE user_id=auth.uid() AND role='admin') THEN
   RAISE EXCEPTION 'Admin only'; END IF;
 IF p_target NOT IN('BARRIER','LIGHT') THEN RAISE EXCEPTION 'Unsupported output'; END IF;
 SELECT * INTO last_row FROM public.slope_readings WHERE device_id='smartslope-01'
 ORDER BY created_at DESC LIMIT 1;
 IF last_row.id IS NULL OR last_row.created_at<now()-interval '45 seconds'
 OR last_row.tilt_deg IS NULL OR last_row.sensor_status IS DISTINCT FROM 'OK'
 OR last_row.risk_level NOT IN('NORMAL','LOW_RISK') THEN
   RAISE EXCEPTION 'Cannot test: stale, faulty, uncalibrated or elevated-risk device'; END IF;
 INSERT INTO public.smartslope_actuator_test_commands(device_id,target,requested_by)
 VALUES('smartslope-01',p_target,auth.uid()) RETURNING id INTO new_id;
 RETURN new_id;
END; $$;
REVOKE ALL ON FUNCTION public.smartslope_request_actuator_test(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.smartslope_request_actuator_test(text) TO authenticated;
-- Firmware must independently reject commands unless in supervised TEST mode.

CREATE TABLE IF NOT EXISTS public.smartslope_public_settings(
 device_id text PRIMARY KEY,enabled boolean NOT NULL DEFAULT false,
 updated_at timestamptz NOT NULL DEFAULT now());
INSERT INTO public.smartslope_public_settings(device_id) VALUES('smartslope-01') ON CONFLICT DO NOTHING;
REVOKE ALL ON public.smartslope_public_settings FROM anon,authenticated;
CREATE OR REPLACE FUNCTION public.smartslope_public_snapshot()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE r public.slope_readings;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.smartslope_public_settings WHERE device_id='smartslope-01' AND enabled)
 THEN RETURN jsonb_build_object('published',false); END IF;
 SELECT * INTO r FROM public.slope_readings WHERE device_id='smartslope-01'
 ORDER BY created_at DESC LIMIT 1;
 RETURN jsonb_build_object('published',true,'device','SmartSlope demonstration prototype',
   'last_update',r.created_at,'condition',CASE
    WHEN r.id IS NULL OR r.created_at < now()-interval '45 seconds' THEN 'OFFLINE'
    WHEN r.tilt_deg IS NULL OR r.sensor_status IS DISTINCT FROM 'OK' THEN 'FAULT'
    WHEN r.risk_level IN('HIGH_RISK','DANGER') THEN 'HIGH_RISK'
    WHEN r.risk_level='WARNING' THEN 'WARNING'
    WHEN r.risk_level='NORMAL' THEN 'NORMAL' ELSE 'UNKNOWN' END,
    'notice','Experimental classroom model, not a certified emergency warning');
END; $$;
REVOKE ALL ON FUNCTION public.smartslope_public_snapshot() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.smartslope_public_snapshot() TO anon,authenticated;
-- Public status is OFF by default. Admin must explicitly enable in SQL after review.

COMMIT;
