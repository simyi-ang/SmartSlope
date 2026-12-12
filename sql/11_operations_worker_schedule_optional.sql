-- OPTIONAL. Run ONLY after deploying smartslope-operations-worker with
-- verify_jwt=false and auth:'secret'; also configure TELEGRAM_* or RESEND secrets.
-- Existing smartslope_ai_cron_secret must already be a Vault secret containing
-- a private Supabase sb_secret_... key. Do not paste keys into SQL.
-- This is a separate worker; DO NOT recreate the existing AI every-3-minutes job.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM vault.decrypted_secrets WHERE name='smartslope_ai_cron_secret')
 THEN RAISE EXCEPTION 'Missing Vault secret (not Edge Function Secrets)'; END IF;
END $$;
SELECT cron.schedule('smartslope-operations-every-minute','* * * * *',$$
 SELECT net.http_post(
   url:='https://fvtlwwowqkgwfyohaolz.supabase.co/functions/v1/smartslope-operations-worker',
   headers:=jsonb_build_object('Content-Type','application/json',
     'apikey',(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='smartslope_ai_cron_secret' LIMIT 1)),
   body:='{}'::jsonb,timeout_milliseconds:=20000);
$$);
-- Stop: SELECT cron.unschedule('smartslope-operations-every-minute');
