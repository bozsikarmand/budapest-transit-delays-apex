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

    -- Szuro: a -5 perc es +3 ora kozotti savon kivuli keses hibas adat (2026-12-18)
    declare
      type t_num is table of number;
      l_delays t_num := t_num(-300, 10800, -301, 10801, 73750);
      l_cnt integer;
      l_min number;
      l_max number;
    begin
      for i in 1 .. l_delays.count loop
        insert into kfg_rt_stop_time_update (raw_id, trip_id, stop_sequence, stop_id,
                                             departure_time, sched_departure_time, observed_at)
        values (l_raw, c_trip, 10 + i, 'S-SZURO', 1792101600 + l_delays(i), 1792101600, systimestamp);
      end loop;
      select count(*), min(keses_mp), max(keses_mp) into l_cnt, l_min, l_max
        from kfg_vw_dep_delay_obs where route_id = c_route and stop_id = 'S-SZURO';
      kfg_test.assert_eq('szuro: csak a savon beluli keses marad', 2, l_cnt);
      kfg_test.assert_eq('szuro: also hatar = -300 mp', -300, l_min);
      kfg_test.assert_eq('szuro: felso hatar = 10800 mp', 10800, l_max);
      -- menetrendi ido nelkuli sor (keses = null) tovabbra is latszik
      insert into kfg_rt_stop_time_update (raw_id, trip_id, stop_sequence, stop_id, departure_time, observed_at)
      values (l_raw, c_trip, 20, 'S-NULL', 1792101600, systimestamp);
      select count(*) into l_cnt
        from kfg_vw_dep_delay_obs where route_id = c_route and stop_id = 'S-NULL' and keses_mp is null;
      kfg_test.assert_eq('szuro: keses nelkuli sor megmarad', 1, l_cnt);
    end;

    -- A szolgaltatasi nap kezdete: del minusz 12 ora (GTFS). Oraatallitaskor ez
    -- nem ejfel: 08:00 okt. 25-en 07:00 UTC (CET), marc. 28-an 06:00 UTC (CEST).
    declare
      l_cnt integer;
      procedure ellenoriz(p_nap varchar2, p_utc date) is
        l_sched number;
        l_epoch number := round((p_utc - date '1970-01-01') * 86400);
      begin
        update kfg_rt_trip_update set trip_start_date = p_nap where raw_id = l_raw and trip_id = c_trip;
        update kfg_rt_stop_time_update set departure_time = l_epoch + 60
         where raw_id = l_raw and stop_id = 'S-DST';
        select max(menetrendi_indulas_epoch) into l_sched
          from kfg_vw_dep_delay_obs where route_id = c_route and stop_id = 'S-DST';
        kfg_test.assert_eq('szolgaltatasi nap: ' || p_nap || ' 08:00', l_epoch, l_sched);
      end;
    begin
      insert into kfg_st_stop (stop_id, stop_name) values ('S-DST', 'Teszt');
      insert into kfg_st_stop_time (trip_id, stop_sequence, stop_id, departure_secs)
      values (c_trip, 30, 'S-DST', 8 * 3600);
      insert into kfg_trip_map (rt_trip_id, route_id, static_trip_id, mapped_at)
      values (c_trip, c_route, c_trip, systimestamp);
      insert into kfg_rt_stop_time_update (raw_id, trip_id, stop_sequence, stop_id, departure_time, observed_at)
      values (l_raw, c_trip, 30, 'S-DST', 0, systimestamp);
      ellenoriz('20261201', to_date('2026-12-01 07:00', 'YYYY-MM-DD HH24:MI'));
      ellenoriz('20261025', to_date('2026-10-25 07:00', 'YYYY-MM-DD HH24:MI'));
      ellenoriz('20270328', to_date('2027-03-28 06:00', 'YYYY-MM-DD HH24:MI'));
      -- indulasi nap nelkul nincs menetrendi ido, de a sor hiba nelkul latszik
      update kfg_rt_trip_update set trip_start_date = null where raw_id = l_raw and trip_id = c_trip;
      select count(*) into l_cnt
        from kfg_vw_dep_delay_obs where route_id = c_route and stop_id = 'S-DST' and keses_mp is null;
      kfg_test.assert_eq('szolgaltatasi nap: hianyzo indulasi nap -> null', 1, l_cnt);
      delete from kfg_trip_map where rt_trip_id = c_trip;
      delete from kfg_st_stop_time where trip_id = c_trip;
      delete from kfg_st_stop where stop_id = 'S-DST';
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
        delete from kfg_trip_map where rt_trip_id = c_trip;
        delete from kfg_st_stop_time where trip_id = c_trip;
        delete from kfg_st_stop where stop_id = 'S-DST';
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
