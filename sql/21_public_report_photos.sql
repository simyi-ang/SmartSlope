-- SmartSlope v13 – optional. Citizen "eyes on the slope": a photo with a community hazard report.
-- Apply AFTER 19_public_hazard_reports.sql. Additive only.
--
-- Privacy & abuse protection
--  • Photos go to a PRIVATE bucket. The public can only UPLOAD (no list, no read, no overwrite, no delete).
--  • The page strips EXIF/GPS by redrawing the image in the browser and shrinks it to ≤ 1280 px JPEG.
--  • Bucket limits: 2 MB, JPEG/PNG/WebP only; path must be public/<uuid>.jpg; the existing 30-per-10-min limit applies.
--  • Only signed-in operators/admins can view photos; python/public_report_analyzer.py (operator login) asks Gemini
--    whether the photo shows an early-warning sign and writes the result to "vision" for the operators to review.
begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('smartslope-public-reports', 'smartslope-public-reports', false, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 2097152, allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "public uploads report photo" on storage.objects;
create policy "public uploads report photo" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'smartslope-public-reports'
              and name ~ '^public/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$');

drop policy if exists "operators read report photos" on storage.objects;
create policy "operators read report photos" on storage.objects for select to authenticated
  using (bucket_id = 'smartslope-public-reports'
         and exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

alter table public.smartslope_public_reports
  add column if not exists photo_path text check (photo_path is null or photo_path ~ '^public/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$'),
  add column if not exists vision jsonb,
  add column if not exists vision_at timestamptz;

grant insert (photo_path) on public.smartslope_public_reports to anon, authenticated;
grant update (vision, vision_at, status) on public.smartslope_public_reports to authenticated;   -- RLS: operators only

commit;

-- Check:
-- select created_at, category, description, photo_path, vision->>'sign' as ai_sign, vision->>'consistent' as consistent, status
-- from public.smartslope_public_reports order by created_at desc limit 20;
