-- ============================================================================
-- 05_views_quality.sql - Adatminoseg nezetek
-- Cel: orankent latszodjon, hany lekerdezes sikerult, mennyi jarmu es
-- jarat latszott, es hol vannak lyukak.
-- ============================================================================

-- Fetch statisztika orankent, feedtipusonkent
create or replace view kfg_vw_quality_hourly as
select
  trunc(r.fetched_at, 'hh24')                                   as ora,
  to_char(from_tz(cast(trunc(r.fetched_at, 'hh24') as timestamp), 'UTC') at time zone 'Europe/Budapest',
           'yyyy-mm-dd hh24:mi')                                as ora_budapest,
  r.feed_type,
  count(*)                                                      as lekerdezesek,
  sum(case when r.http_status = 200 then 1 else 0 end)          as sikeresek,
  sum(case when r.http_status = 200 then 0 else 1 end)          as hibasak,
  count(distinct trunc(r.fetched_at, 'mi'))                     as percek_lefedve,
  round(avg(case when r.payload_bytes > 0 then r.payload_bytes end)) as atlag_meret_b,
  min(r.fetched_at)                                             as elso_fetch,
  max(r.fetched_at)                                             as utolso_fetch
from kfg_rt_raw r
where r.feed_type <> 'GTFS_ZIP'
group by trunc(r.fetched_at, 'hh24'), r.feed_type;

-- Jarmuvek es jaratok lathatosaga orankent (a feldolgozott adatbol)
create or replace view kfg_vw_quality_obs_hourly as
select *
from (
  select trunc(observed_at, 'hh24') as ora,
         to_char(from_tz(cast(trunc(observed_at, 'hh24') as timestamp), 'UTC') at time zone 'Europe/Budapest',
                  'yyyy-mm-dd hh24:mi') as ora_budapest,
         'JARMU' as mi, count(distinct vehicle_id) as db
  from kfg_rt_vehicle_position
  group by trunc(observed_at, 'hh24')
  union all
  select trunc(observed_at, 'hh24'),
         to_char(from_tz(cast(trunc(observed_at, 'hh24') as timestamp), 'UTC') at time zone 'Europe/Budapest',
                  'yyyy-mm-dd hh24:mi'),
         'JARAT', count(distinct trip_id)
  from kfg_rt_trip_update
  group by trunc(observed_at, 'hh24')
  union all
  select trunc(observed_at, 'hh24'),
         to_char(from_tz(cast(trunc(observed_at, 'hh24') as timestamp), 'UTC') at time zone 'Europe/Budapest',
                  'yyyy-mm-dd hh24:mi'),
         'TU_SOR', count(*)
  from kfg_rt_trip_update
  group by trunc(observed_at, 'hh24')
);

-- Lyukak: olyan orak, ahol a sikeres fetchek szama alacsony (varhato ~60/perc)
create or replace view kfg_vw_quality_gaps as
select q.*,
       case when q.sikeresek < 45 then 'LYUK' else 'OK' end as allapot
from kfg_vw_quality_hourly q
where q.sikeresek < 45;

-- Feldolgozasi hatralek es hibas parse-ok
create or replace view kfg_vw_parse_backlog as
select raw_id, feed_type, fetched_at, parse_status, error_msg
from kfg_rt_raw
where parse_status in ('NEW','ERROR')
order by raw_id;

-- Utolso sikeres fetch feedtipusonkent (riasztashoz / monitorozashoz)
create or replace view kfg_vw_last_fetch as
select feed_type, max(fetched_at) as utolso_fetch,
       max(case when http_status = 200 then fetched_at end) as utolso_sikeres
from kfg_rt_raw
group by feed_type;
