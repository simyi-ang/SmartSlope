-- After migration 10. Camera writer is an existing SmartSlope operator or admin.
begin;
create table if not exists public.camera_frames(
 id uuid primary key, device_id text not null check(device_id='smartslope-01'),
 captured_at timestamptz not null, storage_path text not null unique,
 baseline_id uuid references public.camera_frames(id) deferrable initially deferred,
 vision jsonb, check(storage_path=device_id||'/'||id::text||'.jpg')
);
create index if not exists camera_frames_recent on public.camera_frames(device_id,captured_at desc);
create table if not exists public.camera_baseline_requests(
 device_id text primary key check(device_id='smartslope-01'), request_id uuid not null default gen_random_uuid()
);
alter table public.camera_frames enable row level security;
alter table public.camera_baseline_requests enable row level security;
revoke all on public.camera_frames,public.camera_baseline_requests from anon,authenticated;
grant select,insert on public.camera_frames to authenticated;
grant update(vision) on public.camera_frames to authenticated;
grant select,insert,update on public.camera_baseline_requests to authenticated;
do $$
declare t text;
begin
 foreach t in array array['camera_frames','camera_baseline_requests'] loop
 execute format('drop policy if exists camera_read on public.%I',t);
 execute format('create policy camera_read on public.%I for select to authenticated using(true)',t);
 execute format('drop policy if exists camera_write on public.%I',t);
 execute format('create policy camera_write on public.%I for all to authenticated using(exists(select 1 from public.smartslope_roles where user_id=auth.uid() and role in (''operator'',''admin''))) with check(exists(select 1 from public.smartslope_roles where user_id=auth.uid() and role in (''operator'',''admin'')))',t);
 end loop;
 if not exists(select from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='camera_frames') then
 alter publication supabase_realtime add table public.camera_frames;
 end if;
end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('smartslope-live-camera','smartslope-live-camera',false,2097152,array['image/jpeg']) on conflict(id) do nothing;
drop policy if exists live_camera_read on storage.objects;
create policy live_camera_read on storage.objects for select to authenticated using(bucket_id='smartslope-live-camera' and (storage.foldername(name))[1]='smartslope-01');
drop policy if exists live_camera_upload on storage.objects;
create policy live_camera_upload on storage.objects for insert to authenticated with check(bucket_id='smartslope-live-camera'
 and (storage.foldername(name))[1]='smartslope-01' and exists(select from public.smartslope_roles where user_id=auth.uid() and role in('operator','admin')));
do $$
declare t text;
begin
 foreach t in array array['incident_media','high_risk_photos'] loop
 if to_regclass('public.'||t) is not null and not exists(select from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
 execute format('alter publication supabase_realtime add table public.%I',t);
 end if;
 end loop;
end $$;

create or replace function public.request_camera_baseline(p_device text) returns void language sql
security invoker set search_path=public as $$
 insert into public.camera_baseline_requests(device_id) values(p_device)
 on conflict(device_id) do update set request_id=gen_random_uuid();
$$;
revoke all on function public.request_camera_baseline(text) from public,anon;
grant execute on function public.request_camera_baseline(text) to authenticated;

commit;
