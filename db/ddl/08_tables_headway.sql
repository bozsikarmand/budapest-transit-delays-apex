-- ============================================================================
-- 08_tables_headway.sql - Sűrű vonali (4-6) követési idő + hiányzó járatok
-- ============================================================================

-- Követési idő (headway) aggregátum: 4-6 villamos, 15 perces slotok
-- A mutató: esemény = jármű első STOPPED_AT perce egy megállóban (irány szerint).
-- Egy megállóban az egymást követő érkezések időkülönbsége = headway.
-- CV = szórás/átlag; plusz várakozás ≈ (H/2)·CV²  (utasnyelv)
create table kfg_agg_headway (
  route_id         varchar2(64) not null,
  nap              date         not null,
  slot             date         not null,   -- 15 perces ablak kezdete (UTC, APEX átváltja)
  direction_id     integer,
  headway_avg_s    number,
  headway_stddev_s number,
  cv               number,
  extra_wait_s     number,                 -- (H/2)·CV² - az utas plusz várakozása
  events_count     integer default 0 not null,
  constraint kfg_agg_headway_pk primary key (route_id, nap, slot, direction_id)
);

-- Tervezett vs. megfigyelt járatok (vonal+óra). FONTOS: az RT trip_id
-- FUTÁR-belső azonosító, nem kapcsolható a statikus GTFS trip_id-hez -
-- ezért DARABSZÁM-összevetés (METHODOLOGY 1.1).
create table kfg_agg_missing (
  route_id        varchar2(64) not null,
  nap             date         not null,
  ora             integer      not null,
  scheduled_trips integer default 0 not null,
  observed_trips  integer default 0 not null,
  missing_trips   integer default 0 not null,
  obs_count       integer default 0 not null,   -- TU sorok száma az órában
  constraint kfg_agg_missing_pk primary key (route_id, nap, ora)
);

-- Megalloszentu NAPI kesesaggregatum: a "hol keletkezik a keses" elemzes
-- orokre megmarad (a perc-szintu STU csak 3 orat el), merete kicsi:
-- ~12 vonal x ~500 megallo x nap = par ezer sor/nap
create table kfg_agg_stop_day (
  route_id     varchar2(64) not null,
  nap          date         not null,
  stop_id      varchar2(64) not null,
  obs_count    integer default 0 not null,
  avg_keses_s  number,
  median_keses_s number,
  p90_keses_s  number,
  pct_gt5      number,
  constraint kfg_agg_stop_day_pk primary key (route_id, nap, stop_id)
);

-- Napi vonali osszefoglalo (napok kozotti osszehasonlitashoz)
create table kfg_agg_route_day (
  route_id        varchar2(64) not null,
  nap             date         not null,
  obs_count       integer default 0 not null,
  median_delay_s  number,
  p90_delay_s     number,
  pct_gt5         number,
  score           number,
  constraint kfg_agg_route_day_pk primary key (route_id, nap)
);

-- SAJÁT KÉRDÉS: mennyire pontos a FUTÁR késésbecslése?
-- A becsult indulast (TripUpdates.departure_time, ~5 perccel az esemeny előtt
-- készült legfrissebb becsles) vetjük össze a tényleges megalló-érkezéssel
-- (VehiclePositions első STOPPED_AT perce) - mindkettő FUTÁR trip_id-n.
create table kfg_agg_forecast (
  route_id       varchar2(64) not null,
  nap            date         not null,
  ora            integer      not null,
  med_abs_err_s  number,
  avg_abs_err_s  number,
  within_1min_pct number,     -- %: |hiba| <= 60 mp
  obs_count      integer default 0 not null,
  constraint kfg_agg_forecast_pk primary key (route_id, nap, ora)
);

-- Riasztasok: vonal, amelyik egy oraban szokatlanul rosszul teljesitett
-- a sajat napi atlagahoz kepest (>20 pontos %-elteres az 5 percnel nagyobb
-- kesesek aranyaban)
create table kfg_alert_feed (
  alert_id   integer generated always as identity primary key,
  route_id   varchar2(64) not null,
  nap        date not null,
  ora        integer not null,
  hourly_pct_gt5 number,
  daily_pct_gt5  number,
  created_at timestamp not null,
  constraint kfg_alert_feed_uq unique (route_id, nap, ora)
);

-- RT trip -> statikus GTFS trip parositas: a FUTAR trip_id nem egyezik a
-- statikus trip_id-vel, de route + direction + indulasi ido alapjan
-- azonosithato (METHODOLOGY 1.1). Ahol a realcity ext nem ad menetrendi
-- idot (pl. 4-6), innen szamoljuk a kest.
create table kfg_trip_map (
  rt_trip_id    varchar2(256) primary key,
  route_id      varchar2(64) not null,
  static_trip_id varchar2(256),
  mapped_at     timestamp not null
);

-- Idojaras (open-meteo, kulcs nelkul) - orankent Budapest
create table kfg_weather_hour (
  nap        date not null,
  ora        integer not null,
  precip_mm  number,
  temp_c     number,
  constraint kfg_weather_hour_pk primary key (nap, ora)
);

-- Elorejelzes: a kovetkezo orara vart pontszam (a kesobbi visszamereshez)
create table kfg_pred_next (
  route_id    varchar2(64) not null,
  pred_nap    date not null,
  pred_ora    integer not null,
  pred_score  number,
  days_used   integer default 0 not null,
  computed_at timestamp not null,
  constraint kfg_pred_next_pk primary key (route_id, pred_nap, pred_ora)
);
