-- Model trained on EXTERNAL field data (Pukrongta et al. 2025, Mendeley, CC BY 4.0).
-- RESULT: it does NOT beat the no-change baseline (hold-out MAE 0.0734 vs 0.0734 deg).
-- All learned coefficients are ~0, so it behaves like 'tilt stays the same'.
-- Safe to load (inserted INACTIVE). Activate only to demonstrate the pipeline, and say so.
-- Review before running; this creates INACTIVE model coefficients.
-- Only promote after validation. Example activation is deliberately omitted.
INSERT INTO public.mlr_models
(device_id,version,intercept,coef_soil,coef_rain,coef_tilt,coef_vibration,
 mae,rmse,baseline_mae,baseline_rmse,training_samples,validation_samples,active,notes)
VALUES('smartslope-01','mlr-mendeley-v1',
0.0003130016171477951,-5.471154699725736e-06,-5.132889877902571e-05,
1,-0.0007058920010660191,
0.07342957283696189,0.09592881864859053,0.07340627729034714,
0.09587684993304842,25512,6379,FALSE,
'Source: Pukrongta et al. 2025, Mendeley Data doi:10.17632/9w43sg73bt.1 (CC BY 4.0), Node1+Node2 RawData. Chronological holdout; prototype only')
ON CONFLICT(device_id,version) DO UPDATE SET
intercept=EXCLUDED.intercept,coef_soil=EXCLUDED.coef_soil,
coef_rain=EXCLUDED.coef_rain,coef_tilt=EXCLUDED.coef_tilt,
coef_vibration=EXCLUDED.coef_vibration,mae=EXCLUDED.mae,rmse=EXCLUDED.rmse,
baseline_mae=EXCLUDED.baseline_mae,baseline_rmse=EXCLUDED.baseline_rmse,
training_samples=EXCLUDED.training_samples,validation_samples=EXCLUDED.validation_samples;
