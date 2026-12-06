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

-- Lyukak: olyan orak, ahol a sikeres fetchek szama a vart 75%-a ala esik.
-- TU/VP percenkent (~60/ora), ALERTS minden 5. percben (~12/ora) fut.
create or replace view kfg_vw_quality_gaps as
select q.*,
       'LYUK' as allapot
from kfg_vw_quality_hourly q
where q.sikeresek < case q.feed_type when 'ALERTS' then 9 else 45 end;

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

-- Folyamatossagi bizonyitek: a jelenlegi, megszakitas nelkuli futasi szakasz
-- kezdete es hossza ezredmasodperc-pontossaggal. A mertek a ket fo RT feed
-- (TRIP_UPDATES + VEHICLE_POSITIONS): megszakitas = 5 percnél hosszabb szunet
-- a sikeres (HTTP 200) lekerdezeseik soraban (a gyujto percenkent fut, igy
-- 5 perc hiany mar tenyleges leallas, nem egy rovid halozati meglass).
create or replace view kfg_vw_uptime as
with s as (
  select r.fetched_at,
         r.fetched_at - lag(r.fetched_at) over (order by r.fetched_at) as res
  from kfg_rt_raw r
  where r.http_status = 200
    and r.feed_type in ('TRIP_UPDATES','VEHICLE_POSITIONS')
),
run as (
  select max(case when res > interval '5' minute then fetched_at end) as run_start,
         min(fetched_at) as elso_egyaltalan
  from s
),
-- a gyujtes kezdete: a legkorabbi oras aggregatum napja (permanent, a
-- retencio nem torli); friss telepitesnel meg nincs aggregatum - akkor
-- az elso nyers fetch az anchor. A retencio a nyers sorokat torli/uresiti,
-- ezert az MIN(fetched_at) onmagaban nem lenne stabil anchor.
a as (
  select coalesce(
           (select cast(min(nap) as timestamp) from kfg_agg_route_hour),
           (select min(fetched_at) from kfg_rt_raw)
         ) as kezdet
  from dual
),
e as (
  select coalesce(run_start, elso_egyaltalan) as run_start,
         cast(sys_extract_utc(systimestamp) as timestamp)
           - coalesce(run_start, elso_egyaltalan) as eltelt,
         a.kezdet,
         cast(sys_extract_utc(systimestamp) as timestamp) - a.kezdet as osszes_eltelt
  from run, a
)
select run_start,
       eltelt,
       kezdet,
       osszes_eltelt,
       extract(day    from eltelt) as nap,
       extract(hour   from eltelt) as ora,
       extract(minute from eltelt) as perc,
       trunc(extract(second from eltelt)) as masodperc,
       round((extract(second from eltelt) - trunc(extract(second from eltelt))) * 1000) as ezredmasodperc,
       extract(day from eltelt) || ' nap ' ||
       extract(hour from eltelt) || ' óra ' ||
       extract(minute from eltelt) || ' perc ' ||
       trunc(extract(second from eltelt)) || ' mp ' ||
       round((extract(second from eltelt) - trunc(extract(second from eltelt))) * 1000) || ' ezredmp' as szoveg,
       -- teljes, lyukakat is beleszamito gyujtesi ido a legelso adattol
       extract(day    from osszes_eltelt) as osszes_nap,
       extract(hour   from osszes_eltelt) as osszes_ora,
       extract(minute from osszes_eltelt) as osszes_perc,
       extract(day from osszes_eltelt) || ' nap ' ||
       extract(hour from osszes_eltelt) || ' óra ' ||
       extract(minute from osszes_eltelt) || ' perc' as osszes_szoveg,
       to_char(kezdet, 'YYYY-MM-DD') as kezdet_szoveg
from e;
