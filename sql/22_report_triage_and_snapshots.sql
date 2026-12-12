-- SmartSlope v14 – public-report triage (Tab 2 map) + incident snapshots (live AI CCTV).
-- Apply AFTER 19_public_hazard_reports.sql and 21_public_report_photos.sql. Additive; safe to re-run.
--
--  • Statuses: new → reviewing → confirmed (✅ verified) / dismissed / duplicate → patrol (en route) → resolved
--  • Every status change is written to an append-only AUDIT LOG by a trigger (who, when, from → to, reason).
--  • Reporter trust per hashed device: verified/dismissed counts; a device with repeated dismissals is MUTED
--    (its reports never count toward automatic escalation). One report per device per 10 minutes.
--  • The reporter keeps a random TICKET and can see the status of THAT report only (no other data).
--  • Incident snapshots: the live AI CCTV frame (with boxes) is uploaded once per HIGH RISK episode.
begin;

-- ---------- 1. report columns ----------
alter table public.smartslope_public_reports drop constraint if exists smartslope_public_reports_status_check;
alter table public.smartslope_public_reports add constraint smartslope_public_reports_status_check
  check (status in ('new','reviewing','confirmed','dismissed','duplicate','patrol','resolved'));

alter table public.smartslope_public_reports
  add column if not exists ticket uuid not null default gen_random_uuid(),
  add column if not exists device_hash text check (device_hash is null or device_hash ~ '^[0-9a-f]{64}$'),
  add column if not exists gps_accuracy_m real check (gps_accuracy_m is null or gps_accuracy_m between 0 and 100000),
  add column if not exists hazard_tag text check (hazard_tag is null or hazard_tag in
      ('blocked_drain','wall_crack','fallen_tree','mud_on_asphalt','slope_crack','rockfall','flooding','other')),
  add column if not exists duplicate_of uuid references public.smartslope_public_reports(id) on delete set null,
  add column if not exists phash text check (phash is null or phash ~ '^[0-9a-f]{16}$'),
  add column if not exists operator_note text check (operator_note is null or char_length(operator_note) <= 300),
  add column if not exists patrol_at timestamptz,
  add column if not exists resolved_at timestamptz,
  add column if not exists location_source text check (location_source is null or location_source in ('gps','pin'));
create unique index if not exists smartslope_public_reports_ticket on public.smartslope_public_reports (ticket);
create index if not exists smartslope_public_reports_device on public.smartslope_public_reports (device_hash, created_at desc);

grant insert (ticket, device_hash, gps_accuracy_m, location_source) on public.smartslope_public_reports to anon, authenticated;
grant update (status, reviewed_by, reviewed_at, hazard_tag, duplicate_of, phash, operator_note, patrol_at, resolved_at)
  on public.smartslope_public_reports to authenticated;   -- RLS "operators review reports" still applies

