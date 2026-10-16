-- ============================================================================
-- kfg_gtfs_rt.pkb - GTFS-Realtime protobuf decoder implementacio
-- ============================================================================
create or replace package body kfg_gtfs_rt as

  c_2pow63 constant number := 9223372036854775808;   -- 2^63
  c_2pow64 constant number := 18446744073709551616;  -- 2^64

  -- --------------------------------------------------------------------------
  -- Belső: varint olvasása blobból (p_pos 1-alapú, beléptetve/eleptetve)
  -- --------------------------------------------------------------------------
  procedure read_varint(p_blob in blob, p_pos in out integer, p_end in integer,
                        p_val out number) is
    l_byte integer;
    l_mult number := 1;
    l_cnt  integer := 0;
  begin
    p_val := 0;
    loop
      if p_pos > p_end then
        raise_application_error(-20101, 'GTFS-RT parse: varint tullepte a buffert');
      end if;
      l_byte := utl_raw.cast_to_binary_integer(dbms_lob.substr(p_blob, 1, p_pos));
      p_pos  := p_pos + 1;
      p_val  := p_val + mod(l_byte, 128) * l_mult;
      l_mult := l_mult * 128;
      l_cnt  := l_cnt + 1;
      exit when bitand(l_byte, 128) = 0;
      if l_cnt >= c_max_varint_len then
        raise_application_error(-20102, 'GTFS-RT parse: tul hosszu varint (>10 byte)');
      end if;
    end loop;
  end read_varint;

  -- --------------------------------------------------------------------------
  -- Altalanos parser
  -- --------------------------------------------------------------------------
  function parse_fields(p_blob in blob, p_offset in integer, p_length in integer)
    return kfg_proto_field_list is
    l_fields kfg_proto_field_list := kfg_proto_field_list();
    l_field  kfg_proto_field;
    l_pos    integer := p_offset + 1;  -- DBMS_LOB.SUBSTR 1-alapú
    l_end    integer := p_offset + p_length;
    l_key    number;
  begin
    while l_pos <= l_end loop
      read_varint(p_blob, l_pos, l_end, l_key);
      l_field := kfg_proto_field(
        field_no   => trunc(l_key / 8),
        wire_type  => mod(l_key, 8),
        varint_val => null,
        fixed_val  => null,
        bytes_val  => null
      );
      case l_field.wire_type
        when c_wire_varint then
          read_varint(p_blob, l_pos, l_end, l_field.varint_val);
        when c_wire_i64 then
          if l_pos + 7 > l_end then
            raise_application_error(-20103, 'GTFS-RT parse: fixed64 csonka');
          end if;
          l_field.fixed_val := to_binary_double(
            utl_raw.cast_to_binary_double(
              dbms_lob.substr(p_blob, 8, l_pos), utl_raw.little_endian));
          l_pos := l_pos + 8;
        when c_wire_len then
          declare
            l_len integer;
          begin
            read_varint(p_blob, l_pos, l_end, l_len);
            if l_len < 0 or l_pos + l_len - 1 > l_end then
              raise_application_error(-20104, 'GTFS-RT parse: csonka length-delimited mezo');
            end if;
            if l_len > 0 then
              l_field.bytes_val := dbms_lob.substr(p_blob, l_len, l_pos);
            else
              l_field.bytes_val := empty_blob();
            end if;
            l_pos := l_pos + l_len;
          end;
        when c_wire_i32 then
          if l_pos + 3 > l_end then
            raise_application_error(-20105, 'GTFS-RT parse: fixed32 csonka');
          end if;
          l_field.fixed_val := to_binary_double(
            utl_raw.cast_to_binary_float(
              dbms_lob.substr(p_blob, 4, l_pos), utl_raw.little_endian));
          l_pos := l_pos + 4;
        else
          raise_application_error(-20106,
            'GTTS-RT parse: nem tamogatott wire tipus: ' || l_field.wire_type);
      end case;
      l_fields.extend;
      l_fields(l_fields.count) := l_field;
    end loop;
    return l_fields;
  end parse_fields;

  function parse_fields(p_blob in blob) return kfg_proto_field_list is
  begin
    if p_blob is null or dbms_lob.getlength(p_blob) = 0 then
      return kfg_proto_field_list();
    end if;
    return parse_fields(p_blob, 0, dbms_lob.getlength(p_blob));
  end parse_fields;

  -- --------------------------------------------------------------------------
  -- Elojeles konverzio
  -- --------------------------------------------------------------------------
  function to_signed64(p_val in number) return number is
  begin
    if p_val is null then
      return null;
    elsif p_val >= c_2pow63 then
      return p_val - c_2pow64;
    else
      return p_val;
    end if;
  end to_signed64;

  -- --------------------------------------------------------------------------
  -- Mezo-kivalaszto segedek
  -- --------------------------------------------------------------------------
  function f_count(p_fields in kfg_proto_field_list, p_no in integer) return integer is
    l_cnt integer := 0;
  begin
    for i in 1 .. p_fields.count loop
      if p_fields(i).field_no = p_no then
        l_cnt := l_cnt + 1;
      end if;
    end loop;
    return l_cnt;
  end f_count;

  function f_varint(p_fields in kfg_proto_field_list, p_no in integer,
                    p_occurrence in integer := 1) return number is
    l_cnt integer := 0;
  begin
    for i in 1 .. p_fields.count loop
      if p_fields(i).field_no = p_no then
        l_cnt := l_cnt + 1;
        if l_cnt = p_occurrence then
          return p_fields(i).varint_val;
        end if;
      end if;
    end loop;
    return null;
  end f_varint;

  function f_fixed(p_fields in kfg_proto_field_list, p_no in integer,
                   p_occurrence in integer := 1) return binary_double is
    l_cnt integer := 0;
  begin
    for i in 1 .. p_fields.count loop
      if p_fields(i).field_no = p_no then
        l_cnt := l_cnt + 1;
        if l_cnt = p_occurrence then
          return p_fields(i).fixed_val;
        end if;
      end if;
    end loop;
    return null;
  end f_fixed;

  function f_blob(p_fields in kfg_proto_field_list, p_no in integer,
                  p_occurrence in integer := 1) return blob is
    l_cnt integer := 0;
  begin
    for i in 1 .. p_fields.count loop
      if p_fields(i).field_no = p_no then
        l_cnt := l_cnt + 1;
        if l_cnt = p_occurrence then
          return p_fields(i).bytes_val;
        end if;
      end if;
    end loop;
    return null;
  end f_blob;

  function f_string(p_fields in kfg_proto_field_list, p_no in integer,
                    p_occurrence in integer := 1) return varchar2 is
    l_blob blob;
  begin
    l_blob := f_blob(p_fields, p_no, p_occurrence);
    if l_blob is null or dbms_lob.getlength(l_blob) = 0 then
      return null;
    end if;
    return utl_i18n.raw_to_char(dbms_lob.substr(l_blob,
             dbms_lob.getlength(l_blob), 1), 'AL32UTF8');
  end f_string;

  -- --------------------------------------------------------------------------
  -- Nested dekodolok (mezoszamok: gtfs-realtime.proto v2.0)
  -- --------------------------------------------------------------------------
  function decode_trip_descriptor(p_blob in blob) return kfg_trip_descriptor is
    l_f kfg_proto_field_list := parse_fields(p_blob);
  begin
    return kfg_trip_descriptor(
      trip_id               => f_string(l_f, 1),
      route_id              => f_string(l_f, 5),
      direction_id          => f_varint(l_f, 6),
      start_date            => f_string(l_f, 3),
      start_time            => f_string(l_f, 2),
      schedule_relationship => f_varint(l_f, 4)
    );
  end decode_trip_descriptor;

  function decode_vehicle_descriptor(p_blob in blob) return kfg_vehicle_descriptor is
    l_f kfg_proto_field_list := parse_fields(p_blob);
  begin
    return kfg_vehicle_descriptor(
      vehicle_id    => f_string(l_f, 1),
      label         => f_string(l_f, 2),
      license_plate => f_string(l_f, 3)
    );
  end decode_vehicle_descriptor;

  function decode_position(p_blob in blob) return kfg_position is
    l_f kfg_proto_field_list := parse_fields(p_blob);
  begin
    return kfg_position(
      latitude  => f_fixed(l_f, 1),
      longitude => f_fixed(l_f, 2),
      bearing   => f_fixed(l_f, 3),
      speed     => f_fixed(l_f, 4)
    );
  end decode_position;

  function decode_stop_time_event(p_blob in blob) return kfg_stop_time_event is
    l_f kfg_proto_field_list := parse_fields(p_blob);
  begin
    return kfg_stop_time_event(
      delay       => to_signed64(f_varint(l_f, 1)),
      event_time  => to_signed64(f_varint(l_f, 2)),
      uncertainty => to_signed64(f_varint(l_f, 3))
    );
  end decode_stop_time_event;

  function decode_stop_time_update(p_blob in blob) return kfg_stop_time_update is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_r kfg_stop_time_update;
    l_ext kfg_proto_field_list;
  begin
    l_r := kfg_stop_time_update(
      stop_sequence         => f_varint(l_f, 1),
      stop_id               => f_string(l_f, 4),
      arrival               => null,
      departure             => null,
      schedule_relationship => f_varint(l_f, 5),
      sched_arrival_time    => null,
      sched_departure_time  => null
    );
    if f_blob(l_f, 2) is not null then
      l_r.arrival := decode_stop_time_event(f_blob(l_f, 2));
    end if;
    if f_blob(l_f, 3) is not null then
      l_r.departure := decode_stop_time_event(f_blob(l_f, 3));
    end if;
    -- realcity kiterjesztes (mezõ 1006): scheduled_arrival(1), scheduled_departure(2)
    if f_blob(l_f, 1006) is not null then
      l_ext := parse_fields(f_blob(l_f, 1006));
      if f_blob(l_ext, 1) is not null then
        l_r.sched_arrival_time := decode_stop_time_event(f_blob(l_ext, 1)).event_time;
      end if;
      if f_blob(l_ext, 2) is not null then
        l_r.sched_departure_time := decode_stop_time_event(f_blob(l_ext, 2)).event_time;
      end if;
    end if;
    return l_r;
  end decode_stop_time_update;

  function decode_trip_update(p_blob in blob) return kfg_trip_update is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_r kfg_trip_update;
    l_n integer;
  begin
    l_r := kfg_trip_update(
      trip              => null,
      vehicle           => null,
      tu_timestamp      => f_varint(l_f, 4),
      delay             => to_signed64(f_varint(l_f, 5)),
      stop_time_updates => kfg_stop_time_update_list()
    );
    if f_blob(l_f, 1) is not null then
      l_r.trip := decode_trip_descriptor(f_blob(l_f, 1));
    end if;
    if f_blob(l_f, 3) is not null then
      l_r.vehicle := decode_vehicle_descriptor(f_blob(l_f, 3));
    end if;
    l_n := f_count(l_f, 2);
    for i in 1 .. l_n loop
      l_r.stop_time_updates.extend;
      l_r.stop_time_updates(i) := decode_stop_time_update(f_blob(l_f, 2, i));
    end loop;
    return l_r;
  end decode_trip_update;

  function decode_vehicle_position(p_blob in blob) return kfg_vehicle_position is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_r kfg_vehicle_position;
  begin
    l_r := kfg_vehicle_position(
      trip                  => null,
      vehicle               => null,
      position              => null,
      current_stop_sequence => f_varint(l_f, 3),
      stop_id               => f_string(l_f, 7),
      current_status        => nvl(f_varint(l_f, 4), 0),  -- default: INCOMING_AT
      vp_timestamp          => f_varint(l_f, 5),
      congestion_level      => f_varint(l_f, 6),
      occupancy_status      => f_varint(l_f, 9)
    );
    if f_blob(l_f, 1) is not null then
      l_r.trip := decode_trip_descriptor(f_blob(l_f, 1));
    end if;
    if f_blob(l_f, 8) is not null then
      l_r.vehicle := decode_vehicle_descriptor(f_blob(l_f, 8));
    end if;
    if f_blob(l_f, 2) is not null then
      l_r.position := decode_position(f_blob(l_f, 2));
    end if;
    return l_r;
  end decode_vehicle_position;

  function decode_time_range(p_blob in blob) return kfg_time_range is
    l_f kfg_proto_field_list := parse_fields(p_blob);
  begin
    return kfg_time_range(
      start_ts => f_varint(l_f, 1),
      end_ts   => f_varint(l_f, 2)
    );
  end decode_time_range;

  function decode_entity_selector(p_blob in blob) return kfg_entity_selector is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_r kfg_entity_selector;
  begin
    l_r := kfg_entity_selector(
      agency_id  => f_string(l_f, 1),
      route_id   => f_string(l_f, 2),
      route_type   => f_varint(l_f, 3),
      trip       => null,
      stop_id    => f_string(l_f, 5)
    );
    if f_blob(l_f, 4) is not null then
      l_r.trip := decode_trip_descriptor(f_blob(l_f, 4));
    end if;
    return l_r;
  end decode_entity_selector;

  -- A BKK a legtobbszor egyetlen (magyar) forditas ad; az elso nem-ures szoveget vesszuk.
  function decode_translated_string(p_blob in blob) return varchar2 is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_n integer;
    l_t varchar2(4000);
  begin
    l_n := f_count(l_f, 1);
    for i in 1 .. l_n loop
      declare
        l_sub kfg_proto_field_list;
      begin
        l_sub := parse_fields(f_blob(l_f, 1, i));
        l_t := f_string(l_sub, 1);
        if l_t is not null then
          return l_t;
        end if;
      exception when others then
        null; -- serult forditas nem dobja el az egesz alertet
      end;
    end loop;
    return null;
  end decode_translated_string;

  function decode_alert(p_blob in blob) return kfg_alert is
    l_f kfg_proto_field_list := parse_fields(p_blob);
    l_r kfg_alert;
    l_n integer;
  begin
    l_r := kfg_alert(
      active_periods    => kfg_time_range_list(),
      informed_entities => kfg_entity_selector_list(),
      cause             => f_varint(l_f, 6),
      effect            => f_varint(l_f, 7),
      header_text       => null,
      description_text  => null
    );
    l_n := f_count(l_f, 1);
    for i in 1 .. l_n loop
      l_r.active_periods.extend;
      l_r.active_periods(i) := decode_time_range(f_blob(l_f, 1, i));
    end loop;
    l_n := f_count(l_f, 5);
    for i in 1 .. l_n loop
      l_r.informed_entities.extend;
      l_r.informed_entities(i) := decode_entity_selector(f_blob(l_f, 5, i));
    end loop;
    if f_blob(l_f, 10) is not null then
      l_r.header_text := decode_translated_string(f_blob(l_f, 10));
    end if;
    if f_blob(l_f, 11) is not null then
      l_r.description_text := decode_translated_string(f_blob(l_f, 11));
    end if;
    return l_r;
  end decode_alert;

  -- --------------------------------------------------------------------------
  -- Teljes feed
  -- --------------------------------------------------------------------------
  procedure decode_feed(
    p_blob        in  blob,
    p_version     out varchar2,
    p_header_ts   out number,
    p_incremental out integer,
    p_entities    out kfg_feed_entity_list
  ) is
    l_top      kfg_proto_field_list;
    l_hdr_blob blob;
    l_hdr      kfg_proto_field_list;
    l_ent_blob blob;
    l_ent_f    kfg_proto_field_list;
  begin
    p_entities := kfg_feed_entity_list();
    l_top := parse_fields(p_blob);

    l_hdr_blob := f_blob(l_top, 1);
    if l_hdr_blob is null then
      raise_application_error(-20110, 'GTFS-RT parse: hianyzo feed header');
    end if;
    l_hdr := parse_fields(l_hdr_blob);
    p_version     := f_string(l_hdr, 1);
    p_incremental := nvl(f_varint(l_hdr, 2), 0);
    p_header_ts   := f_varint(l_hdr, 3);

    for i in 1 .. f_count(l_top, 2) loop
      l_ent_blob := f_blob(l_top, 2, i);
      l_ent_f    := parse_fields(l_ent_blob);
      declare
        l_e kfg_feed_entity := kfg_feed_entity(
          entity_id       => f_string(l_ent_f, 1),
          is_deleted      => nvl(f_varint(l_ent_f, 2), 0),
          trip_update     => null,
          vehicle         => null,
          alert           => null,
          has_trip_update => 0,
          has_vehicle     => 0,
          has_alert       => 0
        );
      begin
        if f_blob(l_ent_f, 3) is not null then
          l_e.trip_update := decode_trip_update(f_blob(l_ent_f, 3));
          l_e.has_trip_update := 1;
        end if;
        if f_blob(l_ent_f, 4) is not null then
          l_e.vehicle := decode_vehicle_position(f_blob(l_ent_f, 4));
          l_e.has_vehicle := 1;
        end if;
        if f_blob(l_ent_f, 5) is not null then
          l_e.alert := decode_alert(f_blob(l_ent_f, 5));
          l_e.has_alert := 1;
        end if;
        p_entities.extend;
        p_entities(p_entities.count) := l_e;
      end;
    end loop;
  end decode_feed;

end kfg_gtfs_rt;
/
