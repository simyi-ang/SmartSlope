-- Run this in Supabase SQL Editor if the twin shows "No fresh camera photo".

-- 1) Are the photo rows there, and how old are they? (age must be under 45 s when you look at the twin)
select id, captured_at, now() - captured_at as age, storage_path, vision->>'situation' as situation
from public.camera_frames order by captured_at desc limit 5;

-- 2) Are the files really in Storage with the exact same names? (file_found must be true for every row)
select f.id, f.storage_path,
       exists(select 1 from storage.objects o
              where o.bucket_id = 'smartslope-live-camera' and o.name = f.storage_path) as file_found
from public.camera_frames f order by f.captured_at desc limit 5;

-- 3) Is the table in Realtime? (must return 1 row)
select * from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'camera_frames';

-- 4) Server clock – compare with your PC clock (more than 30 s difference = sync Windows time)
select now();
