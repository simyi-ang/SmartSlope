-- Safe read-only checks; no changes.
SELECT table_name FROM information_schema.tables
 WHERE table_schema='public' AND table_name IN
 ('mlr_models','tilt_predictions','experiment_runs','actuator_states','test_evidence')
 ORDER BY table_name;
SELECT id, device_id, version, training_samples, validation_samples, mae, rmse, baseline_mae, baseline_rmse, active
 FROM public.mlr_models ORDER BY trained_at DESC LIMIT 5;
SELECT device_id, recorded_at, traffic_light, barrier, buzzer_on, voice_on
 FROM public.actuator_states ORDER BY recorded_at DESC LIMIT 5;
SELECT case_number, tested_at, passed, warning_delay_ms
 FROM public.test_evidence ORDER BY tested_at DESC LIMIT 10;
