-- SmartSlope 24: make ESP32-CAM photos visible + live landslide demo
-- Run each PART separately in the Supabase SQL editor.

-- ============ PART A: check (read only) ============
-- A1. Is the photo bucket public?  (public must be true for /object/public/... links)
select id, public from storage.buckets where id = 'slope-photos';

-- A2. Do the newest photo files really exist, and are they bigger than 0 bytes?
select name, (metadata->>'size')::int as bytes, created_at
from storage.objects where bucket_id = 'slope-photos'
order by created_at desc limit 5;

-- A3. How many photo rows have no device_id (the app cannot see these)?
select count(*) filter (where device_id is null) as no_device, count(*) as total
from public.high_risk_photos;


-- ============ PART B: fix (safe to run again) ============
-- B1. Allow the public photo links to open (slope photos only, no personal data).
update storage.buckets set public = true where id = 'slope-photos';

-- B2. Give old rows a device_id (from their event, otherwise the station id).
update public.high_risk_photos p
set device_id = coalesce((select e.device_id from public.high_risk_events e where e.id = p.event_id), 'smartslope-01')
where p.device_id is null;

-- B3. Future camera uploads without device_id get it filled in automatically.
create or replace function public.smartslope_photo_device() returns trigger
language plpgsql as $$
begin
  if new.device_id is null then
    select e.device_id into new.device_id from public.high_risk_events e where e.id = new.event_id;
    new.device_id := coalesce(new.device_id, 'smartslope-01');
  end if;
  return new;
end $$;
drop trigger if exists smartslope_photo_device on public.high_risk_photos;
create trigger smartslope_photo_device before insert on public.high_risk_photos
  for each row execute function public.smartslope_photo_device();


-- ============ PART C: live landslide demo ============
-- Open Digital Twin (do not refresh). Run C1, C2, C3, C4 one by one, about 10 s apart.

-- C1. Normal
insert into public.slope_readings (device_id, created_at, sampled_at, soil_pct, rain_pct, rain_wet, vib_last_60s,
  tilt_deg, accel_x_g, accel_y_g, accel_z_g, temperature, humidity, sensor_status, risk_level, sample_uid)
values ('smartslope-01', now(), now(), 45, 5, false, 0, 0.40, 0.007, -0.004, 1.000, 29.0, 76, 'OK', 'NORMAL',
  'demo-landslide-1-' || extract(epoch from now())::bigint);

-- C2. Heavy rain starts
insert into public.slope_readings (device_id, created_at, sampled_at, soil_pct, rain_pct, rain_wet, vib_last_60s,
  tilt_deg, accel_x_g, accel_y_g, accel_z_g, temperature, humidity, sensor_status, risk_level, sample_uid)
values ('smartslope-01', now(), now(), 68, 72, true, 3, 0.90, 0.016, -0.010, 0.999, 26.5, 94, 'OK', 'WARNING',
  'demo-landslide-2-' || extract(epoch from now())::bigint);

-- C3. Soil saturated, slope starts to creep
insert into public.slope_readings (device_id, created_at, sampled_at, soil_pct, rain_pct, rain_wet, vib_last_60s,
  tilt_deg, accel_x_g, accel_y_g, accel_z_g, temperature, humidity, sensor_status, risk_level, sample_uid)
values ('smartslope-01', now(), now(), 86, 80, true, 18, 1.80, 0.031, -0.026, 0.998, 26.0, 96, 'OK', 'WARNING',
  'demo-landslide-3-' || extract(epoch from now())::bigint);

-- C4. Slope fails: HIGH RISK reading + high-risk event + camera photo (all at once)
with r as (
  insert into public.slope_readings (device_id, created_at, sampled_at, soil_pct, rain_pct, rain_wet, vib_last_60s,
    tilt_deg, accel_x_g, accel_y_g, accel_z_g, temperature, humidity, sensor_status, risk_level, sample_uid)
  values ('smartslope-01', now(), now(), 93, 85, true, 55, 3.60, 0.063, -0.052, 0.991, 25.8, 97, 'OK', 'HIGH_RISK',
    'demo-landslide-4-' || extract(epoch from now())::bigint)
  returning 1
), e as (
  insert into public.high_risk_events (device_id, started_at) values ('smartslope-01', now()) returning id
)
insert into public.high_risk_photos (device_id, created_at, event_id, trigger, image_url)
select 'smartslope-01', now(), e.id, 'demo-landslide',
  (select image_url from public.high_risk_photos          -- reuses your newest real camera photo
   where image_url like 'http%' and coalesce(trigger, '') <> 'demo-landslide'
   order by created_at desc limit 1)
from e, r;


-- ============ PART D: remove the demo (run when finished, safe to run again) ============
-- Deletes the demo rows AND every row that points to them (alert case, notification queue,
-- audit, motion events, ...), found automatically from the foreign keys. Real data is not touched.
create or replace function pg_temp.smartslope_purge(t regclass, ids bigint[]) returns void
language plpgsql as $$
declare r record; child bigint[];
begin
  if ids is null or cardinality(ids) = 0 then return; end if;
  for r in
    select c.conrelid::regclass as tbl, a.attname as col
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f' and c.confrelid = t and c.conrelid <> t
  loop
    if exists (select 1 from pg_attribute where attrelid = r.tbl and attname = 'id'
               and atttypid in ('int8'::regtype, 'int4'::regtype) and not attisdropped) then
      execute format('select array(select id::bigint from %s where %I = any($1))', r.tbl, r.col)
        into child using ids;
      perform pg_temp.smartslope_purge(r.tbl, child);   -- grandchildren first
    end if;
    execute format('delete from %s where %I = any($1)', r.tbl, r.col) using ids;
  end loop;
  execute format('delete from %s where id = any($1)', t) using ids;
end $$;

do $$
declare ev bigint[];
begin
  ev := array(select event_id from public.high_risk_photos where trigger = 'demo-landslide' and event_id is not null);
  perform pg_temp.smartslope_purge('public.high_risk_photos',
    array(select id::bigint from public.high_risk_photos where trigger = 'demo-landslide'));
  if to_regclass('public.smartslope_alert_cases') is not null then
    perform pg_temp.smartslope_purge('public.smartslope_alert_cases',
      array(select id::bigint from public.smartslope_alert_cases where source_kind = 'high_risk' and source_id = any(ev)));
  end if;
  perform pg_temp.smartslope_purge('public.high_risk_events', ev);
  perform pg_temp.smartslope_purge('public.slope_readings',
    array(select id::bigint from public.slope_readings
          where device_id = 'smartslope-01' and sample_uid like 'demo-landslide-%'));
end $$;

-- Check: both should be 0
select (select count(*) from public.slope_readings where sample_uid like 'demo-landslide-%') as demo_readings,
       (select count(*) from public.high_risk_photos where trigger = 'demo-landslide') as demo_photos;
