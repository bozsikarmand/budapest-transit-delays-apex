create or replace package body kfg_test_anal as

  c_route constant varchar2(64) := 'R-AN';
  c_trip_a constant varchar2(64) := 'T-ANA';
  c_trip_b constant varchar2(64) := 'T-ANB';

  procedure seed_static is
  begin
    insert into kfg_st_route values (c_route, 'BKK', 'AN1', 'Teszt anal', 0);
    insert into kfg_st_trip (trip_id, route_id, service_id) values (c_trip_a, c_route, 'SVC');
    insert into kfg_st_trip (trip_id, route_id, service_id) values (c_trip_b, c_route, 'SVC');
    insert into kfg_chosen_route (route_short_name, route_id) values ('AN1', c_route);
  end seed_static;

  procedure unseed_static is
  begin
    delete from kfg_chosen_route where route_id = c_route;
    delete from kfg_st_trip where trip_id in (c_trip_a, c_trip_b);
    delete from kfg_st_route where route_id = c_route;
  end unseed_static;

  -- Headway: ket jarmu ugyanabban a megalloban 120 mp kulonbseggel erkezik
  -- (STOPPED_AT). Varhato: headway_avg_s = 120, cv = 0, extra_wait = 0.
  procedure test_headway is
    l_n integer;
    l_avg number;
    l_cv number;
    l_bp date;
  begin
    l_bp := trunc(cast(systimestamp at time zone 'Europe/Budapest' as date));
    -- A jarat: 10:00-kor S1-ben, B jarat: 10:02-kor S1-ben (UTC)
    insert into kfg_rt_raw (feed_type, fetched_at, feed_timestamp, parse_status)
    values ('VEHICLE_POSITIONS', cast(sys_extract_utc(systimestamp) as timestamp), 1729000500, 'NEW');
    insert into kfg_rt_vehicle_position (
      raw_id, trip_id, route_id, vehicle_id, stop_id, current_status, observed_at)
    values ((select max(raw_id) from kfg_rt_raw), c_trip_a, c_route, 'V-ANA', 'S1', 1, cast(sys_extract_utc(systimestamp) as timestamp));
    insert into kfg_rt_raw (feed_type, fetched_at, feed_timestamp, parse_status)
    values ('VEHICLE_POSITIONS', cast(sys_extract_utc(systimestamp) as timestamp), 1729000501, 'NEW');
    insert into kfg_rt_vehicle_position (
      raw_id, trip_id, route_id, vehicle_id, stop_id, current_status, observed_at)
    values ((select max(raw_id) from kfg_rt_raw), c_trip_b, c_route, 'V-ANB', 'S1', 1,
            cast(sys_extract_utc(systimestamp) as timestamp) + interval '2' minute);
    commit;

    kfg_metrics.build_headway(l_bp);

    select count(*), max(headway_avg_s), max(cv)
    into l_n, l_avg, l_cv
    from kfg_agg_headway
    where route_id = c_route and nap = l_bp;

    kfg_test.assert_true('headway: lett aggregalt sor', l_n > 0);
    kfg_test.assert_eq('headway: atlag 120 mp (2 perc kulonbseg)', 120, round(l_avg));
    kfg_test.assert_eq('headway: cv = 0 (szabalyos)', 0, l_cv);

    delete from kfg_agg_headway where route_id = c_route;
    delete from kfg_rt_vehicle_position where vehicle_id in ('V-ANA','V-ANB');
    delete from kfg_rt_raw where feed_timestamp in (1729000500, 1729000501);
    commit;
  exception
    when others then
      rollback;
      begin
        delete from kfg_agg_headway where route_id = c_route;
        delete from kfg_rt_vehicle_position where vehicle_id in ('V-ANA','V-ANB');
        delete from kfg_rt_raw where feed_timestamp in (1729000500, 1729000501);
        commit;
      exception when others then null;
      end;
      raise;
  end test_headway;

  -- trip_map: az RT trip_id megegyezik a statikussal -> parositva;
  -- ismeretlen id -> null (nem parosithato)
  procedure test_trip_map is
    l_mapped integer;
    l_unmapped integer;
  begin
    insert into kfg_rt_raw (feed_type, fetched_at, feed_timestamp, parse_status)
    values ('TRIP_UPDATES', cast(sys_extract_utc(systimestamp) as timestamp), 1729000600, 'NEW');
    insert into kfg_rt_trip_update (raw_id, trip_id, route_id, observed_at)
    values ((select max(raw_id) from kfg_rt_raw), c_trip_a, c_route, cast(sys_extract_utc(systimestamp) as timestamp));
    insert into kfg_rt_raw (feed_type, fetched_at, feed_timestamp, parse_status)
    values ('TRIP_UPDATES', cast(sys_extract_utc(systimestamp) as timestamp), 1729000601, 'NEW');
    insert into kfg_rt_trip_update (raw_id, trip_id, route_id, observed_at)
    values ((select max(raw_id) from kfg_rt_raw), 'T-ISMERETLEN-999', c_route, cast(sys_extract_utc(systimestamp) as timestamp));
    commit;

    delete from kfg_trip_map where rt_trip_id in (c_trip_a, 'T-ISMERETLEN-999');
    kfg_metrics.build_trip_map;

    select count(*) into l_mapped from kfg_trip_map
    where rt_trip_id = c_trip_a and static_trip_id = c_trip_a;
    select count(*) into l_unmapped from kfg_trip_map
    where rt_trip_id = 'T-ISMERETLEN-999' and static_trip_id is null;

    kfg_test.assert_eq('trip_map: azonosito-egyezes felismerve', 1, l_mapped);
    kfg_test.assert_eq('trip_map: ismeretlen null-lal jelolve', 1, l_unmapped);

    delete from kfg_trip_map where rt_trip_id in (c_trip_a, 'T-ISMERETLEN-999');
    delete from kfg_rt_trip_update where trip_id in (c_trip_a, 'T-ISMERETLEN-999');
    delete from kfg_rt_raw where feed_timestamp in (1729000600, 1729000601);
    commit;
  exception
    when others then
      rollback;
      begin
        delete from kfg_trip_map where rt_trip_id in (c_trip_a, 'T-ISMERETLEN-999');
        delete from kfg_rt_trip_update where trip_id in (c_trip_a, 'T-ISMERETLEN-999');
        delete from kfg_rt_raw where feed_timestamp in (1729000600, 1729000601);
        commit;
      exception when others then null;
      end;
      raise;
  end test_trip_map;

  -- Elorejelzes: van ma orankent adat -> a kovetkezo orara keszul sor,
  -- pontszam 0..100, days_used szamolva
  procedure test_prediction is
    l_n integer;
    l_score number;
    l_bp date;
  begin
    l_bp := trunc(cast(systimestamp at time zone 'Europe/Budapest' as date));
    insert into kfg_agg_route_hour (route_id, nap, ora, obs_count, median_dep_delay, p90_dep_delay, avg_dep_delay, pct_dep_gt5)
    values (c_route, l_bp, 10, 100, 120, 300, 150, 10);
    commit;

    delete from kfg_pred_next where route_id = c_route;
    kfg_metrics.build_prediction;

    select count(*), max(pred_score) into l_n, l_score
    from kfg_pred_next
    where route_id = c_route
      -- a kovetkezo ora napja: 23 ora utan mar a holnapi nap
      and pred_nap = trunc(cast(systimestamp at time zone 'Europe/Budapest' as date) + 1/24);

    kfg_test.assert_eq('predikcio: sor keszult', 1, l_n);
    kfg_test.assert_true('predikcio: pontszam 0..100 kozott', l_score between 0 and 100);

    delete from kfg_pred_next where route_id = c_route;
    delete from kfg_agg_route_hour where route_id = c_route;
    commit;
  exception
    when others then
      rollback;
      begin
        delete from kfg_pred_next where route_id = c_route;
        delete from kfg_agg_route_hour where route_id = c_route;
        commit;
      exception when others then null;
      end;
      raise;
  end test_prediction;

  -- Elorejelzes: a korabbi napok AZONOS orajanak pontszamabol keszul, nem a
  -- teljes napok pontszamabol. A kovetkezo ora tegnap kesesmentes volt (100
  -- pont), a nap tobbi oraja nagyon rossz (0 pont).
  procedure test_prediction_hour is
    l_kov date := trunc(cast(systimestamp at time zone 'Europe/Budapest' as date), 'hh24') + 1/24;
    l_nap date := trunc(l_kov);
    l_ora integer := to_number(to_char(l_kov, 'hh24'));
    l_score number;
    l_days integer;
    procedure takarit is
    begin
      delete from kfg_pred_next where route_id = c_route;
      delete from kfg_agg_route_hour where route_id = c_route;
      commit;
    end;
  begin
    for i in 0 .. 23 loop
      insert into kfg_agg_route_hour (route_id, nap, ora, obs_count, avg_dep_delay, pct_dep_gt5)
      values (c_route, l_nap - 1, i, 100,
              case when i = l_ora then 0 else 600 end,
              case when i = l_ora then 0 else 100 end);
    end loop;
    commit;

    kfg_metrics.build_prediction;

    select max(pred_score), max(days_used) into l_score, l_days
    from kfg_pred_next
    where route_id = c_route and pred_nap = l_nap and pred_ora = l_ora;

    kfg_test.assert_eq('predikcio: az adott ora pontszama szamit', 100, l_score);
    kfg_test.assert_eq('predikcio: egy korabbi nap', 1, l_days);
    takarit;
  exception
    when others then
      rollback;
      takarit;
      raise;
  end test_prediction_hour;

  procedure run is
  begin
    dbms_output.put_line('== kfg_test_anal ==');
    seed_static;
    test_headway;
    test_trip_map;
    test_prediction;
    test_prediction_hour;
    unseed_static;
    commit;
  exception
    when others then
      rollback;
      begin unseed_static; commit; exception when others then null; end;
      raise;
  end run;

end kfg_test_anal;
/
