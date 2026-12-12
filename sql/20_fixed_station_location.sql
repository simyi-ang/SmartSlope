-- SmartSlope v11.1 – the station has NO GPS module. Record its fixed, surveyed location once,
-- so the GPS map, the 3D twin location line and the weather pre-warning work.
-- Default = Tanjung Bungah, Penang (Lengkok Lembah Permai) – APPROXIMATE. Replace with your surveyed
-- coordinates (Google Maps: right-click the spot → copy the numbers). hdop 0 marks "surveyed, not GPS".
insert into public.gps_logs (device_id, created_at, latitude, longitude, fix, hdop)
values ('smartslope-01', now(), 5.4625, 100.2805, true, 0);

-- Check:
select device_id, created_at, latitude, longitude, fix, hdop
from public.gps_logs where device_id = 'smartslope-01' order by created_at desc limit 3;
