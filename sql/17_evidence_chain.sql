-- Apply after 08, 10 and 16. New incident records only. SHA-256 is built into PostgreSQL.
begin;
create table if not exists public.smartslope_evidence_chain(
 seq bigint primary key, source_table text not null, detail jsonb not null,
 previous_hash text not null, entry_hash text not null
);
alter table public.smartslope_evidence_chain enable row level security;
revoke all on public.smartslope_evidence_chain from public, anon, authenticated;
grant select on public.smartslope_evidence_chain to authenticated;
drop policy if exists evidence_chain_read on public.smartslope_evidence_chain;
create policy evidence_chain_read on public.smartslope_evidence_chain for select to authenticated using
(exists(select 1 from public.smartslope_roles where user_id=auth.uid() and role in ('operator','admin')));
create or replace function public.smartslope_chain_entry() returns trigger language plpgsql security definer
set search_path=pg_catalog as $$
declare prev text; n bigint; body jsonb:=to_jsonb(new); h text;
begin
 if tg_table_name='camera_frames' and coalesce(body->'vision'->>'situation','') not in ('slide','flood') then return new; end if;
 if tg_table_name='actuator_states' and coalesce(body->>'barrier','')<>'CLOSED' then return new; end if;
 if tg_table_name='slope_readings' and coalesce(body->>'sensor_status','')<>'FAULT'
    and coalesce(body->>'risk_level','') not in ('HIGH_RISK','DANGER') then return new; end if;
 perform pg_advisory_xact_lock(83803,17);
 select entry_hash,seq into prev,n from public.smartslope_evidence_chain order by seq desc limit 1;
 n:=coalesce(n,0)+1;prev:=coalesce(prev,repeat('0',64));
 h:=encode(sha256(convert_to(jsonb_build_array(n,prev,tg_table_name,body)::text,'UTF8')),'hex');
 insert into public.smartslope_evidence_chain values (n,tg_table_name,body,prev,h);
 return new;
end $$;
revoke all on function public.smartslope_chain_entry() from public,anon,authenticated;
do $$ declare t text; begin
 foreach t in array array['slope_readings','actuator_states','smartslope_alert_audit','camera_frames'] loop
 execute format('drop trigger if exists engineering_chain on public.%I',t);
 execute format('create trigger engineering_chain after insert %s on public.%I for each row execute function public.smartslope_chain_entry()',case when t='camera_frames' then 'or update of vision' else '' end,t);
 end loop;
end $$;
commit;
-- Verify independently and keep an external copy of the latest (seq,entry_hash).
-- This query returns rows with broken links, missing interior rows or modified payloads.
with links as (
 select *,lag(entry_hash,1,repeat('0',64)) over(order by seq) as expected_prev,row_number() over(order by seq) as expected_seq
 from public.smartslope_evidence_chain)
select seq from links where seq<>expected_seq or previous_hash<>expected_prev or entry_hash<>
encode(sha256(convert_to(jsonb_build_array(seq,previous_hash,source_table,detail)::text,'UTF8')),'hex');
