-- SmartSlope: test with your own 4 photos
-- 1. Upload the 4 JPGs (keep the file names) to Storage → bucket smartslope-live-camera → folder smartslope-01/
-- 2. Open the twin (Live mode), then run ONE step at a time and wait ~10 s between steps.
-- baseline_id is null because these photos show different places (a soil-darkness comparison would be meaningless).

-- STEP A  Daylight (sunny, clear) → NORMAL, bright lighting. Also clears any earlier closure.
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('55555555-5555-4555-8555-555555555555','smartslope-01',now(),
        'smartslope-01/55555555-5555-4555-8555-555555555555.jpg',null,
        '{"relevant":true,"situation":"clear","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at=now(), vision=excluded.vision;

-- STEP B  Heavy rain / storm → rain + dark sky in the twin, stays NORMAL/WARNING (rain alone never closes the road)
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('77777777-7777-4777-8777-777777777777','smartslope-01',now(),
        'smartslope-01/77777777-7777-4777-8777-777777777777.jpg',null,
        '{"relevant":true,"situation":"clear","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at=now(), vision=excluded.vision;

-- STEP C  Road cracked / collapsed → HIGH RISK, red light, barrier down, traffic stops
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('88888888-8888-4888-8888-888888888888','smartslope-01',now(),
        'smartslope-01/88888888-8888-4888-8888-888888888888.jpg',null,
        '{"relevant":true,"situation":"slide","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at=now(), vision=excluded.vision;

-- STEP D  Reset with daylight (re-run STEP A), then:
-- STEP E  Landslide (rock/soil falling) → HIGH RISK + slide animation
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('66666666-6666-4666-8666-666666666666','smartslope-01',now(),
        'smartslope-01/66666666-6666-4666-8666-666666666666.jpg',null,
        '{"relevant":true,"situation":"slide","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":true}')
on conflict (id) do update set captured_at=now(), vision=excluded.vision;

-- EXTRA  Same crack photo but "crack only" (no slide verdict) → should NOT close the road by itself.
--        Insert a tilt reading of 5.6° first and run this within 15 s → closes (photo + sensor agree).
-- update public.camera_frames set captured_at=now(),
--   vision='{"relevant":true,"situation":"clear","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false}'
-- where id='88888888-8888-4888-8888-888888888888';

-- CLEAN-UP (then delete the 4 files in Storage)
-- delete from public.camera_frames where id in ('55555555-5555-4555-8555-555555555555','66666666-6666-4666-8666-666666666666',
--   '77777777-7777-4777-8777-777777777777','88888888-8888-4888-8888-888888888888');
