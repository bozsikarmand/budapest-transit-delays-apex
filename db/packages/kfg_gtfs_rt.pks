-- ============================================================================
-- kfg_gtfs_rt.pks - GTFS-Realtime protobuf decoder (tiszta PL/SQL, fuggetlenseg nelkul)
--
-- A GTFS-RT feedek protobuf formatumuak. A wire format szandekosan egyszeru
-- (varint, fixed32/64, hossz-kodolt), igy kulso library nelkul, "kezzel"
-- dekodolhato. A mezoszamok a gtfs-realtime.proto (v2.0) specifikaciobol
-- szarmaznak: https://gtfs.org/documentation/realtime/reference/
--
-- Felepites:
--   parse_fields  : altalanos wire-format walker -> kfg_proto_field_list
--   f_*           : mezo-kivalaszto segedek (elofordulas-szammal)
--   decode_*      : izenetspecifikus mapper-ek (VehiclePosition, TripUpdate, ...)
--   decode_feed   : egesz FeedMessage -> entitasok listaja
-- ============================================================================
create or replace package kfg_gtfs_rt as

  -- protobuf wire tipusok
  c_wire_varint    constant integer := 0;
  c_wire_i64       constant integer := 1;  -- 8 byte, little-endian (double)
  c_wire_len       constant integer := 2;  -- hossz-kodolt (string / nested message)
  c_wire_i32       constant integer := 5;  -- 4 byte, little-endian (float)

  -- Ido-es numerikus határok
  c_max_varint_len constant integer := 10; -- uint64 / int64 varint maximum hossza

  -- --------------------------------------------------------------------------
  -- Altalanos parser
  -- --------------------------------------------------------------------------
  function parse_fields(p_blob in blob) return kfg_proto_field_list;
  function parse_fields(p_blob in blob, p_offset in integer, p_length in integer)
    return kfg_proto_field_list;

  -- Elojeles int32/int64 konverzio: a protobuf negativ szamokat kettes
  -- komplemens 64-bit varintkent kodol (pl. -1 = 2^64-1).
  function to_signed64(p_val in number) return number;

  -- --------------------------------------------------------------------------
  -- Mezo-kivalaszto segedek (p_occurrence: melyik elofordulas, alap 1)
  -- --------------------------------------------------------------------------
  function f_varint(p_fields in kfg_proto_field_list, p_no in integer,
                    p_occurrence in integer := 1) return number;
  function f_fixed(p_fields in kfg_proto_field_list, p_no in integer,
                   p_occurrence in integer := 1) return binary_double;
  function f_blob(p_fields in kfg_proto_field_list, p_no in integer,
                  p_occurrence in integer := 1) return blob;
  function f_string(p_fields in kfg_proto_field_list, p_no in integer,
                    p_occurrence in integer := 1) return varchar2;
  function f_count(p_fields in kfg_proto_field_list, p_no in integer) return integer;

  -- --------------------------------------------------------------------------
  -- Izenet-dekodolok (nested message-ek; a bemeno blob a mezo tartalma)
  -- --------------------------------------------------------------------------
  function decode_trip_descriptor(p_blob in blob) return kfg_trip_descriptor;
  function decode_vehicle_descriptor(p_blob in blob) return kfg_vehicle_descriptor;
  function decode_position(p_blob in blob) return kfg_position;
  function decode_stop_time_event(p_blob in blob) return kfg_stop_time_event;
  function decode_stop_time_update(p_blob in blob) return kfg_stop_time_update;
  function decode_trip_update(p_blob in blob) return kfg_trip_update;
  function decode_vehicle_position(p_blob in blob) return kfg_vehicle_position;
  function decode_time_range(p_blob in blob) return kfg_time_range;
  function decode_entity_selector(p_blob in blob) return kfg_entity_selector;
  function decode_translated_string(p_blob in blob) return varchar2;
  function decode_alert(p_blob in blob) return kfg_alert;

  -- --------------------------------------------------------------------------
  -- Teljes feed: header adatok + entitasok
  -- --------------------------------------------------------------------------
  procedure decode_feed(
    p_blob        in  blob,
    p_version     out varchar2,
    p_header_ts   out number,
    p_incremental out integer,
    p_entities    out kfg_feed_entity_list
  );

end kfg_gtfs_rt;
/
