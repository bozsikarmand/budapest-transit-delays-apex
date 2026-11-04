-- ============================================================================
-- 04_tables_static.sql - Statikus GTFS (menetrend) es kivalasztott vonalak
-- A parser a static GTFS tablakra tamaszkodik (trip_id -> route_id feloldas,
-- menetrendi idopontok). A GTFS-RT es a static azonos trip_id-ket hasznal.
-- ============================================================================

-- Betoltesi napló: melyik GTFS zipbol mikor toltottunk (a zip maga a RAW-ban)
create table kfg_gtfs_load (
  load_id       integer generated always as identity primary key,
  raw_id        integer not null,  -- a GTFS_ZIP nyers sor (NINCS FK: a kfg_rt_raw
                                   -- 49 ora utan torlodik, a naplo megmarad)
  loaded_at     timestamp default systimestamp not null,
  feed_version  varchar2(64),   -- feed_info.feed_version, ha van
  gtfs_version  varchar2(20),   -- GTFS verzio a zipben
  payload_sha256 raw(32)        -- a betoltott zip hash-e (valtozatlan-feed detektalashoz)
);

create table kfg_st_route (
  route_id        varchar2(64) primary key,
  agency_id       varchar2(64),
  route_short_name varchar2(16),   -- "4" vagy "8E" - a vonalszam, ezzel valasztunk
  route_long_name varchar2(200),
  route_type      integer          -- 0 villamos / 3 busz / 11 troli
);

create table kfg_st_trip (
  trip_id       varchar2(256) primary key,
  route_id      varchar2(64) not null references kfg_st_route(route_id),
  service_id    varchar2(64) not null,
  trip_headsign varchar2(200),
  direction_id  integer,
  shape_id      varchar2(64)
);
create index kfg_st_trip_ix1 on kfg_st_trip (route_id, service_id);

create table kfg_st_stop (
  stop_id   varchar2(64) primary key,
  stop_name varchar2(200),
  stop_lat  binary_double,
  stop_lon  binary_double
);

-- Menetrendi megalloidok. A GTFS "HH:MM:SS" szoveget masodpercben is taroljuk
-- (a szolgaltatasi nap 0:00-jatol; lehet > 86400, pl. "25:30:00" = 91800).
create table kfg_st_stop_time (
  trip_id          varchar2(256) not null references kfg_st_trip(trip_id),
  stop_sequence    integer      not null,
  stop_id          varchar2(64) not null references kfg_st_stop(stop_id),
  arrival_time     varchar2(8),
  departure_time   varchar2(8),
  arrival_secs     integer,
  departure_secs   integer,
  constraint kfg_st_stop_time_pk primary key (trip_id, stop_sequence)
);
create index kfg_st_st_ix2 on kfg_st_stop_time (stop_id);

-- Szolgaltatasi napok: calendar + calendar_dates eleg a hianyzo-jarat elemzeshez
create table kfg_st_calendar (
  service_id varchar2(64) not null,
  monday     integer, tuesday integer, wednesday integer, thursday integer,
  friday     integer, saturday integer, sunday integer,
  start_date varchar2(8),
  end_date   varchar2(8),
  constraint kfg_st_calendar_pk primary key (service_id)
);

create table kfg_st_calendar_dates (
  service_id      varchar2(64) not null,
  date_str        varchar2(8)  not null,   -- YYYYMMDD
  exception_type  integer not null,        -- 1 = uzemel, 2 = nem uzemel
  constraint kfg_st_caldates_pk primary key (service_id, date_str)
);

-- A vizsgalt (kivalasztott) vonalak (short_name alapjan, az elemzes szuri ezekre)
create table kfg_chosen_route (
  route_short_name varchar2(16) primary key,
  route_id         varchar2(64),           -- a static GTFS-bol toltodik fel
  note             varchar2(200)
);
