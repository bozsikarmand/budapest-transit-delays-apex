create or replace package body kfg_metrics as

  -- --------------------------------------------------------------------------
  -- Vonali pontosság óránként (töröl + újraépít; így hibás futás után
  -- biztonsággal újrafuttatható)
  -- --------------------------------------------------------------------------
  procedure build_route_hourly(p_day in date default null) is
  begin
    delete from kfg_agg_route_hour
    where p_day is null or nap = p_day;

    insert into kfg_agg_route_hour (
      route_id, nap, ora, obs_count, tu_count,
      median_dep_delay, p90_dep_delay, avg_dep_delay, pct_dep_gt5)
    select
      d.route_id,
      d.nap,
      d.ora,
      count(*),
      (select count(distinct tu.trip_id)
         from kfg_rt_trip_update tu
        where tu.route_id = d.route_id
          and trunc(tu.observed_at) = d.nap
          and to_number(to_char(tu.observed_at, 'hh24')) = d.ora),
      percentile_cont(0.5) within group (order by d.keses_mp),
      percentile_cont(0.9)  within group (order by d.keses_mp),
      avg(d.keses_mp),
      avg(case when d.keses_mp > 300 then 100 else 0 end)
    from kfg_vw_dep_delay_obs d
    where (p_day is null or d.nap = p_day)
      and d.route_id in (select route_id from kfg_chosen_route)
    group by d.route_id, d.nap, d.ora;
    commit;
  end build_route_hourly;

  -- --------------------------------------------------------------------------
  -- Megbizhatosagi pontszam: 100 - buntetesek
  --   - atlagos keses alapjan: min(avg_mp, 600)/600 * 50
  --   - >5 perc megfigyelesek aranya * 50
  -- (Reszletes indoklas: MODSZERTAN.md. A mutatot az adatok alapjan fogjuk
  --  hangolni - ez a v0 definicio.)
  -- --------------------------------------------------------------------------
  function reliability_score(p_route_id in varchar2, p_day in date) return number is
    l_avg number;
    l_pct number;
  begin
    select avg(avg_dep_delay), avg(pct_dep_gt5)
    into l_avg, l_pct
    from kfg_agg_route_hour
    where route_id = p_route_id and nap = p_day;

    if l_avg is null then
      return null;  -- nincs eleg adat
    end if;

    return round(100 - least(nvl(l_avg, 0), 600) / 600 * 50
                       - nvl(l_pct, 0) / 100 * 50, 1);
  end reliability_score;

  -- --------------------------------------------------------------------------
  -- Retencio: a nyers/feldolgozott nagy tablakkor tombolnank (a TU feed
  -- ~140e sort kuld percenkent). Az aggregalt mutatok megmaradnak, a
  -- reszletes sorok csak korlatozott ideig.
  --   stu (megalloszintu kesesbecslesek): 3 ora (a vonal-oldal ez alapjan dolgozik)
  --   tu, vp (jarat-, jarmuszinu sorok):   48 ora
  --   raw payload (blob):                   6 ora utan torlodik (a metadata megmarad)
  --   raw sorok (DUPLICATE/ERROR):          7 nap
  -- --------------------------------------------------------------------------
  procedure purge_old_data is
  begin
    delete from kfg_rt_stop_time_update
    where observed_at < systimestamp - interval '3' hour;

    delete from kfg_rt_trip_update
    where observed_at < systimestamp - interval '48' hour;

    delete from kfg_rt_vehicle_position
    where observed_at < systimestamp - interval '48' hour;

    delete from kfg_rt_alert_entity ae
    where exists (select 1 from kfg_rt_alert a
                  where a.alert_row_id = ae.alert_row_id
                    and a.observed_at < systimestamp - interval '48' hour);

    delete from kfg_rt_alert
    where observed_at < systimestamp - interval '48' hour;

    update kfg_rt_raw
    set payload = null
    where payload is not null
      and fetched_at < systimestamp - interval '6' hour;

    delete from kfg_rt_raw
    where fetched_at < systimestamp - interval '7' day
      and parse_status in ('DUPLICATE','ERROR');
    commit;
  end purge_old_data;

  -- --------------------------------------------------------------------------
  -- Minden aggregacio ujraepitese (+ retencio)
  -- --------------------------------------------------------------------------
  procedure build_all is
  begin
    build_route_hourly;
    purge_old_data;
  end build_all;

end kfg_metrics;
/
