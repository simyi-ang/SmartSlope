-- OPTIONAL: use only after the Edge Function and assessment table are deployed.
-- Set up a Vault secret named 'smartslope_ai_cron_secret' holding a PRIVATE
-- Supabase secret API key (sb_secret_...), not the GROQ_API_KEY.
-- This example never pastes a secret value in the scheduled command itself.
-- Requires pg_cron and pg_net extensions enabled in Supabase.
-- IMPORTANT: only project administrators should configure this job.
-- Check Vault first, do not run if the secret name is missing.

SELECT name FROM vault.decrypted_secrets
WHERE name = 'smartslope_ai_cron_secret';

-- Before scheduling, fail clearly if the Vault secret is missing.
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name = 'smartslope_ai_cron_secret') THEN
    RAISE EXCEPTION 'Missing Supabase Vault secret smartslope_ai_cron_secret. Stop and configure it securely.';
  END IF;
END $$;

-- When the Vault secret above exists, run this *separately*:
-- The key is read by the scheduler at execution time.
-- Exactly one AI request every 3 minutes (480/day maximum if always running).
-- Repeated reading IDs are cached by the function, reducing model calls.

SELECT cron.schedule(
    'smartslope-ai-every-3-minutes',
    '*/3 * * * *',
    $$
    SELECT net.http_post(
      url := 'https://fvtlwwowqkgwfyohaolz.supabase.co/functions/v1/smartslope-ai-analysis',
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'apikey', (SELECT decrypted_secret FROM vault.decrypted_secrets
                   WHERE name = 'smartslope_ai_cron_secret' LIMIT 1)
      ),
      body := '{"device_id":"smartslope-01"}'::jsonb,
      timeout_milliseconds := 20000
    );
    $$
);

-- If you need to stop automatic AI calls, run:
-- SELECT cron.unschedule('smartslope-ai-every-3-minutes');
