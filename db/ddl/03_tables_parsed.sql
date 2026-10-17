-- ============================================================================
-- 03_tables_parsed.sql - FELDOLGOZOTT tarolas (a parser toltogeti)
-- Minden tablan unique kulcs a (raw_id, ...) - ugyanannak a nyers sornak az
-- ujboli parse-ja nem keletkeztet duplikatumot.
-- ============================================================================

-- TripUpdates: járatszintu kesesbecslesek
create table kfg_rt_trip_update (
  trip_update_id      integer generated always as identity primary key,
  raw_id              integer not null references kfg_rt_raw(raw_id),
  entity_id           varchar2(256),
  trip_id             varchar2(256) not null,
  route_id            varchar2(64),
  direction_id        integer,
  trip_start_date     varchar2(8),
  trip_start_time     varchar2(8),
  trip_schedule_rel   integer,
  vehicle_id          varchar2(256),
  vehicle_label       varchar2(256),
  tu_timestamp        integer,
  tu_delay            integer,
  observed_at         timestamp not null,          -- a fetch ideje = a megfigyeles ideje
  constraint kfg_rt_tu_uq unique (raw_id, entity_id)
);
create index kfg_rt_tu_ix1 on kfg_rt_trip_update (trip_id, observed_at);
create index kfg_rt_tu_ix2 on kfg_rt_trip_update (route_id, observed_at);

-- TripUpdates: megallosintu erkezesi/indulasi kesesbecslesek
create table kfg_rt_stop_time_update (
  stu_id                integer generated always as identity primary key,
  raw_id                integer not null references kfg_rt_raw(raw_id),
  trip_id               varchar2(256) not null,  -- denormalizalt: konnyebb elemzes, unique kulcshoz kell
  stop_sequence         integer,
  stop_id               varchar2(64),
  arrival_delay         integer,
  arrival_time          integer,                  -- epoch mp (abszolut becsult idopont)
  arrival_uncertainty   integer,
  departure_delay       integer,
  departure_time        integer,
  departure_uncertainty integer,
  schedule_relationship integer,
  sched_arrival_time    integer,              -- realcity ext: menetrendi erkezes (epoch mp)
  sched_departure_time  integer,              -- realcity ext: menetrendi indulas (epoch mp)
  observed_at           timestamp not null
);
-- Unique kulcs (index formaban, mert coalesce kell benne):
-- ugyanannak a nyers sornak az ujrafuttatasa nem keletkeztet duplikatumot.
create unique index kfg_rt_stu_uq on kfg_rt_stop_time_update
  (raw_id, trip_id, coalesce(stop_sequence, -1), coalesce(stop_id, '~'));
create index kfg_rt_stu_ix1 on kfg_rt_stop_time_update (stop_id, observed_at);
create index kfg_rt_stu_ix2 on kfg_rt_stop_time_update (trip_id, stop_sequence, observed_at);

-- VehiclePositions: jarmupoziciok idosorai
create table kfg_rt_vehicle_position (
  vehicle_pos_id      integer generated always as identity primary key,
  raw_id              integer not null references kfg_rt_raw(raw_id),
  entity_id           varchar2(256),
  trip_id             varchar2(256),
  route_id            varchar2(64),
  direction_id        integer,
  trip_start_date     varchar2(8),
  trip_schedule_rel   integer,
  vehicle_id          varchar2(64) not null,
  vehicle_label       varchar2(256),
  latitude            binary_double,
  longitude           binary_double,
  bearing             binary_double,
  speed               binary_double,
  current_stop_sequence integer,
  stop_id             varchar2(64),
  current_status      integer,                    -- 0 INCOMING_AT / 1 STOPPED_AT / 2 IN_TRANSIT_TO
  vp_timestamp        integer,
  congestion_level    integer,
  occupancy_status    integer,
  observed_at         timestamp not null,
  constraint kfg_rt_vp_uq unique (raw_id, vehicle_id)
);
create index kfg_rt_vp_ix1 on kfg_rt_vehicle_position (vehicle_id, observed_at);
create index kfg_rt_vp_ix2 on kfg_rt_vehicle_position (trip_id, observed_at);
create index kfg_rt_vp_ix3 on kfg_rt_vehicle_position (route_id, direction_id, observed_at);

-- Alerts: forgalmi zavarok (entitas + erintett elemek)
create table kfg_rt_alert (
  alert_row_id     integer generated always as identity primary key,
  raw_id           integer not null references kfg_rt_raw(raw_id),
  alert_id         varchar2(256),                  -- a feed entitas id-je
  cause            integer,
  effect           integer,
  header_text      varchar2(4000),
  description_text varchar2(4000),
  observed_at      timestamp not null,
  constraint kfg_rt_alert_uq unique (raw_id, alert_id)
);

create table kfg_rt_alert_entity (
  alert_entity_id  integer generated always as identity primary key,
  raw_id           integer not null references kfg_rt_raw(raw_id),
  alert_row_id     integer not null references kfg_rt_alert(alert_row_id),
  agency_id        varchar2(64),
  route_id         varchar2(64),
  route_type       integer,
  trip_id          varchar2(256),
  stop_id          varchar2(64),
  affects_chosen   integer default 0 not null    -- erinti-e a kivalasztott vonalainkat
);
create index kfg_rt_ae_ix1 on kfg_rt_alert_entity (route_id);
create index kfg_rt_ae_ix2 on kfg_rt_alert_entity (alert_row_id);

-- Retenciohoz: index az observed_at-ra (a purge ezen keresztul torol)
create index kfg_rt_tu_ix3 on kfg_rt_trip_update (observed_at);
create index kfg_rt_vp_ix4 on kfg_rt_vehicle_position (observed_at);
create index kfg_rt_stu_ix3 on kfg_rt_stop_time_update (observed_at);

-- Forecast-eszkoz gyorsitasa (TU-VP parositas trip+stop alapjan)
create index kfg_rt_stu_ix4 on kfg_rt_stop_time_update (trip_id, stop_id, observed_at);
