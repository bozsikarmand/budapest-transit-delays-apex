create or replace package body kfg_test_gtfs_rt as

  procedure test_to_signed64 is
  begin
    kfg_test.assert_eq('signed64: null', to_number(null), kfg_gtfs_rt.to_signed64(null));
    kfg_test.assert_eq('signed64: 0', 0, kfg_gtfs_rt.to_signed64(0));
    kfg_test.assert_eq('signed64: 300', 300, kfg_gtfs_rt.to_signed64(300));
    kfg_test.assert_eq('signed64: -1 (2^64-1)', -1, kfg_gtfs_rt.to_signed64(18446744073709551615));
    kfg_test.assert_eq('signed64: -299', -299, kfg_gtfs_rt.to_signed64(18446744073709551317));
    kfg_test.assert_eq('signed64: min int64', -9223372036854775808, kfg_gtfs_rt.to_signed64(9223372036854775808));
  end test_to_signed64;

  procedure test_parse_primitives is
    l_raw    raw(100);
    l_fields kfg_proto_field_list;
  begin
    -- 1. mezo: varint 300 ; 2. mezo: string "AB" ; 3. mezo: float 47.5 ; 4. mezo: double 19.25
    l_raw := kfg_test_enc.f_varint(1, 300)
          || kfg_test_enc.f_string(2, 'AB')
          || kfg_test_enc.f_float(3, 47.5)
          || kfg_test_enc.f_double(4, 19.25);
    l_fields := kfg_gtfs_rt.parse_fields(kfg_test_enc.to_blob(l_raw));

    kfg_test.assert_eq('primitives: mezoszam', 4, l_fields.count);
    kfg_test.assert_eq('primitives: varint 300', 300, kfg_gtfs_rt.f_varint(l_fields, 1));
    kfg_test.assert_eq('primitives: string AB', 'AB', kfg_gtfs_rt.f_string(l_fields, 2));
    kfg_test.assert_eq('primitives: float 47.5', 47.5, kfg_gtfs_rt.f_fixed(l_fields, 3));
    kfg_test.assert_eq('primitives: double 19.25', 19.25, kfg_gtfs_rt.f_fixed(l_fields, 4));
    kfg_test.assert_null('primitives: hianyzo mezo null', kfg_gtfs_rt.f_string(l_fields, 99));
    kfg_test.assert_eq('primitives: count', 1, kfg_gtfs_rt.f_count(l_fields, 3));
  end test_parse_primitives;

  procedure test_full_feed is
    l_header  raw(1000);
    l_trip    raw(1000);
    l_pos     raw(1000);
    l_veh     raw(1000);
    l_stu     raw(1000);
    l_tu      raw(1000);
    l_feed    raw(32767);
    l_version varchar2(10);
    l_hdr_ts  number;
    l_incr    number;
    l_ent     kfg_feed_entity_list;
  begin
    l_header := kfg_test_enc.f_string(1, '2.0') || kfg_test_enc.f_varint(3, 1729000000);
    l_trip   := kfg_test_enc.f_string(1, 'BKK_901') || kfg_test_enc.f_string(5, 'BKK_0100')
             || kfg_test_enc.f_varint(6, 0);
    l_pos    := kfg_test_enc.f_float(1, 47.5) || kfg_test_enc.f_float(2, 19.0);
    l_veh    := kfg_test_enc.f_msg(1, l_trip) || kfg_test_enc.f_msg(2, l_pos)
             || kfg_test_enc.f_varint(4, 1)                      -- STOPPED_AT
             || kfg_test_enc.f_varint(5, 1729000001)
             || kfg_test_enc.f_string(7, 'BKK_B0001');
    l_stu    := kfg_test_enc.f_varint(1, 5) || kfg_test_enc.f_string(4, 'BKK_B0005')
             || kfg_test_enc.f_msg(2, kfg_test_enc.f_varint(1, 60))   -- arrival delay
             || kfg_test_enc.f_msg(3, kfg_test_enc.f_varint(1, 90));  -- departure delay
    l_tu     := kfg_test_enc.f_msg(1, l_trip)
             || kfg_test_enc.f_msg(2, l_stu)
             || kfg_test_enc.f_msg(3, kfg_test_enc.f_string(1, 'V1'))
             || kfg_test_enc.f_varint(4, 1729000002)
             || kfg_test_enc.f_varint(5, 120);
    l_feed   := kfg_test_enc.f_msg(1, l_header)
             || kfg_test_enc.f_msg(2, kfg_test_enc.f_string(1, 'e1') || kfg_test_enc.f_msg(4, l_veh))
             || kfg_test_enc.f_msg(2, kfg_test_enc.f_string(1, 'e2') || kfg_test_enc.f_msg(3, l_tu));

    kfg_gtfs_rt.decode_feed(kfg_test_enc.to_blob(l_feed), l_version, l_hdr_ts, l_incr, l_ent);

    -- header
    kfg_test.assert_eq('feed: verzio', '2.0', l_version);
    kfg_test.assert_eq('feed: header timestamp', 1729000000, l_hdr_ts);
    kfg_test.assert_eq('feed: incrementality (default 0)', 0, l_incr);
    -- entitasok
    kfg_test.assert_eq('feed: entitas szam', 2, l_ent.count);
    kfg_test.assert_eq('feed: e1 id', 'e1', l_ent(1).entity_id);
    kfg_test.assert_eq('feed: e1 is_deleted default', 0, l_ent(1).is_deleted);
    -- vehicle entity
    kfg_test.assert_eq('vehicle: trip_id', 'BKK_901', l_ent(1).vehicle.trip.trip_id);
    kfg_test.assert_eq('vehicle: route_id', 'BKK_0100', l_ent(1).vehicle.trip.route_id);
    kfg_test.assert_eq('vehicle: lat', 47.5, l_ent(1).vehicle.position.latitude);
    kfg_test.assert_eq('vehicle: lon', 19.0, l_ent(1).vehicle.position.longitude);
    kfg_test.assert_eq('vehicle: current_status', 1, l_ent(1).vehicle.current_status);
    kfg_test.assert_eq('vehicle: timestamp', 1729000001, l_ent(1).vehicle.vp_timestamp);
    kfg_test.assert_eq('vehicle: stop_id', 'BKK_B0001', l_ent(1).vehicle.stop_id);
    -- trip_update entity
    kfg_test.assert_eq('tu: trip_id', 'BKK_901', l_ent(2).trip_update.trip.trip_id);
    kfg_test.assert_eq('tu: vehicle id', 'V1', l_ent(2).trip_update.vehicle.vehicle_id);
    kfg_test.assert_eq('tu: timestamp', 1729000002, l_ent(2).trip_update.tu_timestamp);
    kfg_test.assert_eq('tu: trip-level delay', 120, l_ent(2).trip_update.delay);
    kfg_test.assert_eq('tu: stop_time_update szam', 1, l_ent(2).trip_update.stop_time_updates.count);
    kfg_test.assert_eq('stu: stop_sequence', 5, l_ent(2).trip_update.stop_time_updates(1).stop_sequence);
    kfg_test.assert_eq('stu: stop_id', 'BKK_B0005', l_ent(2).trip_update.stop_time_updates(1).stop_id);
    kfg_test.assert_eq('stu: arrival delay', 60, l_ent(2).trip_update.stop_time_updates(1).arrival.delay);
    kfg_test.assert_eq('stu: departure delay', 90, l_ent(2).trip_update.stop_time_updates(1).departure.delay);
    -- zaszlok
    kfg_test.assert_eq('flags: e1 has_vehicle', 1, l_ent(1).has_vehicle);
    kfg_test.assert_eq('flags: e1 has_trip_update', 0, l_ent(1).has_trip_update);
    kfg_test.assert_eq('flags: e2 has_trip_update', 1, l_ent(2).has_trip_update);
  end test_full_feed;

  procedure test_garbage_handling is
    l_raised boolean := false;
    l_dummy  kfg_proto_field_list;
  begin
    begin
      l_dummy := kfg_gtfs_rt.parse_fields(kfg_test_enc.to_blob(hextoraw('FF')));
    exception when others then
      l_raised := true;
    end;
    kfg_test.assert_true('garbage: csonka varint hibat dob', l_raised);

    l_raised := false;
    begin
      -- wire type 3 (start group) nem tamogatott
      l_dummy := kfg_gtfs_rt.parse_fields(kfg_test_enc.to_blob(hextoraw('0B')));
    exception when others then
      l_raised := true;
    end;
    kfg_test.assert_true('garbage: nem tamogatott wire type hibat dob', l_raised);
  end test_garbage_handling;

  procedure run is
  begin
    dbms_output.put_line('== kfg_test_gtfs_rt ==');
    test_to_signed64;
    test_parse_primitives;
    test_full_feed;
    test_garbage_handling;
  end run;

end kfg_test_gtfs_rt;
/
