create or replace package body kfg_test_fetch_parse as

  c_route_test constant varchar2(64) := 'R-TEST';
  c_trip_test  constant varchar2(64) := 'T-TEST';
  c_trip_other constant varchar2(64) := 'T-OTHER';

  procedure seed_static is
  begin
    insert into kfg_st_route values (c_route_test, 'BKK', 'T1', 'Teszt villamos', 0);
    insert into kfg_st_route values ('R-OTHER', 'BKK', 'X9', 'Nem kivalasztott', 3);
    insert into kfg_st_trip (trip_id, route_id, service_id) values (c_trip_test, c_route_test, 'SVC');
    insert into kfg_st_trip (trip_id, route_id, service_id) values (c_trip_other, 'R-OTHER', 'SVC');
    insert into kfg_chosen_route (route_short_name, route_id) values ('T1', c_route_test);
  end seed_static;

  procedure unseed_static is
  begin
    delete from kfg_chosen_route where route_id = c_route_test;
    delete from kfg_st_trip where trip_id in (c_trip_test, c_trip_other);
    delete from kfg_st_route where route_id in (c_route_test, 'R-OTHER');
  end unseed_static;

  -- TripUpdates feed: 1 kivalasztott + 1 nem kivalasztott jarat
  function build_tu_feed return blob is
    l_header raw(1000); l_trip1 raw(1000); l_trip2 raw(1000); l_stu raw(1000);
    l_tu1 raw(2000); l_tu2 raw(2000); l_feed raw(32767);
  begin
    l_header := kfg_test_enc.f_string(1, '2.0') || kfg_test_enc.f_varint(3, 1729000008);
    l_trip1  := kfg_test_enc.f_string(1, c_trip_test) || kfg_test_enc.f_string(5, c_route_test);
    l_stu    := kfg_test_enc.f_varint(1, 1) || kfg_test_enc.f_string(4, 'BKK_S1')
             || kfg_test_enc.f_msg(3, kfg_test_enc.f_varint(1, 90));   -- departure delay 90 mp
    l_tu1    := kfg_test_enc.f_msg(1, l_trip1) || kfg_test_enc.f_msg(2, l_stu)
             || kfg_test_enc.f_msg(3, kfg_test_enc.f_string(1, 'V1'))
             || kfg_test_enc.f_varint(5, 90);
    l_trip2  := kfg_test_enc.f_string(1, c_trip_other) || kfg_test_enc.f_string(5, 'R-OTHER');
    l_tu2    := kfg_test_enc.f_msg(1, l_trip2) || kfg_test_enc.f_varint(5, 30);
    l_feed   := kfg_test_enc.f_msg(1, l_header)
             || kfg_test_enc.f_msg(2, kfg_test_enc.f_string(1, 'e1') || kfg_test_enc.f_msg(3, l_tu1))
             || kfg_test_enc.f_msg(2, kfg_test_enc.f_string(1, 'e2') || kfg_test_enc.f_msg(3, l_tu2));
    return kfg_test_enc.to_blob(l_feed);
  end build_tu_feed;

  procedure run is
    l_raw_id integer;
    l_n      integer;
    l_raised boolean;
    l_blob   blob;
  begin
    dbms_output.put_line('== kfg_test_fetch_parse ==');
    seed_static;

    -- 1) parse: kivalasztott bekerul, nem kivalasztott kiszuresre kerul
    l_blob := build_tu_feed();
    insert into kfg_rt_raw (feed_type, http_status, feed_timestamp, payload, payload_bytes, parse_status)
    values ('TRIP_UPDATES', 200, 1729000008, l_blob, dbms_lob.getlength(l_blob), 'NEW')
    returning raw_id into l_raw_id;

    kfg_parse.parse_one(l_raw_id);

    select count(*) into l_n from kfg_rt_trip_update where raw_id = l_raw_id;
    kfg_test.assert_eq('parse: 1 TU kerul be (a nem kivalasztott kiszurve)', 1, l_n);

    select count(*) into l_n from kfg_rt_trip_update where raw_id = l_raw_id and trip_id = c_trip_test;
    kfg_test.assert_eq('parse: a megfelelo jarat kerult be', 1, l_n);

    select count(*) into l_n from kfg_rt_stop_time_update where raw_id = l_raw_id;
    kfg_test.assert_eq('parse: 1 STU kerul be', 1, l_n);

    select count(*) into l_n from kfg_rt_stop_time_update where raw_id = l_raw_id and departure_delay = 90;
    kfg_test.assert_eq('parse: STU keses erteke helyes (90 mp)', 1, l_n);

    select skipped_count into l_n from kfg_rt_raw where raw_id = l_raw_id;
    kfg_test.assert_eq('parse: skipped_count = 1 (T-OTHER)', 1, l_n);

    -- 2) ujrafuttatas: nincs duplikatum
    kfg_parse.parse_one(l_raw_id);
    select count(*) into l_n from kfg_rt_trip_update where raw_id = l_raw_id;
    kfg_test.assert_eq('idempotencia: TU szam nem valtozik ujrafuttatasra', 1, l_n);
    select count(*) into l_n from kfg_rt_stop_time_update where raw_id = l_raw_id;
    kfg_test.assert_eq('idempotencia: STU szam nem valtozik ujrafuttatasra', 1, l_n);

    -- 3) (feed_type, feed_timestamp) unicitas
    l_raised := false;
    begin
      insert into kfg_rt_raw (feed_type, http_status, feed_timestamp, parse_status)
      values ('TRIP_UPDATES', 200, 1729000008, 'NEW');
    exception when dup_val_on_index then
      l_raised := true;
    end;
    kfg_test.assert_true('dedup: azonos feed_timestamp visszautasitva', l_raised);

    -- 4) reparse ERROR-rol: raw ERROR-ra allitasa es visszaallitas
    update kfg_rt_raw set parse_status = 'ERROR' where raw_id = l_raw_id;
    commit;
    kfg_parse.reparse(l_raw_id);
    select count(*) into l_n from kfg_rt_trip_update where raw_id = l_raw_id;
    kfg_test.assert_eq('reparse: rebuild utan is 1 TU', 1, l_n);

    -- takaritas (a duplikalt feed_timestamp-u probasorokat is)
    -- commit a torles elott: lezarja a teszt kozbeni zar-foglalasokat
    -- (az ADB 23.26.4-en a hosszan tarto sajat zarak ORA-12860-at tudnak okozni)
    commit;
    delete from kfg_rt_stop_time_update where raw_id = l_raw_id;
    delete from kfg_rt_trip_update where raw_id = l_raw_id;
    -- ADB 23.26.x engine-hiba: a payload-os sor delete-je ORA-12860-at dob
    -- (sibling row lock) - a teszt-schema szemete nem erdekes, jeloljuk be.
    update kfg_rt_raw set parse_status = 'DONE_TST' where raw_id = l_raw_id;
    unseed_static;
    commit;
  exception
    when others then
      rollback;
      begin
        update kfg_rt_raw set parse_status = 'DONE_TST' where feed_type = 'TRIP_UPDATES' and feed_timestamp = 1729000008;
        unseed_static;
        commit;
      exception when others then null;
      end;
      raise;
  end run;

end kfg_test_fetch_parse;
/
