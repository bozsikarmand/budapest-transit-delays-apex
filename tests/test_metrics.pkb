create or replace package body kfg_test_metrics as

  c_route constant varchar2(64) := 'R-MET';
  c_trip  constant varchar2(64) := 'T-MET';

  procedure run is
    l_raw integer;
    l_med number;
    l_pct number;
    l_obs integer;
    -- a nézet nap/óra értékei budapesti idő szerint készülnek - a sysdate
    -- (session-tz) és a budapesti nap éjfél és egy között eltér (2026-11-03:
    -- ORA-01403 a teszten 23-24h UTC kozott); minden datumkezeles BP-idore
    l_bp date := trunc(cast(systimestamp at time zone 'Europe/Budapest' as date));
  begin
    dbms_output.put_line('== kfg_test_metrics ==');

    -- gtfs_time_to_secs
    kfg_test.assert_eq('gtfs time: 25:30:00 = 91800 (ejszakai atcsuszas)', 91800,
                       kfg_gtfs_static.gtfs_time_to_secs('25:30:00'));
    kfg_test.assert_eq('gtfs time: 08:05:09 = 29109', 29109,
                       kfg_gtfs_static.gtfs_time_to_secs('08:05:09'));
    kfg_test.assert_null('gtfs time: hibas formatum -> null',
                         kfg_gtfs_static.gtfs_time_to_secs('8:5'));
    kfg_test.assert_null('gtfs time: null -> null',
                         kfg_gtfs_static.gtfs_time_to_secs(null));

    -- Aggregalas: 2 megfigyeles, kesesek 90 es 450 mp -> median 270, %gt5 = 50
    insert into kfg_st_route values (c_route, 'BKK', 'M1', 'Teszt metrika', 0);
    insert into kfg_st_trip (trip_id, route_id, service_id) values (c_trip, c_route, 'SVC');
    insert into kfg_chosen_route (route_short_name, route_id) values ('M1', c_route);

    insert into kfg_rt_raw (feed_type, http_status, feed_timestamp, parse_status)
    values ('TRIP_UPDATES', 200, 1729000999, 'NEW') returning raw_id into l_raw;
    insert into kfg_rt_trip_update (raw_id, entity_id, trip_id, route_id, observed_at)
    values (l_raw, 'm1', c_trip, c_route, systimestamp);
    -- a BKK feed kesese: becsult - menetrendi indulas (epoch); itt 90 es 450 mp
    insert into kfg_rt_stop_time_update (raw_id, trip_id, stop_sequence, stop_id,
                                         departure_time, sched_departure_time, observed_at)
    values (l_raw, c_trip, 1, 'S1', 1792101600 + 3600, 1792101600 + 3600 - 90, systimestamp);
    insert into kfg_rt_stop_time_update (raw_id, trip_id, stop_sequence, stop_id,
                                         departure_time, sched_departure_time, observed_at)
    values (l_raw, c_trip, 2, 'S2', 1792101600 + 3600, 1792101600 + 3600 - 450, systimestamp);
    commit;

    kfg_metrics.build_route_hourly(l_bp);

    select median_dep_delay, pct_dep_gt5, obs_count
    into l_med, l_pct, l_obs
    from kfg_agg_route_hour
    where route_id = c_route and nap = l_bp
      and ora = to_number(to_char(systimestamp at time zone 'Europe/Budapest', 'hh24'));

    kfg_test.assert_eq('agg: megfigyelesszam = 2', 2, l_obs);
    kfg_test.assert_eq('agg: median keses = 270 mp', 270, l_med);
    kfg_test.assert_eq('agg: >5 perc arany = 50%', 50, l_pct);

    -- Reliability pontszam: avg=270 -> 100-22.5-25 = 52.5
    kfg_test.assert_eq('score: vart 52.5', 52.5,
                       kfg_metrics.reliability_score(c_route, l_bp));

    -- a reliability inline keplet (AI-eszkoz, kezdolap) szinkronban a fuggvennyel:
    -- ha a definiciot valahol atirok, a teszt elkapja az elterest
    declare
      l_fn number;
      l_inline number;
    begin
      l_fn := kfg_metrics.reliability_score(c_route, l_bp);
      select round(100 - least(avg(avg_dep_delay), 600) / 600 * 50
                        - avg(pct_dep_gt5) / 100 * 50, 1)
        into l_inline
        from kfg_agg_route_hour
        where route_id = c_route and nap = l_bp;
      kfg_test.assert_eq('reliability: inline keplet = fuggveny', l_fn, l_inline);
    end;

    -- takaritas
    delete from kfg_agg_route_hour where route_id = c_route;
    delete from kfg_rt_stop_time_update where raw_id = l_raw;
    delete from kfg_rt_trip_update where raw_id = l_raw;
    delete from kfg_rt_raw where raw_id = l_raw;
    delete from kfg_chosen_route where route_id = c_route;
    delete from kfg_st_trip where trip_id = c_trip;
    delete from kfg_st_route where route_id = c_route;
    commit;
  exception
    when others then
      rollback;
      begin
        delete from kfg_rt_stop_time_update where trip_id = c_trip;
        delete from kfg_rt_trip_update where trip_id = c_trip;
        delete from kfg_rt_raw where feed_timestamp = 1729000999;
        delete from kfg_agg_route_hour where route_id = c_route;
        delete from kfg_st_trip where trip_id = c_trip;
        delete from kfg_st_route where route_id = c_route;
        delete from kfg_chosen_route where route_id = c_route;
        commit;
      exception when others then null;
      end;
      raise;
  end run;

end kfg_test_metrics;
/
