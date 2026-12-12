-- SmartSlope 25: AI analysis of recorded photos, done ONCE and stored.
-- Written only by the edge function smartslope-cctv-vision (service role). Signed-in users can read.
-- One row per photo: viewing the same photo again always shows the same saved answer.
create table if not exists public.smartslope_photo_vision (
  photo_key    text primary key,              -- 'high_risk_photos:31' or 'incident_media:<id>'
  source_table text not null,
  source_id    text not null,
  device_id    text,
  captured_at  timestamptz,                   -- when the camera took the photo
  vision       jsonb not null,                -- situation, also, confidence, people_count, vehicle_count, weather, summary …
  model        text not null,                 -- which AI model answered
  analysed_at  timestamptz not null default now(),
  analysed_by  uuid,                          -- the signed-in user whose view triggered the analysis
  image_sha256 text                           -- fingerprint of the exact image that was analysed
);
create index if not exists smartslope_photo_vision_device_time on public.smartslope_photo_vision (device_id, captured_at desc);

alter table public.smartslope_photo_vision enable row level security;
revoke all on public.smartslope_photo_vision from anon, authenticated;
grant select on public.smartslope_photo_vision to authenticated;
drop policy if exists "signed in read photo vision" on public.smartslope_photo_vision;
create policy "signed in read photo vision" on public.smartslope_photo_vision
  for select to authenticated using (true);
-- No insert/update/delete policy: browsers cannot write or change an AI result.

-- Check
select count(*) as analysed_photos from public.smartslope_photo_vision;