-- ---------- 2. reporter trust ----------
create table if not exists public.smartslope_reporter_trust (
  device_hash text primary key check (device_hash ~ '^[0-9a-f]{64}$'),
  verified    int not null default 0,
  dismissed   int not null default 0,
  muted       boolean generated always as (dismissed >= 2 and dismissed > verified) stored,
  updated_at  timestamptz not null default now()
);
alter table public.smartslope_reporter_trust enable row level security;
revoke all on public.smartslope_reporter_trust from anon, authenticated;
grant select on public.smartslope_reporter_trust to authenticated;
drop policy if exists "operators read trust" on public.smartslope_reporter_trust;
create policy "operators read trust" on public.smartslope_reporter_trust for select to authenticated
  using (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

-- ---------- 3. append-only audit log ----------
create table if not exists public.smartslope_report_audit (
  id          bigint generated always as identity primary key,
  report_id   uuid not null references public.smartslope_public_reports(id) on delete cascade,
  created_at  timestamptz not null default now(),
  operator    uuid default auth.uid(),
  from_status text,
  to_status   text not null,
  hazard_tag  text,
  reason      text
);
create index if not exists smartslope_report_audit_report on public.smartslope_report_audit (report_id, created_at);
alter table public.smartslope_report_audit enable row level security;
revoke all on public.smartslope_report_audit from anon, authenticated;
grant select on public.smartslope_report_audit to authenticated;            -- no insert/update/delete for anyone: only the trigger writes
drop policy if exists "operators read audit" on public.smartslope_report_audit;
create policy "operators read audit" on public.smartslope_report_audit for select to authenticated
  using (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

create or replace function public.smartslope_report_after_update() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if new.status is distinct from old.status or new.hazard_tag is distinct from old.hazard_tag then
    insert into public.smartslope_report_audit (report_id, operator, from_status, to_status, hazard_tag, reason)
    values (new.id, auth.uid(), old.status, new.status, new.hazard_tag, new.operator_note);
  end if;
  if new.device_hash is not null and new.status is distinct from old.status and new.status in ('confirmed','dismissed') then
    insert into public.smartslope_reporter_trust as t (device_hash, verified, dismissed)
    values (new.device_hash, (new.status = 'confirmed')::int, (new.status = 'dismissed')::int)
    on conflict (device_hash) do update set verified = t.verified + excluded.verified, dismissed = t.dismissed + excluded.dismissed, updated_at = now();
  end if;
  return new;
end $$;
revoke all on function public.smartslope_report_after_update() from public, anon, authenticated;
drop trigger if exists smartslope_report_after_update on public.smartslope_public_reports;
create trigger smartslope_report_after_update after update on public.smartslope_public_reports
  for each row execute function public.smartslope_report_after_update();

-- ---------- 4. stricter insert guard (global + per device) ----------
create or replace function public.smartslope_public_report_guard() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if (select count(*) from public.smartslope_public_reports where created_at > now() - interval '10 minutes') >= 30 then
    raise exception 'Too many reports right now – please try again in a few minutes.' using errcode = 'P0001';
  end if;
  if new.device_hash is not null and exists (select 1 from public.smartslope_public_reports
       where device_hash = new.device_hash and created_at > now() - interval '10 minutes') then
    raise exception 'Too many reports from this device – one report per 10 minutes.' using errcode = 'P0001';
  end if;
  new.created_at := now(); new.status := 'new'; new.reviewed_by := null; new.reviewed_at := null;
  new.hazard_tag := null; new.duplicate_of := null; new.phash := null; new.operator_note := null; new.patrol_at := null; new.resolved_at := null;
  new.ticket := coalesce(new.ticket, gen_random_uuid());
  new.description := btrim(new.description);
  return new;
end $$;

-- ---------- 5. reporter status lookup (their own ticket only) ----------
create or replace function public.smartslope_report_status(p_ticket uuid) returns json
language sql stable security definer set search_path = pg_catalog, public as $$
  select json_build_object('status', status, 'hazard_tag', hazard_tag, 'created_at', created_at,
                           'updated_at', greatest(created_at, reviewed_at, patrol_at, resolved_at))
  from public.smartslope_public_reports where ticket = p_ticket
$$;
revoke all on function public.smartslope_report_status(uuid) from public;
grant execute on function public.smartslope_report_status(uuid) to anon, authenticated;

-- ---------- 6. incident snapshots (live AI CCTV / twin) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('smartslope-incident-snapshots', 'smartslope-incident-snapshots', false, 3145728, array['image/jpeg','image/png'])
on conflict (id) do update set public = false, file_size_limit = 3145728, allowed_mime_types = array['image/jpeg','image/png'];

drop policy if exists "operators write snapshots" on storage.objects;
create policy "operators write snapshots" on storage.objects for insert to authenticated
  with check (bucket_id = 'smartslope-incident-snapshots'
    and name ~ '^smartslope-01/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(jpg|png)$'
    and exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));
drop policy if exists "operators read snapshots" on storage.objects;
create policy "operators read snapshots" on storage.objects for select to authenticated
  using (bucket_id = 'smartslope-incident-snapshots'
    and exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

create table if not exists public.smartslope_incident_snapshots (
  id           uuid primary key default gen_random_uuid(),
  created_at   timestamptz not null default now(),
  device_id    text not null default 'smartslope-01' check (device_id = 'smartslope-01'),
  storage_path text not null unique check (storage_path ~ '^smartslope-01/[0-9a-f-]{36}\.(jpg|png)$'),
  source       text not null check (source in ('cctv','twin')),
  risk_level   text,
  telemetry    jsonb,
  created_by   uuid default auth.uid()
);
alter table public.smartslope_incident_snapshots enable row level security;
revoke all on public.smartslope_incident_snapshots from anon, authenticated;
grant select, insert on public.smartslope_incident_snapshots to authenticated;
drop policy if exists "operators snapshots" on public.smartslope_incident_snapshots;
create policy "operators snapshots" on public.smartslope_incident_snapshots for all to authenticated
  using (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')))
  with check (created_by = (select auth.uid()) and exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

commit;

-- Checks:
-- select status, count(*) from public.smartslope_public_reports group by 1;
-- select * from public.smartslope_report_audit order by created_at desc limit 20;
-- select * from public.smartslope_incident_snapshots order by created_at desc limit 5;

-- ---------------------------------------------------------------------------
-- 22b. Reviewer identity comes from the session, never from the browser.
--      Any status / tag change stamps reviewed_by = auth.uid() and reviewed_at = now().
-- ---------------------------------------------------------------------------
create or replace function public.smartslope_report_stamp_reviewer() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from old.status or new.hazard_tag is distinct from old.hazard_tag or new.operator_note is distinct from old.operator_note then
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
    if new.status = 'patrol' and old.status is distinct from 'patrol' then new.patrol_at := now(); end if;
    if new.status = 'resolved' and old.status is distinct from 'resolved' then new.resolved_at := now(); end if;
  end if;
  return new;
end $$;
drop trigger if exists smartslope_report_stamp_reviewer on public.smartslope_public_reports;
create trigger smartslope_report_stamp_reviewer before update on public.smartslope_public_reports
  for each row execute function public.smartslope_report_stamp_reviewer();
