-- SmartSlope live camera test WITHOUT the bridge PC.
-- Run in Supabase -> SQL Editor, ONE STEP AT A TIME, while the Flutter app is open on 3D Twin (signed in, LIVE).
-- Each step stamps the photo with now(); the twin only uses photos younger than 45 s, so watch the twin right after you run a step.
-- Vision JSON below is a hand-written TEST label (what Gemini would return). It proves the pipeline + decision logic, not the AI.

-- 0. CHECK SETUP (all three must be true / 1). If not, apply sql/16_live_camera.sql first.
select to_regclass('public.camera_frames') is not null                                        as camera_table,
       (select count(*) from storage.buckets where id = 'smartslope-live-camera')               as bucket,
       exists(select from pg_publication_tables where pubname = 'supabase_realtime'
              and schemaname = 'public' and tablename = 'camera_frames')                        as realtime;
-- After uploading the 4 photos (see README), this must list 4 files:
select name, created_at from storage.objects
 where bucket_id = 'smartslope-live-camera' and name like 'smartslope-01/%-%' order by name;

-- 1. DRY / CLEAR photo (also becomes the dry baseline for soil darkening)
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('11111111-1111-4111-8111-111111111111', 'smartslope-01', now(),
        'smartslope-01/11111111-1111-4111-8111-111111111111.jpg',
        '11111111-1111-4111-8111-111111111111',
        '{"relevant":true,"situation":"clear","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;
-- Expect: photo on the 3D camera screen (green border), card "ESP32-CAM 0 s ago", badges "Daylight · No slide / flood".

-- 2. RAIN photo (compared with the dry baseline from step 1)
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('22222222-2222-4222-8222-222222222222', 'smartslope-01', now(),
        'smartslope-01/22222222-2222-4222-8222-222222222222.jpg',
        '11111111-1111-4111-8111-111111111111',
        '{"relevant":true,"situation":"clear","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;
-- Expect: rain + haze in the scene, darker wet ground, badges "Rain · Soil xx% darker". Level does NOT become HIGH RISK.

-- 3. FLOOD photo
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('33333333-3333-4333-8333-333333333333', 'smartslope-01', now(),
        'smartslope-01/33333333-3333-4333-8333-333333333333.jpg',
        '11111111-1111-4111-8111-111111111111',
        '{"relevant":true,"situation":"flood","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":true}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;
-- Expect: HIGH RISK, "Because: Camera photo shows a FLOOD on the road", red light, barrier closed, cars stop,
--         muddy water spreads on the road, red border on the 3D camera screen.

-- 4. LANDSLIDE photo
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('44444444-4444-4444-8444-444444444444', 'smartslope-01', now(),
        'smartslope-01/44444444-4444-4444-8444-444444444444.jpg',
        '11111111-1111-4111-8111-111111111111',
        '{"relevant":true,"situation":"slide","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;
-- Expect: HIGH RISK "Camera photo shows a LANDSLIDE", slide animation, debris on the road, barrier closed.

-- 5. ALL CLEAR again: re-run STEP 1. A fresh relevant clear photo releases the camera HIGH RISK.

-- 6. STALE test: run nothing for 45 s. The screen border turns amber and the card says the photo is stale.
--    (An existing photo closure stays latched until a clear photo arrives - that is intentional.)

-- 7. SAFETY test: an unrelated image must NOT close the road. Re-uses the flood picture but labels it unrelated.
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('33333333-3333-4333-8333-333333333333', 'smartslope-01', now(),
        'smartslope-01/33333333-3333-4333-8333-333333333333.jpg', null,
        '{"relevant":false,"situation":"flood","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision, baseline_id = null;
-- Expect (start from a CLEAR state, i.e. run step 1 first): badge "Unrelated image", level does not change.

-- CLEAN UP (removes only these four test rows; delete the 4 files in Storage from the dashboard)
delete from public.camera_frames where id in ('11111111-1111-4111-8111-111111111111','22222222-2222-4222-8222-222222222222',
                                              '33333333-3333-4333-8333-333333333333','44444444-4444-4444-8444-444444444444');
