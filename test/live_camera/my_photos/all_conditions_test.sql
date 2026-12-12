-- SmartSlope v10 – test EVERY camera condition with your own 4 photos.
-- 1. Upload the 4 JPGs to Storage → smartslope-live-camera → smartslope-01/ (same names).
-- 2. Run my_photos_test.sql STEP A once (creates the photo rows). Run STEP B, C, E once too.
-- 3. Then run ONE block below at a time (highlight it → Run). Watch the 3D Twin card for ~10 s.
--    Each block re-uses an uploaded photo and only changes what the "AI" says about it.
-- Tip: after a disaster test, run W1 (clear) to reopen the road before the next one.


-- ===================== WEATHER =====================

-- W1  Clear, sunny  →  expect: NORMAL, bright sun. Also REOPENS the road after any closure
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '55555555-5555-4555-8555-555555555555';

-- W2  Cloudy  →  expect: NORMAL, darker sky
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"cloudy","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '55555555-5555-4555-8555-555555555555';

-- W3  Fog  →  expect: WARNING + amber banner, thick fog in 3D
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"fog","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '55555555-5555-4555-8555-555555555555';

-- W4  Drizzle  →  expect: NORMAL, light thin rain
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"drizzle","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- W5  Rain  →  expect: NORMAL, rain + wet road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- W6  Heavy rain  →  expect: WARNING, dense rain, muddy water in drains
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"heavy_rain","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- W7  Thunderstorm  →  expect: WARNING, lightning flashes + bolts, muddy drains
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"storm","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';


-- ===================== DISASTERS (each closes the road: red light, barrier down, traffic stops) =====================

-- H1  Landslide  →  expect: HIGH RISK, slope slides, debris on road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"slide","confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '66666666-6666-4666-8666-666666666666';

-- H2  Landslide + flood (debris flow)  →  expect: HIGH RISK, slide + muddy water over road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"debris_flow","confidence":"high","weather":"heavy_rain","surface_crack_or_shift":false,"mud_runoff_detected":true,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '66666666-6666-4666-8666-666666666666';

-- H3  Rockfall  →  expect: HIGH RISK, rocks fall onto the road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"rockfall","confidence":"high","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '66666666-6666-4666-8666-666666666666';

-- H4  Flood  →  expect: HIGH RISK, muddy water across the road, river rises
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"flood","confidence":"high","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":true,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- H5  Earthquake  →  expect: HIGH RISK, view shakes, road cracks, rocks fall
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"earthquake","confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '88888888-8888-4888-8888-888888888888';

-- H6  Road cracked / collapsed  →  expect: HIGH RISK, broken road, sunken slabs, cones
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"road_collapse","confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '88888888-8888-4888-8888-888888888888';

-- H7  Tsunami / water surge  →  expect: HIGH RISK, wave rolls in and floods the site
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"tsunami","confidence":"high","weather":"storm","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- H8  Fallen tree  →  expect: HIGH RISK, tree falls across the road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"fallen_tree","confidence":"high","weather":"storm","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- H9  Fire / smoke  →  expect: HIGH RISK, flames and smoke on the crest
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"wildfire","confidence":"high","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '66666666-6666-4666-8666-666666666666';

-- H10  Flood with people and cars  →  expect: HIGH RISK + "4 people and 2 vehicles in the danger zone", red rings
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"flood","confidence":"high","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":true,"people_count":4,"vehicle_count":2,"road_occupancy":"both"}' where id = '77777777-7777-4777-8777-777777777777';


-- ===================== EARLY WARNINGS (road stays open) =====================

-- E1  Crack only  →  expect: WARNING + amber banner (needs tilt >= 5 or vibration >= 80 to close)
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"clear","surface_crack_or_shift":true,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '88888888-8888-4888-8888-888888888888';

-- E2  Mud runoff only  →  expect: WARNING + amber banner, muddy drains
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"rain","surface_crack_or_shift":false,"mud_runoff_detected":true,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '77777777-7777-4777-8777-777777777777';

-- E3  Possible landslide, LOW confidence  →  expect: WARNING "Possible landslide – verify". Road NOT closed
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"slide","confidence":"low","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '66666666-6666-4666-8666-666666666666';

-- E4  Clear road with people and cars  →  expect: NORMAL, figures and cars shown on the road
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"clear","confidence":"high","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":3,"vehicle_count":2,"road_occupancy":"both"}' where id = '55555555-5555-4555-8555-555555555555';


-- ===================== CAMERA PROBLEMS (never close or reopen the road) =====================

-- P1  Unrelated image  →  expect: Red banner "Unrelated image – check the camera"
update public.camera_frames set captured_at = now(), vision = '{"relevant":false,"situation":"clear","confidence":"high","weather":"clear","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '55555555-5555-4555-8555-555555555555';

-- P2  Blurred / blocked lens  →  expect: WARNING + amber banner "Photo unclear"
update public.camera_frames set captured_at = now(), vision = '{"relevant":true,"situation":"uncertain","confidence":"low","weather":"uncertain","surface_crack_or_shift":false,"mud_runoff_detected":false,"people_count":-1,"vehicle_count":-1,"road_occupancy":"unknown"}' where id = '88888888-8888-4888-8888-888888888888';

-- P3  AI check failed  →  expect: Red banner "AI check unavailable"
update public.camera_frames set captured_at = now(), vision = '{"error":"Vision unavailable"}' where id = '55555555-5555-4555-8555-555555555555';
