create or replace package body kfg_metrics as

  -- Auto-parallel tiltasa az osszes builderre: az ADB medium szolgaltatas
  -- auto-DOP-ja a nagy insert-selecteket slave-okra bontja, a slave-ok pedig
  -- sajat magukkal (is) testverzár-deadlockot (ORA-12860) csinalnak a 0,2
  -- ECPU-n. Session-szintu disable a hordozhato fix (hint melle is).
  procedure set_serial_session is
  begin
    execute immediate 'alter session disable parallel dml';
    execute immediate 'alter session disable parallel query';
  exception when others then null;
  end set_serial_session;

  -- --------------------------------------------------------------------------
  -- Kozos segitok az inkrementalis (orankenti) uzemmodhoz: a mai nap azon
  -- orai/slotjai, amelyeket ujra kell epiteni. A regi orak megfigyelesei
  -- valtozatlanok (a dep-delay obs es a legkorabbi STOPPED_AT-perc utolag nem
  -- modosul), igy eleg a jelenlegi + az elozo ora. p_hours = null: teljes nap.
  -- --------------------------------------------------------------------------
  function cut_ora(p_hours in number) return integer is
  begin
    if p_hours is null then
      return null;
    end if;
    return greatest(to_number(to_char(systimestamp at time zone 'Europe/Budapest', 'hh24')) - p_hours + 1, 0);
  end cut_ora;

  function cut_slot(p_hours in number) return date is
  begin
    if p_hours is null then
      return null;
    end if;
    -- a kfg_agg_headway.slot UTC-alapu (trunc(erkezett,'hh24')+...), ezert az
    -- also korlatot is UTC-ben szamoljuk
    return trunc(sys_extract_utc(systimestamp), 'hh24') - (p_hours - 1) / 24;
  end cut_slot;

  -- --------------------------------------------------------------------------
  -- Vonali pontosság óránként (töröl + újraépít; így hibás futás után
  -- biztonsággal újrafuttatható). p_hours: csak az utolsó p_hours óra.
  -- --------------------------------------------------------------------------
  procedure build_route_hourly(p_day in date default null, p_hours in number default null) is
    l_day date := coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));
    l_cut integer;
  begin
    set_serial_session;
    l_cut := case when p_day is not null then null else cut_ora(p_hours) end;
    delete from kfg_agg_route_hour
    where nap = l_day
      and (l_cut is null or ora >= l_cut);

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
          and trunc(cast(from_tz(tu.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) = d.nap
          -- 2026-10-19: az ora is budapesti (korabban a session-tz UTC-t adott,
          -- igy a tu_count 1-2 oraval elcsuszott a d.ora-hoz kepest)
          and to_number(to_char(from_tz(tu.observed_at, 'UTC') at time zone 'Europe/Budapest', 'hh24')) = d.ora),
      percentile_cont(0.5) within group (order by d.keses_mp),
      percentile_cont(0.9)  within group (order by d.keses_mp),
      avg(d.keses_mp),
      avg(case when d.keses_mp > 300 then 100 else 0 end)
    from kfg_vw_dep_delay_obs d
    where d.nap = l_day
      and (l_cut is null or d.ora >= l_cut)
      and d.route_id in (select route_id from kfg_chosen_route)
    group by d.route_id, d.nap, d.ora;
    commit;
  end build_route_hourly;

  -- --------------------------------------------------------------------------
  -- Megbizhatosagi pontszam: 100 - buntetesek
  --   - atlagos keses alapjan: min(avg_mp, 600)/600 * 50
  --   - >5 perc megfigyelesek aranya * 50
  -- (Reszletes indoklas: METHODOLOGY.md. A mutatot az adatok alapjan fogjuk
  --  hangolni - ez a v0 definicio.)
  -- --------------------------------------------------------------------------
  function reliability_score(p_route_id in varchar2, p_day in date,
                             p_hour in integer default null) return number is
    l_avg number;
    l_pct number;
  begin
    select avg(avg_dep_delay), avg(pct_dep_gt5)
    into l_avg, l_pct
    from kfg_agg_route_hour
    where route_id = p_route_id and nap = p_day
      and (p_hour is null or ora = p_hour);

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
  --   stu (megalloszintu kesesbecslesek): 26 ora (2026-10-19: 4 orarol 26-ra
  --     emelve - a 4 oras ablakkal a napi teljes ujraepitesek (build_route_hourly /
  --     build_stop_day / build_forecast) a nap vegen elveszitettek a kora reggeli
  --     orakat; a 26 ora fedezi a teljes budapesti napot minden orai futaskor)
  --   tu, vp (jarat-, jarmuszinu sorok):   48 ora
  --   raw payload (blob):                   3 ora utan torlodik (a metadata megmarad)
  --   raw sorok (DUPLICATE/ERROR):          7 nap
  -- Megjegyzes: a payload a legnagyobb igenyu resz (~1,5 GB / 6 ora), a parse
  -- percen belul megtortenik, igy 3 ora boven eleg hibakeresesre is.
  -- --------------------------------------------------------------------------
  -- --------------------------------------------------------------------------
  -- purge_raw_payload: a kfg_rt_raw.payload (BLOB) nullazasa - DUPLICATE sorokban
  -- azonnal, a tobbiben 3 ora utan. Kotegelt (200 sor / commit).
  -- 2026-12-06: kulon eljaras, mert a payload a legnagyobb igenyu resz
  -- (~250 MB/ora, foleg TRIP_UPDATES), es a SecureFile LOB-szegmens a
  -- felszabadult helyet nem adja vissza a tablespace-nek. 2026-11-07/08-an a
  -- KFG_BUILD_METRICS 20 oran at hibazott (ORA-01552), a purge_old_data a
  -- build_all vegen ki sem futott, a payload-ok felgyultek, es az OCI-n a
  -- szegmens ~9 GB-on ragadt (ORA-65114 az APEX-importnal). Ezert a build_all
  -- ezt elsokent, a builderektol fuggetlenul hivja.
  -- --------------------------------------------------------------------------
  procedure purge_raw_payload is
  begin
    loop
      update kfg_rt_raw
      set payload = null
      where payload is not null
        and (parse_status = 'DUPLICATE'
             or fetched_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '3' hour)
        and rownum <= 200;
      exit when sql%rowcount = 0;
      commit;
    end loop;
    commit;
  end purge_raw_payload;

  procedure purge_old_data is
    -- Nagy torlesek batch-elve (50e sor / tranzakcio): az egyben torles a
    -- kis undo-tarral rendelkezo kornyezetekben ORA-30036-ot dob (OCI ADB
    -- free -n esett el igy 2026-11-04). A batch-commits miatt a retencio
    -- nem atomi, de idempotens - a kovetkezo futas befejezi.
    procedure torol_batchokban(p_sql in varchar2) is
    begin
      loop
        execute immediate p_sql || ' and rownum <= 50000';
        exit when sql%rowcount = 0;
        commit;
      end loop;
    end;
  begin
    torol_batchokban(q'[delete from kfg_rt_stop_time_update
      where observed_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '26' hour]');

    torol_batchokban(q'[delete from kfg_rt_trip_update
      where observed_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour]');

    torol_batchokban(q'[delete from kfg_rt_vehicle_position
      where observed_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour]');

    delete from kfg_rt_alert_entity ae
    where exists (select 1 from kfg_rt_alert a
                  where a.alert_row_id = ae.alert_row_id
                    and a.observed_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour);
    commit;

    torol_batchokban(q'[delete from kfg_rt_alert
      where observed_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour]');

    purge_raw_payload;

    -- 2026-11-03 (MaxAPEX 12 GB limit-tullenes utan): a nyers sorok TELJES
    -- torlese. A payload mar 3 ora utan null (a fenti update), itt a metadata
    -- megy. 2026-11-04: 30 orarol 49 orara emelve - a TU/VP/ALERT child-sorok
    -- 48 orat elnek (FK a kfg_rt_raw-ra), a 30 oras szulo-torles ORA-02292-t
    -- dobott volna, ahogy a gyujtes 30 ora folott tart (a helyi tesztek is ezt
    -- mutattak). A metadata-sorok kicsik, a tarolas nem novekszik jelentosen.
    torol_batchokban(q'[delete from kfg_rt_raw
      where fetched_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '49' hour]');

    torol_batchokban(q'[delete from kfg_rt_raw
      where fetched_at < cast(sys_extract_utc(systimestamp) as timestamp) - interval '7' day
        and parse_status in ('DUPLICATE','ERROR')]');
    commit;
  end purge_old_data;

  -- --------------------------------------------------------------------------
  -- Suru vonali (4-6) kovetesi ido
  -- Esemeny: jarmu elso STOPPED_AT perce egy megalloban (iranyonkent).
  -- Headway: egymast koveto erkezesek idokulonbsege ugyanazon a megallon.
  -- --------------------------------------------------------------------------
  procedure build_headway(p_day in date default null, p_hours in number default null) is
    l_day date := coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));
    l_cut date;
  begin
    set_serial_session;
    l_cut := case when p_day is not null then null else cut_slot(p_hours) end;
    delete from kfg_agg_headway
    where nap = l_day
      and (l_cut is null or slot >= l_cut);

    insert into kfg_agg_headway (
      route_id, nap, slot, direction_id,
      headway_avg_s, headway_stddev_s, cv, extra_wait_s, events_count)
    with vp_filt as (
      select vehicle_id, route_id, direction_id, stop_id, observed_at
      from kfg_rt_vehicle_position
      where route_id in (select route_id from kfg_chosen_route)
        and current_status = 1
        and stop_id is not null
        and trunc(cast(from_tz(observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) = l_day
    ),
    elsofuttatas as (
      -- csak az elso STOPPED_AT perc egy (jarmu, megallo) parhoz
      select vehicle_id, route_id, direction_id, stop_id, observed_at,
             lag(stop_id) over (partition by vehicle_id, route_id, direction_id
                                order by observed_at) as elozo_stop
      from vp_filt
    ),
    esemenyek as (
      select vehicle_id, route_id, direction_id, stop_id, observed_at
      from elsofuttatas
      where elozo_stop is null or elozo_stop != stop_id
    ),
    erkezesek as (
      -- egy jarmu egy megalloban naponta egyszer szamit (a legkorabbi erkezes)
      select vehicle_id, route_id, direction_id, stop_id,
             min(observed_at) as erkezett
      from esemenyek
      group by vehicle_id, route_id, direction_id, stop_id
    ),
    headway_sorok as (
      select route_id, direction_id, stop_id, erkezett,
             extract(day    from d) * 86400 +
             extract(hour   from d) * 3600  +
             extract(minute from d) * 60    +
             extract(second from d)             as headway_s
      from (
        select route_id, direction_id, stop_id, erkezett,
               erkezett - lag(erkezett) over (partition by route_id, direction_id, stop_id
                                               order by erkezett) as d
        from erkezesek
      )
    )
    select route_id,
           trunc(cast(from_tz(erkezett, 'UTC') at time zone 'Europe/Budapest' as date)) as nap,
           trunc(erkezett, 'hh24') + floor(to_number(to_char(erkezett, 'mi')) / 15) / 96 as slot,
           coalesce(direction_id, -1) as direction_id,   -- a feedben null lehet; a peronspecifikus stop_id választja szét az irányokat
           round(avg(headway_s), 1),
           round(stddev(headway_s), 1),
           round(stddev(headway_s) / nullif(avg(headway_s), 0), 3),
           round(avg(headway_s) / 2 * power(stddev(headway_s) / nullif(avg(headway_s), 0), 2), 1),
           count(*)
    from headway_sorok
    where headway_s between 60 and 1800   -- 1-30 perc kozotti kovetes ertelmes
      and (l_cut is null or trunc(erkezett, 'hh24') + floor(to_number(to_char(erkezett, 'mi')) / 15) / 96 >= l_cut)
    group by route_id, coalesce(direction_id, -1), trunc(cast(from_tz(erkezett, 'UTC') at time zone 'Europe/Budapest' as date)),
             trunc(erkezett, 'hh24') + floor(to_number(to_char(erkezett, 'mi')) / 15) / 96;
    commit;
  end build_headway;

  -- --------------------------------------------------------------------------
  -- Tervezett jaratszam (vonal+ora) a statikus GTFS-bol: NAPONTA egyszer kell
  -- (teljes build / statikus menetrend-frissites utan). Kulon valt, mert a
  -- statikus osszevetes (~236e trip x ~700e stop_time sor) orankenti
  -- ujraszamolasa a build_missing_trips 20-40 perces futasanak fo oka volt a
  -- szabalyozott (0,2 ECPU) MaxAPEX kornyezetben.
  -- --------------------------------------------------------------------------
  procedure build_scheduled(p_day in date default null) is
    l_day date := coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));
  begin
    set_serial_session;
    delete from kfg_agg_scheduled where nap = l_day;

    insert into kfg_agg_scheduled (route_id, nap, ora, scheduled_trips)
    with tervezett as (
      select route_id, nap, ora, count(*) as scheduled_trips
      from (
        select t.route_id, n.nap,
               floor(min(st.departure_secs) / 3600) as ora
        from kfg_st_trip t
        join (select l_day as nap from dual) n
          on exists (select 1 from kfg_st_calendar_dates cd
                     where cd.service_id = t.service_id
                       and cd.date_str = to_char(n.nap, 'YYYYMMDD')
                       and cd.exception_type = 1)
        join kfg_st_stop_time st
          on st.trip_id = t.trip_id and st.stop_sequence = 1
        where t.route_id in (select route_id from kfg_chosen_route)
        group by t.trip_id, t.route_id, n.nap
      )
      group by route_id, nap, ora
    )
    select route_id, nap, ora, scheduled_trips from tervezett;
    commit;
  end build_scheduled;

  -- --------------------------------------------------------------------------
  -- Tervezett vs. megfigyelt jaratok (vonal+ora szinten).
  -- A tervezett oldal a kfg_agg_scheduled-bol jon (naponta epul), itt csak a
  -- megfigyelt RT oldalt aggregaljuk (a teljes napi ujraepites helyett
  -- p_hours-szal az utolso orakban).
  -- --------------------------------------------------------------------------
  procedure build_missing_trips(p_day in date default null, p_hours in number default null) is
    l_day date := coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));
    l_cut integer;
  begin
    set_serial_session;
    l_cut := case when p_day is not null then null else cut_ora(p_hours) end;
    delete from kfg_agg_missing
    where nap = l_day
      and (l_cut is null or ora >= l_cut);

    insert into kfg_agg_missing (
      route_id, nap, ora, scheduled_trips, observed_trips, missing_trips, obs_count)
    with megfigyelt as (
      select d.route_id, trunc(cast(from_tz(d.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) as nap,
             to_number(to_char(from_tz(d.observed_at, 'UTC') at time zone 'Europe/Budapest', 'hh24')) as ora,
             count(distinct d.trip_id) as megfigyelt_db,
             count(*) as sor_db
      from kfg_rt_trip_update d
      where d.route_id in (select route_id from kfg_chosen_route)
        and trunc(cast(from_tz(d.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) = l_day
      group by d.route_id, trunc(cast(from_tz(d.observed_at, 'UTC') at time zone 'Europe/Budapest' as date)),
               to_number(to_char(from_tz(d.observed_at, 'UTC') at time zone 'Europe/Budapest', 'hh24'))
    )
    select coalesce(t.route_id, m.route_id),
           l_day,
           coalesce(t.ora, m.ora),
           nvl(t.scheduled_trips, 0),
           nvl(m.megfigyelt_db, 0),
           case when nvl(t.scheduled_trips, 0) > nvl(m.megfigyelt_db, 0)
                then t.scheduled_trips - nvl(m.megfigyelt_db, 0)
                else 0 end,   -- a tobblet (pl. betetjarat) nem "hiany"
           nvl(m.sor_db, 0)
    from (select * from kfg_agg_scheduled where nap = l_day) t
    full outer join megfigyelt m
      on m.route_id = t.route_id and m.nap = t.nap and m.ora = t.ora
    where l_cut is null or coalesce(t.ora, m.ora) >= l_cut;
    commit;
  end build_missing_trips;

  -- --------------------------------------------------------------------------
  -- Megalloszantu napi kesesaggregatum
  -- --------------------------------------------------------------------------
  procedure build_stop_day(p_day in date default null) is
  begin
    set_serial_session;
    delete from kfg_agg_stop_day
    where nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));

    insert into kfg_agg_stop_day (
      route_id, nap, stop_id, obs_count,
      avg_keses_s, median_keses_s, p90_keses_s, pct_gt5)
    select d.route_id,
           d.nap,
           d.stop_id,
           count(*),
           round(avg(d.keses_mp), 1),
           percentile_cont(0.5) within group (order by d.keses_mp),
           percentile_cont(0.9) within group (order by d.keses_mp),
           round(avg(case when d.keses_mp > 300 then 100 else 0 end), 1)
    from kfg_vw_dep_delay_obs d
    where d.nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))
      and d.route_id in (select route_id from kfg_chosen_route)
    group by d.route_id, d.nap, d.stop_id;
    commit;
  end build_stop_day;

  -- --------------------------------------------------------------------------
  -- Napi vonali osszefoglalo (napok kozotti osszehasonlitashoz)
  -- --------------------------------------------------------------------------
  procedure build_route_day(p_day in date default null) is
  begin
    set_serial_session;
    delete from kfg_agg_route_day
    where nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));

    insert into kfg_agg_route_day (
      route_id, nap, obs_count, median_delay_s, p90_delay_s, pct_gt5, score)
    select a.route_id,
           a.nap,
           sum(a.obs_count),
           percentile_cont(0.5) within group (order by a.median_dep_delay),
           percentile_cont(0.9) within group (order by a.p90_dep_delay),
           round(avg(a.pct_dep_gt5), 1),
           kfg_metrics.reliability_score(a.route_id, a.nap)
    from kfg_agg_route_hour a
    where a.nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))
      and a.route_id in (select route_id from kfg_chosen_route)
    group by a.route_id, a.nap;
    commit;
  end build_route_day;

  -- --------------------------------------------------------------------------
  -- SAJAT KERDES: mennyire pontos a FUTAR kesesbecslese?
  -- Esemeny: jarmu elso STOPPED_AT perce egy megalloban (VP, FUTAR trip_id).
  -- Becsles: az adott trip+stop legfrissebb TU-becslese, amely az esemeny
  -- elott legalabb 5 perccel keszult (osinte elorejelzes).
  -- --------------------------------------------------------------------------
  procedure build_forecast(p_day in date default null, p_hours in number default null) is
    l_day date := coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));
    l_cut integer;
  begin
    set_serial_session;
    l_cut := case when p_day is not null then null else cut_ora(p_hours) end;
    delete from kfg_agg_forecast
    where nap = l_day
      and (l_cut is null or ora >= l_cut);

    insert into kfg_agg_forecast (
      route_id, nap, ora, med_abs_err_s, avg_abs_err_s, within_1min_pct, obs_count)
    with esemenyek as (
      select trip_id, stop_id, route_id, min(observed_at) as tenyleges
      from kfg_rt_vehicle_position
      where current_status = 1
        and stop_id is not null
        and trip_id is not null
        and route_id in (select route_id from kfg_chosen_route)
        and trunc(cast(from_tz(observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))
      group by trip_id, stop_id, route_id
    ),
    parok as (
      select e.route_id, e.tenyleges,
             (cast(e.tenyleges as date) - date '1970-01-01') * 86400 as tenyleges_epoch,
             (select max(s.departure_time) keep (dense_rank last order by s.observed_at)
                from kfg_rt_stop_time_update s
               where s.trip_id = e.trip_id
                 and s.stop_id = e.stop_id
                 and s.departure_time is not null
                 and s.observed_at <= e.tenyleges - interval '5' minute) as becsult_epoch
      from esemenyek e
    )
    select route_id,
           trunc(cast(from_tz(tenyleges, 'UTC') at time zone 'Europe/Budapest' as date)),
           to_number(to_char(from_tz(tenyleges, 'UTC') at time zone 'Europe/Budapest', 'hh24')),
           percentile_cont(0.5) within group (order by abs(tenyleges_epoch - becsult_epoch)),
           round(avg(abs(tenyleges_epoch - becsult_epoch)), 1),
           round(avg(case when abs(tenyleges_epoch - becsult_epoch) <= 60 then 100 else 0 end), 1),
           count(*)
    from parok
    where becsult_epoch is not null
      and abs(tenyleges_epoch - becsult_epoch) <= 1800   -- 30 percnél nagyobb eltolas mar hibas parositas
      and (l_cut is null or to_number(to_char(from_tz(tenyleges, 'UTC') at time zone 'Europe/Budapest', 'hh24')) >= l_cut)
    group by route_id, trunc(cast(from_tz(tenyleges, 'UTC') at time zone 'Europe/Budapest' as date)),
             to_number(to_char(from_tz(tenyleges, 'UTC') at time zone 'Europe/Budapest', 'hh24'));
    commit;
  end build_forecast;

  -- --------------------------------------------------------------------------
  -- RT trip -> statikus GTFS trip: route + direction + elso indulas
  -- (GTFS-bol masodpercben) = a feed trip_start_time-ja (+/- 90 mp).
  -- --------------------------------------------------------------------------
  procedure build_trip_map is
  begin
    set_serial_session;
    -- 1) kozvetlen azonosito-egyezes: a FUTAR trip_id gyakran megegyezik a
    --    statikus GTFS trip_id-vel (az elttero id-k extra/betet jaratok)
    insert into kfg_trip_map (rt_trip_id, route_id, static_trip_id, mapped_at)
    select x.trip_id, x.route_id, st.trip_id, systimestamp
    from (
      select distinct d.trip_id, d.route_id
      from kfg_rt_trip_update d
      where d.observed_at > cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour
    ) x
    join kfg_st_trip st on st.trip_id = x.trip_id
    where not exists (select 1 from kfg_trip_map m where m.rt_trip_id = x.trip_id);

    -- 2) az ismert, de nem parosithato id-k megjelolese (null static_trip_id),
    --    hogy ne probalgassuk ujra minden futaskor
    insert into kfg_trip_map (rt_trip_id, route_id, static_trip_id, mapped_at)
    select x.trip_id, x.route_id, null, systimestamp
    from (
      select distinct d.trip_id, d.route_id
      from kfg_rt_trip_update d
      where d.observed_at > cast(sys_extract_utc(systimestamp) as timestamp) - interval '48' hour
    ) x
    where not exists (select 1 from kfg_trip_map m where m.rt_trip_id = x.trip_id);
    commit;
  end build_trip_map;

  -- --------------------------------------------------------------------------
  -- Riasztasok: orankent osszevetjuk az 5 percnel nagyobb kesesek aranyat
  -- a vonal sajat napi atlagaval; ha orankent +20 ponttal rosszabb, riasztas.
  -- --------------------------------------------------------------------------
  procedure build_alerts(p_day in date default null) is
    -- uj riasztasok kulonbseg-alapu azonositasa (push-hoz): a rebuild elotti
    -- (route, ora) halmazt osszevetjuk az utanival
    type t_alert_set is table of integer index by varchar2(200);
    l_elott t_alert_set;
    l_utan  t_alert_set;
    l_kulcs varchar2(200);
  begin
    set_serial_session;
    for r in (select route_id || '-' || ora as k from kfg_alert_feed
              where nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))) loop
      l_elott(r.k) := 1;
    end loop;

    delete from kfg_alert_feed
    where nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)));

    insert into kfg_alert_feed (
      route_id, nap, ora, hourly_pct_gt5, daily_pct_gt5, created_at)
    select a.route_id, a.nap, a.ora,
           round(avg(a.pct_dep_gt5), 1),
           d.pct_gt5,
           cast(sys_extract_utc(systimestamp) as timestamp)
    from kfg_agg_route_hour a
    join kfg_agg_route_day d
      on d.route_id = a.route_id and d.nap = a.nap
    where a.nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))
      and a.route_id in (select route_id from kfg_chosen_route)
    group by a.route_id, a.nap, a.ora, d.pct_gt5
    having avg(a.pct_dep_gt5) > d.pct_gt5 + 20;

    -- push az ujonnan keletkezett riasztasokrol (hiba sosem allhatja le az epites)
    for r in (
      select af.route_id, sr.route_short_name, af.ora, af.hourly_pct_gt5, af.daily_pct_gt5
      from kfg_alert_feed af
      join kfg_st_route sr on sr.route_id = af.route_id
      where af.nap = coalesce(p_day, trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)))
    ) loop
      -- ugyanaz a kulcs, mint az l_elott-ben (route_id): a rovid nevvel minden
      -- ujraepiteskor ujnak latszott a regi riasztas is
      l_kulcs := r.route_id || '-' || r.ora;
      l_utan(l_kulcs) := 1;
      if not l_elott.exists(l_kulcs) then
        begin
          kfg_notify.send(
            p_title   => 'Késésfigyelő: riasztás',
            p_message => r.route_short_name || ' vonal, ' || r.ora || '. óra: >5 perc késés ' ||
                         round(r.hourly_pct_gt5) || '% (átlag ' || round(r.daily_pct_gt5) || '%)');
        exception when others then
          null;  -- az ertesites nem kritikus
        end;
      end if;
    end loop;
    commit;
  end build_alerts;

  -- --------------------------------------------------------------------------
  -- Elorejelzes a kovetkezo orara (v1 baseline): a vonal adott orajanak
  -- pontszama az elozo napok azonos orai alapjan; ha nincs elozmeny, a mai
  -- eddigi atlag. Az eredmeny a kesobbi visszamereshez marad.
  -- --------------------------------------------------------------------------
  procedure build_prediction is
    -- a kovetkezo ora 23 utan mar a kovetkezo nap 0. oraja
    l_most    date := cast(systimestamp at time zone 'Europe/Budapest' as date);
    l_kov     date := trunc(l_most, 'hh24') + 1/24;
    l_ma      date := trunc(l_kov);          -- az elorejelzett ora napja
    l_mai_nap date := trunc(l_most);         -- a mai eddigi atlag napja
    l_kov_ora integer := to_number(to_char(l_kov, 'hh24'));
  begin
    set_serial_session;

    delete from kfg_pred_next where pred_nap = l_ma and pred_ora = l_kov_ora;

    insert into kfg_pred_next (
      route_id, pred_nap, pred_ora, pred_score, days_used, computed_at)
    select r.route_id, l_ma, l_kov_ora,
           round(least(greatest(coalesce(
             -- az adott ora pontszama, nem a teljes napoke
             (select avg(kfg_metrics.reliability_score(a.route_id, a.nap, a.ora))
                from kfg_agg_route_hour a
               where a.route_id = r.route_id
                 and a.nap < l_ma
                 and a.ora = l_kov_ora),
             (select avg(kfg_metrics.reliability_score(a.route_id, a.nap))
                from kfg_agg_route_hour a
               where a.route_id = r.route_id
                 and a.nap = l_mai_nap)), 0), 100), 1),
           coalesce((select count(distinct a.nap)
                from kfg_agg_route_hour a
               where a.route_id = r.route_id
                 and a.nap < l_ma
                 and a.ora = l_kov_ora), 0),
           cast(sys_extract_utc(systimestamp) as timestamp)
    from kfg_chosen_route r
    where r.route_id is not null;
    commit;
  end build_prediction;

  -- --------------------------------------------------------------------------
  -- Minden aggregacio ujraepitese (+ retencio)
  -- --------------------------------------------------------------------------
  -- --------------------------------------------------------------------------
  -- Napi osszefoglalo: tegnap (vagy p_day) elemzese + ntfy push.
  -- --------------------------------------------------------------------------
  procedure build_digest(p_day in date default null) is
    l_day date := coalesce(p_day,
      trunc(cast(systimestamp at time zone 'Europe/Budapest' as date)) - 1);
    l_atlag number;
    l_legjobb_v varchar2(64); l_legjobb_p number;
    l_legrossz_v varchar2(64); l_legrossz_p number;
    l_hianyzo integer;
    l_riasztas integer;
    l_szoveg varchar2(4000);
  begin
    set_serial_session;
    select round(avg(median_delay_s)/60, 1)
      into l_atlag
      from kfg_agg_route_day
     where trunc(nap) = l_day
       and route_id in (select route_id from kfg_chosen_route);

    select r.route_short_name, round(d.median_delay_s/60, 1)
      into l_legjobb_v, l_legjobb_p
      from kfg_agg_route_day d join kfg_st_route r on r.route_id = d.route_id
     where trunc(d.nap) = l_day and d.route_id in (select route_id from kfg_chosen_route)
     order by d.score desc nulls last fetch first 1 rows only;

    select r.route_short_name, round(d.median_delay_s/60, 1)
      into l_legrossz_v, l_legrossz_p
      from kfg_agg_route_day d join kfg_st_route r on r.route_id = d.route_id
     where trunc(d.nap) = l_day and d.route_id in (select route_id from kfg_chosen_route)
     order by d.score asc nulls last fetch first 1 rows only;

    select coalesce(sum(missing_trips), 0) into l_hianyzo
      from kfg_agg_missing where trunc(nap) = l_day;

    select count(distinct alert_id) into l_riasztas
      from kfg_rt_alert
     where trunc(cast(from_tz(cast(observed_at as timestamp), 'UTC') at time zone 'Europe/Budapest' as date)) = l_day;

    l_szoveg := 'Tegnap (' || to_char(l_day, 'yyyy-mm-dd') || '): atlagos median keses '
             || l_atlag || ' perc. Legpontosabb: ' || l_legjobb_v || ' (' || l_legjobb_p
             || ' perc), legrosszabb: ' || l_legrossz_v || ' (' || l_legrossz_p
             || ' perc). Hianyzo jaratok: ' || l_hianyzo || ', riasztasok: ' || l_riasztas || '.';

    insert into kfg_daily_digest (nap, created_at, atlag_median_perc,
      legjobb_vonal, legjobb_perc, legrosszabb_vonal, legrosszabb_perc,
      hianyzo_jaratok, riasztasok, szoveg)
    values (l_day, cast(sys_extract_utc(systimestamp) as timestamp), l_atlag,
      l_legjobb_v, l_legjobb_p, l_legrossz_v, l_legrossz_p,
      l_hianyzo, l_riasztas, l_szoveg);
    commit;

    begin
      kfg_notify.send('Kesesfigyelo napi osszefoglalo', l_szoveg);
    exception when others then
      null; -- a push hiba nem viheti el a digestet
    end;
  exception
    when no_data_found then
      -- meg nincs meg a teljes nap (pl. a futas a nap kozben tortenik)
      null;
  end build_digest;

  procedure build_all(p_full in boolean default false) is
    l_dummy varchar2(100);
    -- Orankenti inkrementalis uzemmod: a nehez builderek csak az utolso 2 orat
    -- epitik ujra (a regi orak obs-ai valtozatlanok). Igy a futasido (es a redo/
    -- archivum-termesles) O(2 ora) marad az O(egesz nap) helyett - a reggeli
    -- csucsban a korabbi 20+ perces futas igy ~2-3 perc. A teljes napi pontossagot
    -- az ejszakai KFG_BUILD_FULL job (03:30 BP) adja vissza.
    l_hours number;
    l_hiba  varchar2(4000);
  begin
    set_serial_session;
    -- 2026-12-06: a payload-takaritas elore (lasd purge_raw_payload); ha itt
    -- hibazik, a vegen a purge_old_data ujra megprobalja
    begin
      purge_raw_payload;
    exception when others then
      rollback;
    end;
    -- atfedes-vedelem: ha az elozo orai futas meg tart, kihagyjuk
    begin
      select value into l_dummy from kfg_config where key = 'LOCK_BUILD' for update skip locked;
    exception when no_data_found then
      raise_application_error(-20011, 'build_all: LOCK_BUILD foglalt - az elozo futas meg tart, kihagyva');
    end;
    l_hours := case when p_full then null else 2 end;
    -- a tervezett-jaratszam (statikus GTFS) naponta egyszer epul; orankent
    -- csak akkor, ha meg nincs meg aznapi sor (friss telepites vedelme)
    if p_full then
      build_scheduled;
    else
      declare
        l_van number;
      begin
        select count(*) into l_van from kfg_agg_scheduled
        where nap = trunc(cast(systimestamp at time zone 'Europe/Budapest' as date));
        if l_van = 0 then
          build_scheduled;
        end if;
      end;
    end if;
    build_route_hourly(p_hours => l_hours);
    build_headway(p_hours => l_hours);
    build_trip_map;
    build_missing_trips(p_hours => l_hours);
    build_stop_day;
    build_route_day;
    build_forecast(p_hours => l_hours);
    build_alerts;
    -- 2026-10-19: a build_prediction eddig nem volt utemezve (a kfg_pred_next
    -- ures maradt, az Elemzes-oldal elorejelzese nem toltodott) - bekotve
    build_prediction;
    purge_old_data;
  exception
    when others then
      if sqlcode = -20011 then raise; end if; -- LOCK_BUILD foglalt: a futo build takarit
      -- 2026-12-06: builder-hiba eseten is fusson a retencio (kulonben a
      -- nyers adat felgyulik, lasd purge_raw_payload), utana a hiba tovabbmegy
      l_hiba := substr(dbms_utility.format_error_stack || dbms_utility.format_error_backtrace, 1, 3900);
      rollback;
      begin
        purge_old_data;
      exception when others then
        rollback;
      end;
      raise_application_error(-20010, 'build_all: ' || l_hiba);
  end build_all;

end kfg_metrics;
/
