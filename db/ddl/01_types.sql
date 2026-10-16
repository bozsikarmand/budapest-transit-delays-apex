-- ============================================================================
-- 01_types.sql - Kozos tipusok a GTFS-RT protobuf decoderhez
-- Semaja: KFG (Kesesfigyelo)
-- ============================================================================

-- Egy protobuf mezo altalanos kepelesenek eredmenye.
--   wire_type 0 (varint):  varint_val toltott (elojelesseg a hivo dolga: to_signed64)
--   wire_type 1 (64-bit):  fixed_val toltott (binary double)
--   wire_type 2 (hossz-kodolt): bytes_val toltott (resz-blob, akar nested message)
--   wire_type 5 (32-bit):  fixed_val toltott (float -> binary double)
create or replace type kfg_proto_field as object (
  field_no    integer,
  wire_type   integer,
  varint_val  number,
  fixed_val   binary_double,
  bytes_val   blob
);
/

create or replace type kfg_proto_field_list as table of kfg_proto_field;
/

-- GTFS-RT izenet-tipusok (gtfs-realtime.proto v2.0 alapjan)
create or replace type kfg_trip_descriptor as object (
  trip_id               varchar2(64),
  route_id              varchar2(64),
  direction_id          integer,
  start_date            varchar2(8),
  start_time            varchar2(8),
  schedule_relationship integer
);
/

create or replace type kfg_vehicle_descriptor as object (
  vehicle_id    varchar2(256),
  label         varchar2(128),
  license_plate varchar2(32)
);
/

create or replace type kfg_position as object (
  latitude  binary_double,
  longitude binary_double,
  bearing   binary_double,
  speed     binary_double
);
/

create or replace type kfg_stop_time_event as object (
  delay        integer,
  event_time   integer,
  uncertainty  integer
);
/

create or replace type kfg_stop_time_update as object (
  stop_sequence         integer,
  stop_id               varchar2(64),
  arrival               kfg_stop_time_event,
  departure             kfg_stop_time_event,
  schedule_relationship integer,
  -- realcity kiterjesztes (gtfs-realtime-realcity.proto, mezo 1006):
  -- a menetrendi erkezesi/indulasi idopontok a feedben vannak!
  sched_arrival_time    integer,
  sched_departure_time  integer
);
/

create or replace type kfg_stop_time_update_list as table of kfg_stop_time_update;
/

create or replace type kfg_trip_update as object (
  trip              kfg_trip_descriptor,
  vehicle           kfg_vehicle_descriptor,
  tu_timestamp      integer,
  delay             integer,
  stop_time_updates kfg_stop_time_update_list
);
/

create or replace type kfg_vehicle_position as object (
  trip                 kfg_trip_descriptor,
  vehicle              kfg_vehicle_descriptor,
  position             kfg_position,
  current_stop_sequence integer,
  stop_id              varchar2(64),
  current_status       integer,
  vp_timestamp         integer,
  congestion_level     integer,
  occupancy_status     integer
);
/

create or replace type kfg_time_range as object (
  start_ts integer,
  end_ts   integer
);
/

create or replace type kfg_time_range_list as table of kfg_time_range;
/

create or replace type kfg_entity_selector as object (
  agency_id  varchar2(64),
  route_id   varchar2(64),
  route_type integer,
  trip       kfg_trip_descriptor,
  stop_id    varchar2(64)
);
/

create or replace type kfg_entity_selector_list as table of kfg_entity_selector;
/

create or replace type kfg_alert as object (
  active_periods    kfg_time_range_list,
  informed_entities kfg_entity_selector_list,
  cause             integer,
  effect            integer,
  header_text       varchar2(4000),
  description_text  varchar2(4000)
);
/

create or replace type kfg_feed_entity as object (
  entity_id     varchar2(256),
  is_deleted    integer,
  trip_update   kfg_trip_update,
  vehicle       kfg_vehicle_position,
  alert         kfg_alert,
  has_trip_update integer,  -- 1/0 (PL/SQL record-ben nincs kenyelmes "is null" a nested objektumokra)
  has_vehicle     integer,
  has_alert       integer
);
/

create or replace type kfg_feed_entity_list as table of kfg_feed_entity;
/

-- Altalanos string lista (bulk lekerdezesekhez, CSV sorokhoz)
create or replace type kfg_varchar_list as table of varchar2(4000);
/
