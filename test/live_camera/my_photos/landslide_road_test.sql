-- Landslide that broke the road (aerial photo). MANUAL path – use only if you are not running the bridge.
-- 1. Upload 99999999-9999-4999-8999-999999999999.jpg to Storage → smartslope-live-camera → smartslope-01/
-- 2. Run this. Expect: HIGH RISK, banner "LANDSLIDE + ROAD COLLAPSE + FALLEN TREE – road closed",
--    slope slides, road cracks + sunken section + cones, tree across the road, traffic stops.
insert into public.camera_frames (id, device_id, captured_at, storage_path, baseline_id, vision)
values ('99999999-9999-4999-8999-999999999999', 'smartslope-01', now(),
        'smartslope-01/99999999-9999-4999-8999-999999999999.jpg', null,
        '{"relevant":true,"situation":"slide","also":["road_collapse","fallen_tree"],"confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":0,"vehicle_count":0,"road_occupancy":"empty"}')
on conflict (id) do update set captured_at = now(), vision = excluded.vision;

-- Earthquake version of the same photo (shaking + landslide + broken road):
-- update public.camera_frames set captured_at = now(),
--   vision = '{"relevant":true,"situation":"earthquake","also":["slide","road_collapse"],"confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":0,"vehicle_count":0}'
-- where id = '99999999-9999-4999-8999-999999999999';
