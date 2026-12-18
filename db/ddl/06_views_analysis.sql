-- ============================================================================
-- 06_views_analysis.sql - Elemzesi alapnezetek
-- Nehezebb aggregaciok (reliability mutatok, headway, hianyzo jaratok) a
-- kfg_metrics csomagban, idempot modon toltott aggregalt tablakban vannak.
-- ============================================================================

-- Megallosinti INDULASI keses-megfigyelesek a TripUpdates-bol.
--
-- FONTOS (METHODOLOGY.md 1.1): a BKK feedje a StopTimeEvent-ben NEM kuldi a
-- delay mezot - a realcity kiterjesztesben (gtfs-realtime-realcity.proto,
-- mezo 1006) azonban megkapjuk a MENETRENDI idopontokat is. A kesest ezert
-- a feed ket ertekebol szamoljuk:
--   keses_mp = becsult indulas (departure_time) - menetrendi indulas
--              (sched_departure_time)   [mindketto epoch mp]
-- Csak SCHEDULED sorokat nezunk (NO_DATA/SKIPPED kizarva).
-- A keses forrasa soronkent:
--   1) realcity ext (scheduled_departure) - ahol a feed kuldi
--   2) statikus GTFS a kfg_trip_map parositason at - ahol nem (pl. 4-6)
--
-- A szolgaltatasi nap kezdete a GTFS szerint "del minusz 12 ora", nem ejfel:
-- a ketto az oraatallitas ket napjan egy oraval elter.
-- A -5 perc es +3 ora kozotti savon kivuli keses hibas adat, kimarad; a
-- menetrendi ido nelkuli sorok (keses_mp = null) megmaradnak.
create or replace view kfg_vw_dep_delay_obs as
select stu_id, trip_id, route_id, direction_id, vehicle_id, stop_id, stop_sequence,
       becsult_indulas_epoch, menetrendi_indulas_epoch, keses_mp,
       departure_delay, departure_uncertainty, schedule_relationship, keses_forrasa,
       observed_at, nap, ora
from (
select
  s.stu_id,
  s.trip_id,
  t.route_id,
  t.direction_id,
  t.vehicle_id,
  s.stop_id,
  s.stop_sequence,
  s.departure_time                             as becsult_indulas_epoch,
  coalesce(s.sched_departure_time,
           case when m.static_trip_id is not null and st2.departure_secs is not null
                then round((cast(sys_extract_utc(from_tz(to_timestamp(t.trip_start_date, 'YYYYMMDD') + interval '12' hour,
                                                    'Europe/Budapest')) as date)
                      - date '1970-01-01') * 86400) - 43200 + st2.departure_secs
           end)                                as menetrendi_indulas_epoch,
  (s.departure_time
     - coalesce(s.sched_departure_time,
                case when m.static_trip_id is not null and st2.departure_secs is not null
                     then round((cast(sys_extract_utc(from_tz(to_timestamp(t.trip_start_date, 'YYYYMMDD') + interval '12' hour,
                                                         'Europe/Budapest')) as date)
                           - date '1970-01-01') * 86400) - 43200 + st2.departure_secs
                end))                         as keses_mp,
  s.departure_delay,
  s.departure_uncertainty,
  s.schedule_relationship,
  case when s.sched_departure_time is not null then 'realcity_ext'
       when m.static_trip_id is not null then 'static_gtfs'
  end                                          as keses_forrasa,
  s.observed_at,
  trunc(cast(from_tz(s.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) as nap,
  to_number(to_char(from_tz(s.observed_at, 'UTC') at time zone 'Europe/Budapest', 'hh24')) as ora
from kfg_rt_stop_time_update s
join kfg_rt_trip_update t
  on t.raw_id = s.raw_id and t.trip_id = s.trip_id
left join kfg_trip_map m
  on m.rt_trip_id = s.trip_id
left join kfg_st_stop_time st2
  on st2.trip_id = m.static_trip_id and st2.stop_sequence = s.stop_sequence
where s.departure_time is not null
  and (s.schedule_relationship is null or s.schedule_relationship = 0)
)
where keses_mp is null or keses_mp between -300 and 10800;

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
