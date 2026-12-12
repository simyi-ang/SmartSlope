-- SmartSlope v10 – optional. Apply after 17_evidence_chain.sql.
-- The camera can now report more hazard types (debris flow, rockfall, earthquake, road collapse,
-- tsunami, fallen tree, wildfire). This keeps those photos in the tamper-evident evidence chain too.
-- Nothing else changes: same table, same trigger, same hashing.
begin;
create or replace function public.smartslope_chain_entry() returns trigger language plpgsql security definer
set search_path=pg_catalog as $$
declare prev text; n bigint; body jsonb:=to_jsonb(new); h text;
begin
 if tg_table_name='camera_frames' and coalesce(body->'vision'->>'situation','') not in
    ('slide','flood','debris_flow','rockfall','earthquake','road_collapse','tsunami','fallen_tree','wildfire') then return new; end if;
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
commit;
