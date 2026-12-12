-- SmartSlope · RESCUE PLAN TEST with a real evidence photo (manual path – no bridge needed)
-- 1. Make sure 99999999-9999-4999-8999-999999999999.jpg is in Storage → smartslope-live-camera → smartslope-01/
--    (already uploaded for the landslide test? then skip this step – all tests below reuse that one photo).
-- 2. Run ONE block at a time in the Supabase SQL editor.
-- 3. In the 3D Twin: HIGH RISK pop-up → "Open response plan" → check the detected incident + people at risk,
--    then press "🎬 Simulate the rescue for the REAL incident now". Flutter card (Auto) updates within 10 s.
-- All blocks use the SAME photo row (the table requires storage_path = smartslope-01/<id>.jpg),
-- each block just replaces what the camera AI 'saw'. A photo counts for 3 minutes – run a block again to refresh it.

-- A) Landslide breaks the road, 3 people + 2 cars caught  → about 6 people at risk
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"slide","also":["road_collapse"],"confidence":"high","weather":"rain","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":3,"vehicle_count":2,"road_occupancy":"both"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- B) Earthquake + landslide + broken road in HEAVY RAIN, 2 people + 3 cars  → debris flow + earthquake + road collapse, about 7 at risk
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"earthquake","also":["slide","road_collapse"],"confidence":"high","weather":"heavy_rain","surface_crack_or_shift":true,"mud_runoff_detected":true,"people_count":2,"vehicle_count":3,"road_occupancy":"both"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- C) Storm: landslide + flood + fallen tree, 1 car trapped  → debris flow + fallen tree, boats + chainsaw crew
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"debris_flow","also":["flood","fallen_tree"],"confidence":"high","weather":"storm","surface_crack_or_shift":false,"mud_runoff_detected":true,"people_count":0,"vehicle_count":1,"road_occupancy":"vehicles"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- D) Same landslide, road already EMPTY (SmartSlope closed it in time)  → 0 people at risk, clearance plan only
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"slide","also":["road_collapse"],"confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":0,"vehicle_count":0,"road_occupancy":"empty"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- E) Low-confidence photo  → only "POSSIBLE landslide – confirm on site", no automatic search
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"slide","also":[],"confidence":"low","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":1,"vehicle_count":0,"road_occupancy":"people"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- Check what the app will read (newest first):
select id, captured_at, vision->>'situation' as situation, vision->'also' as also, vision->>'weather' as weather,
       vision->>'people_count' as people, vision->>'vehicle_count' as vehicles
from public.camera_frames where device_id = 'smartslope-01' order by captured_at desc limit 3;

-- Afterwards: put the original landslide label back (or just leave it – it expires after 3 minutes):
-- update public.camera_frames set vision = '{"relevant":true,"situation":"slide","also":["road_collapse","fallen_tree"],"confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":0,"vehicle_count":0,"road_occupancy":"empty"}'
-- where id = '99999999-9999-4999-8999-999999999999';
