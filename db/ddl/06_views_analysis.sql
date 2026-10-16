-- ============================================================================
-- 06_views_analysis.sql - Elemzesi alapnezetek
-- Nehezebb aggregaciok (reliability mutatok, headway, hianyzo jaratok) a
-- kfg_metrics csomagban, idempot modon toltott aggregalt tablakban vannak.
-- ============================================================================

-- Megallosinti INDULASI keses-megfigyelesek a TripUpdates-bol.
--
-- FONTOS (MODSZERTAN.md 1.1): a BKK feedje a StopTimeEvent-ben NEM kuldi a
-- delay mezot - a realcity kiterjesztesben (gtfs-realtime-realcity.proto,
-- mezo 1006) azonban megkapjuk a MENETRENDI idopontokat is. A kesest ezert
-- a feed ket ertekebol szamoljuk:
--   keses_mp = becsult indulas (departure_time) - menetrendi indulas
--              (sched_departure_time)   [mindketto epoch mp]
-- Csak SCHEDULED sorokat nezunk (NO_DATA/SKIPPED kizarva).
create or replace view kfg_vw_dep_delay_obs as
select
  s.stu_id,
  s.trip_id,
  t.route_id,
  t.direction_id,
  t.vehicle_id,
  s.stop_id,
  s.stop_sequence,
  s.departure_time                             as becsult_indulas_epoch,
  s.sched_departure_time                       as menetrendi_indulas_epoch,
  (s.departure_time - s.sched_departure_time)  as keses_mp,
  s.departure_delay,
  s.departure_uncertainty,
  s.schedule_relationship,
  s.observed_at,
  trunc(cast(from_tz(s.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) as nap,
  to_number(to_char(from_tz(s.observed_at, 'UTC') at time zone 'Europe/Budapest', 'hh24')) as ora
from kfg_rt_stop_time_update s
join kfg_rt_trip_update t
  on t.raw_id = s.raw_id and t.trip_id = s.trip_id
where s.departure_time is not null
  and s.sched_departure_time is not null
  and (s.schedule_relationship is null or s.schedule_relationship = 0);

-- Menetrendi alap: kivalasztott vonalak jaratai megalloidokkel
create or replace view kfg_vw_scheduled_trips as
select
  r.route_id,
  r.route_short_name,
  r.route_type,
  t.trip_id,
  t.direction_id,
  t.service_id
from kfg_st_trip t
join kfg_st_route r on r.route_id = t.route_id
join kfg_chosen_route c on c.route_id = t.route_id;
