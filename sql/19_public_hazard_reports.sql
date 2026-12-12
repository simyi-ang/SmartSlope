-- SmartSlope v11 – optional. Community hazard reports from the public status page (QR on site).
-- Apply after 10_operations_secure_additive.sql. Additive only: one new table, policies and a trigger.
--
-- • Anyone with the public page can SUBMIT a report (no login): category, short description, optional location/contact.
-- • Only signed-in operators / admins can READ and REVIEW reports.
-- • Built-in flood protection: at most 30 public reports per 10 minutes for the site.
-- • No photos from the public are accepted (keeps storage private and avoids personal data).
begin;

create table if not exists public.smartslope_public_reports (
  id           uuid primary key default gen_random_uuid(),
  created_at   timestamptz not null default now(),
  device_id    text not null default 'smartslope-01' check (device_id = 'smartslope-01'),
  category     text not null check (category in ('mud_on_road','crack','bulging_wall','tilted_tree','rockfall','flood','other')),
  description  text not null check (char_length(btrim(description)) between 5 and 500),
  lat          double precision check (lat between -90 and 90),
  lon          double precision check (lon between -180 and 180),
  contact      text check (contact is null or char_length(contact) <= 120),
  status       text not null default 'new' check (status in ('new','reviewing','confirmed','dismissed')),
  reviewed_by  uuid references auth.users(id),
  reviewed_at  timestamptz
);
create index if not exists smartslope_public_reports_time on public.smartslope_public_reports (created_at desc);

alter table public.smartslope_public_reports enable row level security;
revoke all on public.smartslope_public_reports from anon, authenticated;
grant insert (category, description, lat, lon, contact) on public.smartslope_public_reports to anon, authenticated;
grant select on public.smartslope_public_reports to authenticated;
grant update (status, reviewed_by, reviewed_at) on public.smartslope_public_reports to authenticated;

drop policy if exists "public can report" on public.smartslope_public_reports;
create policy "public can report" on public.smartslope_public_reports for insert to anon, authenticated
  with check (status = 'new' and device_id = 'smartslope-01' and reviewed_by is null);

drop policy if exists "operators read reports" on public.smartslope_public_reports;
create policy "operators read reports" on public.smartslope_public_reports for select to authenticated
  using (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

drop policy if exists "operators review reports" on public.smartslope_public_reports;
create policy "operators review reports" on public.smartslope_public_reports for update to authenticated
  using (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')))
  with check (exists (select 1 from public.smartslope_roles r where r.user_id = (select auth.uid()) and r.role in ('admin','operator')));

create or replace function public.smartslope_public_report_guard() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if (select count(*) from public.smartslope_public_reports where created_at > now() - interval '10 minutes') >= 30 then
    raise exception 'Too many reports right now – please try again in a few minutes.' using errcode = 'P0001';
  end if;
  new.created_at := now(); new.status := 'new'; new.reviewed_by := null; new.reviewed_at := null;
  new.description := btrim(new.description);
  return new;
end $$;
revoke all on function public.smartslope_public_report_guard() from public, anon, authenticated;
drop trigger if exists smartslope_public_report_guard on public.smartslope_public_reports;
create trigger smartslope_public_report_guard before insert on public.smartslope_public_reports
  for each row execute function public.smartslope_public_report_guard();

commit;

-- Review queue (operators): select created_at, category, description, lat, lon, status from public.smartslope_public_reports order by created_at desc;
