-- ============================================================================
-- docker/demo_data.sql - SYNTHETIC DEMO DATA (not real BKK measurements!)
--
-- Purpose: lets a reviewer without a BKK API key see every page of app 103
-- populated. Normally the scheduler pipeline (KFG_FETCH_RT -> KFG_PARSE_RT ->
-- KFG_BUILD_METRICS) collects live GTFS-RT data and builds the aggregates;
-- in demo mode the jobs stay DISABLED and this script fills the same tables
-- with plausible, deterministic (fixed dbms_random seed) values instead.
--
-- What it loads (run as KFG; ./run.sh demo):
--   * reference data: kfg_st_route (13 chosen lines, real BKK route_id format),
--     kfg_st_stop (stop ids 'DM....', approximate Budapest coordinates),
--     kfg_chosen_route.route_id
--   * aggregates for the last 14 Budapest-local days incl. today up to the
--     current hour: kfg_agg_route_hour/_day/_stop_day/_headway/_missing/
--     _scheduled/_forecast, kfg_alert_feed, kfg_weather_hour, kfg_pred_next,
--     kfg_daily_digest
--   * a lightweight "healthy collector" trace for the last 48 hours:
--     kfg_rt_raw fetch log (no payload), sampled kfg_rt_vehicle_position /
--     kfg_rt_trip_update rows, kfg_rt_alert(+_entity), kfg_api_status probes
--
-- Idempotent: every run first deletes what an earlier run loaded (demo routes'
-- aggregate rows, kfg_rt_raw rows marked in error_msg, 'DM%' trip/stop/alert
-- ids, weather/digest rows of the demo window), then inserts again.
-- Safety: refuses to run if a real static GTFS feed has been loaded. Never
-- touches kfg_config. Ids never start with R-/T-/S-/SVC/CD-/A- (the test
-- suite's cleanup prefixes).
-- Note: the map's vehicle layer shows positions of the last 3 minutes only,
-- so live vehicles are visible right after loading; re-run to refresh.
-- ============================================================================
set define off
set serveroutput on size unlimited
set feedback off
whenever sqlerror exit sql.sqlcode

-- --------------------------------------------------------------------------
-- 0) Guard: demo data only into an installation without real GTFS data
-- --------------------------------------------------------------------------
declare
  l_n number;
begin
  select count(*) into l_n from kfg_gtfs_load;
  if l_n = 0 then
    select count(*) into l_n from kfg_st_trip where trip_id not like 'T-%';
  end if;
  if l_n > 0 then
    raise_application_error(-20001,
      'demo_data.sql: real GTFS data is present - refusing to load synthetic demo data.');
  end if;
end;
/

declare
  c_marker constant varchar2(60) := 'SYNTHETIC DEMO ROW (docker/demo_data.sql)';
  c_days   constant pls_integer  := 14;           -- today and the 13 days before
  c_route_ids constant varchar2(200) :=
    ',3010,3020,3046,3040,3060,3470,3510,0070,0085,1050,4700,4720,4790,';

  type t_route is record (
    id         varchar2(64),
    short      varchar2(16),
    long_name  varchar2(200),
    rtype      pls_integer,
    base_med   number,        -- typical off-peak median departure delay (s)
    base_obs   number,        -- peak-hour observation count
    base_trips number,        -- peak-hour distinct trips
    headway    number,        -- peak headway (s)
    h_from     pls_integer,   -- first service hour (Budapest)
    late       pls_integer,   -- 1 = service runs into hour 0
    night      pls_integer,   -- 1 = 24-hour service
    stops      varchar2(1000) -- comma separated stop ids in route order
  );
  type t_route_tab is table of t_route index by pls_integer;
  g_r t_route_tab;

  type t_num_map is table of number index by varchar2(40);
  g_rain     t_num_map;   -- 'day_offset:hour' -> precipitation mm
  g_incident t_num_map;   -- 'short:day_offset:hour' -> delay multiplier

  type t_inc is record (short varchar2(16), dofs pls_integer, h1 pls_integer, h2 pls_integer,
                        mult number, cause pls_integer, effect pls_integer,
                        header varchar2(400), descr varchar2(1000));
  type t_inc_tab is table of t_inc index by pls_integer;
  g_inc t_inc_tab;

  type t_stop_ids is table of varchar2(64) index by pls_integer;
  type t_coord is table of number index by pls_integer;

  l_now_bp  date;
  l_today   date;
  l_hnow    pls_integer;
  l_mnow    pls_integer;
  l_now_utc date;
  l_start_utc date;
  l_n       number;

  -- ------------------------------------------------------------------------
  -- helpers
  -- ------------------------------------------------------------------------
  function bp_to_utc(p_local date) return date is
  begin
    return cast(sys_extract_utc(from_tz(cast(p_local as timestamp), 'Europe/Budapest')) as date);
  exception when others then
    return null;   -- non-existent local time (DST switch): skipped by callers
  end bp_to_utc;

  function noise(p_sigma number) return number is
  begin
    return exp(greatest(least(dbms_random.normal, 2.5), -2.5) * p_sigma);
  end noise;

  function is_weekend(p_day date) return boolean is
  begin
    return to_char(p_day, 'DY', 'nls_date_language=english') in ('SAT', 'SUN');
  end is_weekend;

  -- demand / congestion profile (1 = rush hour 7-9 and 15-18)
  function peak(p_h pls_integer, p_day date) return number is
    v number;
  begin
    v := case
           when p_h in (7, 8, 15, 16, 17) then 1
           when p_h in (6, 9, 14, 18)     then 0.78
           when p_h between 10 and 13     then 0.62
           when p_h in (19, 20)           then 0.5
           when p_h in (5, 21)            then 0.38
           when p_h in (22, 23)           then 0.25
           when p_h = 0                   then 0.15
           else 0.08
         end;
    if is_weekend(p_day) then
      v := greatest(0.08, v * case when p_h < 10 then 0.55 else 0.8 end);
    end if;
    return v;
  end peak;

  function in_service(p_r t_route, p_h pls_integer) return boolean is
  begin
    return p_r.night = 1 or p_h >= p_r.h_from or (p_h = 0 and p_r.late = 1);
  end in_service;

  function rain(p_dofs pls_integer, p_h pls_integer) return number is
  begin
    if g_rain.exists(p_dofs || ':' || p_h) then
      return g_rain(p_dofs || ':' || p_h);
    end if;
    return 0;
  end rain;

  function incident(p_short varchar2, p_dofs pls_integer, p_h pls_integer) return number is
  begin
    if g_incident.exists(p_short || ':' || p_dofs || ':' || p_h) then
      return g_incident(p_short || ':' || p_dofs || ':' || p_h);
    end if;
    return 1;
  end incident;

  function pct_gt5(p_p90 number) return number is
  begin
    -- exponential-like tail calibrated on samples/kfg_agg_route_hour.csv
    if p_p90 is null or p_p90 <= 0 then
      return 0;
    end if;
    return round(100 * power(10, -1.2 * 300 / p_p90), 2);
  end pct_gt5;

  procedure add_route(p_id varchar2, p_short varchar2, p_long varchar2, p_type pls_integer,
                      p_med number, p_obs number, p_trips number, p_headway number,
                      p_h_from pls_integer, p_late pls_integer, p_night pls_integer,
                      p_stops varchar2) is
    i pls_integer := g_r.count + 1;
  begin
    g_r(i).id := p_id;          g_r(i).short := p_short;     g_r(i).long_name := p_long;
    g_r(i).rtype := p_type;     g_r(i).base_med := p_med;    g_r(i).base_obs := p_obs;
    g_r(i).base_trips := p_trips; g_r(i).headway := p_headway;
    g_r(i).h_from := p_h_from;  g_r(i).late := p_late;       g_r(i).night := p_night;
    g_r(i).stops := p_stops;
  end add_route;

  procedure add_stop(p_id varchar2, p_name varchar2, p_lat number, p_lon number) is
  begin
    update kfg_st_stop set stop_name = p_name, stop_lat = p_lat, stop_lon = p_lon
     where stop_id = p_id;
    if sql%rowcount = 0 then
      insert into kfg_st_stop (stop_id, stop_name, stop_lat, stop_lon)
      values (p_id, p_name, p_lat, p_lon);
    end if;
  end add_stop;

  procedure add_incident(p_short varchar2, p_dofs pls_integer, p_h1 pls_integer, p_h2 pls_integer,
                         p_mult number, p_cause pls_integer, p_effect pls_integer,
                         p_header varchar2, p_descr varchar2) is
    i pls_integer := g_inc.count + 1;
  begin
    g_inc(i).short := p_short; g_inc(i).dofs := p_dofs; g_inc(i).h1 := p_h1; g_inc(i).h2 := p_h2;
    g_inc(i).mult := p_mult;   g_inc(i).cause := p_cause; g_inc(i).effect := p_effect;
    g_inc(i).header := p_header; g_inc(i).descr := p_descr;
    for h in p_h1 .. p_h2 loop
      g_incident(p_short || ':' || p_dofs || ':' || h) := p_mult;
    end loop;
  end add_incident;

  function split_stops(p_list varchar2) return t_stop_ids is
    l t_stop_ids;
    i pls_integer := 1;
  begin
    loop
      exit when regexp_substr(p_list, '[^,]+', 1, i) is null;
      l(i) := regexp_substr(p_list, '[^,]+', 1, i);
      i := i + 1;
    end loop;
    return l;
  end split_stops;

  -- ------------------------------------------------------------------------
  -- 1) cleanup of an earlier demo load
  -- ------------------------------------------------------------------------
  procedure cleanup is
  begin
    delete from kfg_rt_alert_entity
     where raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
    delete from kfg_rt_alert
     where raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
    delete from kfg_rt_vehicle_position
     where raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
    delete from kfg_rt_trip_update
     where raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
    delete from kfg_rt_stop_time_update
     where raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
    delete from kfg_trip_map where rt_trip_id like 'DM%';
    delete from kfg_rt_raw where error_msg = c_marker;

    delete from kfg_agg_route_hour where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_route_day  where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_stop_day   where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_headway    where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_missing    where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_scheduled  where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_agg_forecast   where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_alert_feed     where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_pred_next      where instr(c_route_ids, ',' || route_id || ',') > 0;
    delete from kfg_weather_hour   where nap >= l_today - (c_days - 1) and nap <= l_today + 1;
    delete from kfg_daily_digest   where nap >= l_today - (c_days - 1) and nap <= l_today;
    delete from kfg_api_status     where note = c_marker;
  end cleanup;

  -- ------------------------------------------------------------------------
  -- 2) reference data
  -- ------------------------------------------------------------------------
  procedure load_reference is
    l_id varchar2(64); l_short varchar2(16); l_long varchar2(200); l_type pls_integer;
  begin
    -- tram 1
    add_stop('DM0101', 'Bécsi út / Vörösvári út',          47.5546, 19.0329);
    add_stop('DM0102', 'Szentlélek tér',                   47.5405, 19.0459);
    add_stop('DM0103', 'Népfürdő utca / Árpád híd',        47.5363, 19.0632);
    add_stop('DM0104', 'Göncz Árpád városközpont',         47.5309, 19.0700);
    add_stop('DM0105', 'Lehel utca / Róbert Károly körút', 47.5285, 19.0783);
    add_stop('DM0106', 'Kacsóh Pongrác út',                47.5195, 19.0960);
    add_stop('DM0107', 'Puskás Ferenc Stadion',            47.5016, 19.1007);
    add_stop('DM0108', 'Népliget',                         47.4767, 19.0957);
    add_stop('DM0109', 'Közvágóhíd',                       47.4720, 19.0750);
    add_stop('DM0111', 'Infopark',                         47.4700, 19.0600);
    add_stop('DM0110', 'Kelenföld vasútállomás',           47.4644, 19.0204);
    -- tram 2
    add_stop('DM0201', 'Jászai Mari tér',                  47.5133, 19.0476);
    add_stop('DM0202', 'Kossuth Lajos tér',                47.5070, 19.0451);
    add_stop('DM0203', 'Széchenyi István tér',             47.4996, 19.0474);
    add_stop('DM0204', 'Vigadó tér',                       47.4960, 19.0490);
    add_stop('DM0205', 'Március 15. tér',                  47.4914, 19.0525);
    add_stop('DM0206', 'Fővám tér',                        47.4868, 19.0580);
    add_stop('DM0207', 'Zsil utca',                        47.4836, 19.0612);
    add_stop('DM0208', 'Boráros tér H',                    47.4810, 19.0660);
    add_stop('DM0209', 'Müpa – Nemzeti Színház',           47.4690, 19.0700);
    add_stop('DM0210', 'Közvágóhíd H',                     47.4722, 19.0762);
    -- trams 4 and 6 (shared Grand Boulevard track)
    add_stop('DM0401', 'Széll Kálmán tér',                 47.5075, 19.0254);
    add_stop('DM0402', 'Mechwart liget',                   47.5110, 19.0300);
    add_stop('DM0403', 'Margit híd, budai hídfő',          47.5103, 19.0367);
    add_stop('DM0404', 'Margitsziget / Margit híd',        47.5127, 19.0450);
    add_stop('DM0405', 'Jászai Mari tér (Nagykörút)',      47.5133, 19.0510);
    add_stop('DM0406', 'Nyugati pályaudvar',               47.5100, 19.0570);
    add_stop('DM0407', 'Oktogon',                          47.5052, 19.0640);
    add_stop('DM0408', 'Király utca / Erzsébet körút',     47.5009, 19.0690);
    add_stop('DM0409', 'Wesselényi utca / Erzsébet körút', 47.4985, 19.0700);
    add_stop('DM0410', 'Blaha Lujza tér',                  47.4967, 19.0705);
    add_stop('DM0411', 'Rákóczi tér',                      47.4932, 19.0740);
    add_stop('DM0412', 'Harminckettesek tere',             47.4890, 19.0745);
    add_stop('DM0413', 'Corvin-negyed',                    47.4860, 19.0730);
    add_stop('DM0414', 'Mester utca / Ferenc körút',       47.4835, 19.0710);
    add_stop('DM0415', 'Boráros tér',                      47.4810, 19.0680);
    add_stop('DM0416', 'Petőfi híd, budai hídfő',          47.4780, 19.0580);
    add_stop('DM0417', 'Budafoki út / Karinthy Frigyes út',47.4755, 19.0525);
    add_stop('DM0418', 'Móricz Zsigmond körtér',           47.4774, 19.0466);
    add_stop('DM0419', 'Újbuda-központ',                   47.4720, 19.0470);
    -- tram 47
    add_stop('DM4701', 'Deák Ferenc tér',                  47.4977, 19.0548);
    add_stop('DM4702', 'Astoria',                          47.4935, 19.0600);
    add_stop('DM4703', 'Kálvin tér',                       47.4893, 19.0617);
    add_stop('DM4704', 'Fővám tér (Vámház körút)',         47.4868, 19.0590);
    add_stop('DM4705', 'Szent Gellért tér',                47.4840, 19.0530);
    add_stop('DM4706', 'Móricz Zsigmond körtér (Fehérvári út)', 47.4770, 19.0470);
    add_stop('DM4707', 'Kosztolányi Dezső tér',            47.4720, 19.0430);
    add_stop('DM4708', 'Fehérvári út / Andor utca',        47.4610, 19.0390);
    add_stop('DM4709', 'Albertfalva kitérő',               47.4440, 19.0400);
    add_stop('DM4710', 'Budafok, Városház tér',            47.4300, 19.0370);
    -- tram 51
    add_stop('DM5101', 'Közvágóhíd (Soroksári út)',        47.4720, 19.0770);
    add_stop('DM5102', 'Kén utca',                         47.4610, 19.0890);
    add_stop('DM5103', 'Határ út',                         47.4545, 19.0990);
    add_stop('DM5104', 'Pesterzsébet, Pacsirtatelep',      47.4420, 19.1050);
    add_stop('DM5105', 'Pesterzsébet, Városközpont',       47.4335, 19.1110);
    add_stop('DM5106', 'Pesterzsébet, Baross utca',        47.4290, 19.1160);
    add_stop('DM5107', 'Pesterzsébet, Ady Endre utca',     47.4250, 19.1190);
    -- bus 7
    add_stop('DM0701', 'Bosnyák tér',                      47.5180, 19.1150);
    add_stop('DM0702', 'Kerepesi út / Hungária körút',     47.5050, 19.1050);
    add_stop('DM0703', 'Keleti pályaudvar (Rákóczi út)',   47.5000, 19.0838);
    add_stop('DM0704', 'Blaha Lujza tér (Rákóczi út)',     47.4960, 19.0710);
    add_stop('DM0705', 'Astoria (Rákóczi út)',             47.4930, 19.0595);
    add_stop('DM0706', 'Ferenciek tere',                   47.4928, 19.0558);
    add_stop('DM0707', 'Szent Gellért tér (busz)',         47.4838, 19.0525);
    add_stop('DM0708', 'Móricz Zsigmond körtér (busz)',    47.4776, 19.0462);
    add_stop('DM0709', 'Etele út / Fehérvári út',          47.4650, 19.0350);
    add_stop('DM0710', 'Albertfalva vasútállomás',         47.4460, 19.0430);
    -- bus 8E
    add_stop('DM0801', 'Keleti pályaudvar (Baross tér)',   47.5003, 19.0833);
    add_stop('DM0802', 'Blaha Lujza tér (8E)',             47.4962, 19.0712);
    add_stop('DM0803', 'Astoria (8E)',                     47.4932, 19.0598);
    add_stop('DM0804', 'Ferenciek tere (8E)',              47.4926, 19.0555);
    add_stop('DM0805', 'Döbrentei tér',                    47.4905, 19.0460);
    add_stop('DM0806', 'Hegyalja út / Budaörsi út',        47.4850, 19.0300);
    add_stop('DM0807', 'Sasadi út',                        47.4790, 19.0170);
    add_stop('DM0808', 'Kelenföld vasútállomás (busz)',    47.4644, 19.0200);
    -- bus 105
    add_stop('DM1051', 'Gyöngyösi utca',                   47.5410, 19.0710);
    add_stop('DM1052', 'Lehel tér',                        47.5180, 19.0615);
    add_stop('DM1053', 'Nyugati pályaudvar (Bajcsy-Zsilinszky út)', 47.5105, 19.0575);
    add_stop('DM1054', 'Arany János utca',                 47.5028, 19.0527);
    add_stop('DM1055', 'Deák Ferenc tér (busz)',           47.4975, 19.0540);
    add_stop('DM1056', 'Clark Ádám tér',                   47.4985, 19.0400);
    add_stop('DM1057', 'Krisztina tér',                    47.4963, 19.0290);
    add_stop('DM1058', 'Apor Vilmos tér',                  47.4950, 19.0170);
    -- trolleybus 70
    add_stop('DM7001', 'Kossuth Lajos tér (troli)',        47.5072, 19.0460);
    add_stop('DM7002', 'Nyugati pályaudvar (troli)',       47.5098, 19.0568);
    add_stop('DM7003', 'Podmaniczky utca / Szondi utca',   47.5110, 19.0640);
    add_stop('DM7004', 'Bajza utca',                       47.5130, 19.0745);
    add_stop('DM7005', 'Hősök tere',                       47.5150, 19.0778);
    add_stop('DM7006', 'Erzsébet királyné útja',           47.5220, 19.0950);
    -- trolleybus 72
    add_stop('DM7201', 'Arany János utca (troli)',         47.5030, 19.0530);
    add_stop('DM7202', 'Nyugati pályaudvar (72)',          47.5096, 19.0565);
    add_stop('DM7203', 'Szondi utca',                      47.5085, 19.0650);
    add_stop('DM7204', 'Városligeti fasor',                47.5070, 19.0750);
    add_stop('DM7205', 'Dózsa György út (72)',             47.5100, 19.0850);
    add_stop('DM7206', 'Zugló vasútállomás',               47.5100, 19.0990);
    -- trolleybus 79
    add_stop('DM7901', 'Keleti pályaudvar (troli)',        47.5005, 19.0845);
    add_stop('DM7902', 'Garay tér',                        47.5040, 19.0820);
    add_stop('DM7903', 'Dózsa György út (79)',             47.5100, 19.0855);
    add_stop('DM7904', 'Szabó József utca',                47.5155, 19.0890);
    add_stop('DM7905', 'Kárpát utca',                      47.5250, 19.0690);

    --        route_id short  long name                                              type med  obs    trips hw   from late night stops
    add_route('3010', '1',   'Bécsi út / Vörösvári út – Kelenföld vasútállomás',    0,  30, 14000,  60, 300, 4, 1, 0,
              'DM0101,DM0102,DM0103,DM0104,DM0105,DM0106,DM0107,DM0108,DM0109,DM0111,DM0110');
    add_route('3020', '2',   'Jászai Mari tér – Közvágóhíd',                         0,  42,  4000,  25, 480, 4, 1, 0,
              'DM0201,DM0202,DM0203,DM0204,DM0205,DM0206,DM0207,DM0208,DM0209,DM0210');
    add_route('3046', '4-6', 'Széll Kálmán tér – Újbuda-központ / Móricz Zsigmond körtér', 0, 35, 22000, 150, 180, 0, 1, 1,
              'DM0401,DM0402,DM0403,DM0404,DM0405,DM0406,DM0407,DM0408,DM0409,DM0410,DM0411,DM0412,DM0413,DM0414,DM0415,DM0416,DM0417,DM0418,DM0419');
    add_route('3040', '4',   'Széll Kálmán tér – Újbuda-központ',                    0,  40,  1500,  15, 600, 5, 0, 0,
              'DM0401,DM0402,DM0403,DM0404,DM0405,DM0406,DM0407,DM0408,DM0409,DM0410,DM0411,DM0412,DM0413,DM0414,DM0415,DM0416,DM0417,DM0419');
    add_route('3060', '6',   'Széll Kálmán tér – Móricz Zsigmond körtér',            0,  38,  3000,  30, 360, 0, 1, 1,
              'DM0401,DM0402,DM0403,DM0404,DM0405,DM0406,DM0407,DM0408,DM0409,DM0410,DM0411,DM0412,DM0413,DM0414,DM0415,DM0416,DM0417,DM0418');
    add_route('3470', '47',  'Deák Ferenc tér – Budafok, Városház tér',              0,  48,  6000,  40, 360, 4, 1, 0,
              'DM4701,DM4702,DM4703,DM4704,DM4705,DM4706,DM4707,DM4708,DM4709,DM4710');
    add_route('3510', '51',  'Közvágóhíd – Pesterzsébet, Ady Endre utca',            0,  45,  1500,  15, 600, 4, 1, 0,
              'DM5101,DM5102,DM5103,DM5104,DM5105,DM5106,DM5107');
    add_route('0070', '7',   'Bosnyák tér – Albertfalva vasútállomás',               3,  65, 18000,  55, 240, 4, 1, 0,
              'DM0701,DM0702,DM0703,DM0704,DM0705,DM0706,DM0707,DM0708,DM0709,DM0710');
    add_route('0085', '8E',  'Keleti pályaudvar – Kelenföld vasútállomás',           3,  50,  9000,  30, 360, 5, 1, 0,
              'DM0801,DM0802,DM0803,DM0804,DM0805,DM0806,DM0807,DM0808');
    add_route('1050', '105', 'Gyöngyösi utca – Apor Vilmos tér',                     3,  55,  6000,  30, 480, 4, 1, 0,
              'DM1051,DM1052,DM1053,DM1054,DM1055,DM1056,DM1057,DM1058');
    add_route('4700', '70',  'Kossuth Lajos tér – Erzsébet királyné útja',           11, 45,  3500,  20, 600, 5, 1, 0,
              'DM7001,DM7002,DM7003,DM7004,DM7005,DM7006');
    add_route('4720', '72',  'Arany János utca – Zugló vasútállomás',                11, 38,  6000,  25, 480, 5, 1, 0,
              'DM7201,DM7202,DM7203,DM7204,DM7205,DM7206');
    add_route('4790', '79',  'Keleti pályaudvar – Kárpát utca',                      11, 45,  2500,  15, 720, 5, 1, 0,
              'DM7901,DM7902,DM7903,DM7904,DM7905');

    for i in 1 .. g_r.count loop
      l_id := g_r(i).id; l_short := g_r(i).short; l_long := g_r(i).long_name; l_type := g_r(i).rtype;
      update kfg_st_route
         set agency_id = 'BKK', route_short_name = l_short, route_long_name = l_long, route_type = l_type
       where route_id = l_id;
      if sql%rowcount = 0 then
        insert into kfg_st_route (route_id, agency_id, route_short_name, route_long_name, route_type)
        values (l_id, 'BKK', l_short, l_long, l_type);
      end if;
      update kfg_chosen_route set route_id = l_id where route_short_name = l_short;
      if sql%rowcount = 0 then
        insert into kfg_chosen_route (route_short_name, route_id, note) values (l_short, l_id, 'demo');
      end if;
    end loop;
  end load_reference;

  -- ------------------------------------------------------------------------
  -- 3) weather + incidents (drive the delay model)
  -- ------------------------------------------------------------------------
  procedure load_weather is
    l_day   date;
    l_base  number;
    l_start pls_integer;
    l_len   pls_integer;
    l_int   number;
    l_p     number;
    l_tc    number;
  begin
    -- fixed episodes so that all three precipitation classes always occur
    for h in 6 .. 12 loop g_rain('-6:' || h) := round(1.1 + dbms_random.value * 1.6, 1); end loop;
    for h in 17 .. 21 loop g_rain('-2:' || h) := round(0.2 + dbms_random.value * 0.6, 1); end loop;
    for h in 5 .. 10 loop g_rain('-10:' || h) := round(0.1 + dbms_random.value * 0.5, 1); end loop;
    for h in 14 .. 16 loop g_rain('-4:' || h) := round(1.0 + dbms_random.value * 1.2, 1); end loop;
    -- plus a few random showers
    for d in -(c_days - 1) .. 0 loop
      if dbms_random.value < 0.25 then
        l_start := trunc(dbms_random.value(0, 20));
        l_len   := trunc(dbms_random.value(1, 4));
        l_int   := dbms_random.value(0.1, 1.5);
        for h in l_start .. least(l_start + l_len, 23) loop
          if not g_rain.exists(d || ':' || h) then
            g_rain(d || ':' || h) := round(l_int * noise(0.3), 1);
          end if;
        end loop;
      end if;
    end loop;

    for d in -(c_days - 1) .. 0 loop
      l_day  := l_today + d;
      l_base := dbms_random.value(-1, 5);           -- early-December Budapest
      for h in 0 .. 23 loop
        l_p  := rain(d, h);
        l_tc := round(l_base + 3.2 * cos((h - 14) / 24 * 2 * 3.14159265) - 0.8 * least(l_p, 2)
                      + dbms_random.normal * 0.4, 1);
        insert into kfg_weather_hour (nap, ora, precip_mm, temp_c)
        values (l_day, h, l_p, l_tc);
      end loop;
    end loop;
  end load_weather;

  procedure define_incidents is
  begin
    add_incident('7',   -9,  6, 20, 2.6, 10, 4, 'Terelés a Rákóczi úton',
                 'Útfelújítás miatt a 7-es busz terelt útvonalon közlekedik, késések várhatók.');
    add_incident('8E', -12, 16, 18, 2.6,  6, 3, 'Baleset a Hegyalja úton',
                 'Közlekedési baleset miatt a 8E busz jelentős késéssel közlekedik.');
    add_incident('79',  -7,  6, 10, 2.4,  3, 2, 'Felsővezeték-hiba',
                 'Felsővezeték-hiba miatt a 79-es trolibusz ritkábban közlekedik.');
    add_incident('105', -5, 13, 19, 2.7,  5, 4, 'Demonstráció a Belvárosban',
                 'Rendezvény miatt a 105-ös busz terelve közlekedik.');
    add_incident('4-6', -3, 17, 19, 2.0,  3, 3, 'Járműhiba a Nagykörúton',
                 'Járműhiba miatt a 4-es és 6-os villamos torlódva közlekedik.');
    add_incident('2',   -1, 15, 18, 2.5,  9, 6, 'Pályakarbantartás a pesti alsó rakparton',
                 'Pályakarbantartás miatt a 2-es villamos módosított menetrend szerint közlekedik.');
    add_incident('47',  -1,  7,  9, 2.2,  3, 3, 'Váltóhiba a Fehérvári úton',
                 'Váltóhiba miatt a 47-es villamos késésekkel közlekedik.');
    add_incident('7',    0,  7,  9, 2.3,  6, 3, 'Torlódás a Rákóczi úton',
                 'Baleset miatt a 7-es busz késésekkel közlekedik.');
  end define_incidents;

  -- ------------------------------------------------------------------------
  -- 4) hourly aggregates (route_hour, missing, scheduled, forecast)
  -- ------------------------------------------------------------------------
  procedure load_hourly is
    l_day  date;
    l_pk   number;  l_lvl number;  l_dm number;  l_inc number;
    l_obs  number;  l_tu number;   l_med number; l_p90 number; l_avg number;
    l_miss number;  l_frac number; l_fe number;
    l_pct  number;  l_mobs number; l_fobs number;
  begin
    for i in 1 .. g_r.count loop
      for d in -(c_days - 1) .. 0 loop
        l_day := l_today + d;
        l_lvl := noise(0.12);                      -- day-to-day level of the line
        for h in 0 .. 23 loop
          exit when d = 0 and h > l_hnow;
          continue when not in_service(g_r(i), h);
          l_pk   := peak(h, l_day);
          l_inc  := incident(g_r(i).short, d, h);
          l_frac := case when d = 0 and h = l_hnow then (l_mnow + 1) / 60 else 1 end;
          l_obs  := greatest(round(g_r(i).base_obs * l_pk * noise(0.08) * l_frac), 5);
          l_tu   := greatest(round(g_r(i).base_trips * (0.25 + 0.75 * l_pk) * noise(0.06)
                                   * (0.4 + 0.6 * l_frac)), 1);
          l_dm   := (0.65 + 1.2 * l_pk) * l_lvl * l_inc * (1 + 0.12 * least(rain(d, h), 3)) * noise(0.15);
          l_med  := round(g_r(i).base_med * l_dm);
          l_p90  := round(l_med * (3.0 + 0.6 * dbms_random.value) + 20);
          l_avg  := round(l_med * (1.35 + 0.15 * dbms_random.value) + 5, 2);
          l_pct  := pct_gt5(l_p90);

          insert into kfg_agg_route_hour (route_id, nap, ora, obs_count, tu_count,
                                          median_dep_delay, p90_dep_delay, avg_dep_delay, pct_dep_gt5)
          values (g_r(i).id, l_day, h, l_obs, l_tu, l_med, l_p90, l_avg, l_pct);

          -- planned vs. observed trips (count comparison, METHODOLOGY 1.1)
          l_miss := case when dbms_random.value < 0.8 then 0 else trunc(dbms_random.value(1, 3)) end
                    + case when l_inc > 1 then trunc(dbms_random.value(1, 5)) else 0 end;
          l_mobs := round(l_tu * 34 * noise(0.08) * l_frac);
          insert into kfg_agg_scheduled (route_id, nap, ora, scheduled_trips)
          values (g_r(i).id, l_day, h, l_tu + l_miss);
          insert into kfg_agg_missing (route_id, nap, ora, scheduled_trips, observed_trips,
                                       missing_trips, obs_count)
          values (g_r(i).id, l_day, h, l_tu + l_miss, l_tu, l_miss, l_mobs);

          -- FUTÁR forecast accuracy
          l_fe := greatest(round((24 + 22 * l_pk) * (1 + 0.4 * (l_inc - 1)) * noise(0.15), 1), 8);
          l_fobs := greatest(round(l_tu * 3 * noise(0.1) * l_frac), 1);
          insert into kfg_agg_forecast (route_id, nap, ora, med_abs_err_s, avg_abs_err_s,
                                        within_1min_pct, obs_count)
          values (g_r(i).id, l_day, h, l_fe, round(l_fe * (1.15 + 0.1 * dbms_random.value), 1),
                  round(least(greatest(97 - l_fe * 0.55 + dbms_random.normal * 3, 25), 99), 1),
                  l_fobs);
        end loop;
      end loop;
    end loop;
  end load_hourly;

  -- ------------------------------------------------------------------------
  -- 5) headway (15-minute slots; slot is UTC like kfg_metrics.build_headway)
  -- ------------------------------------------------------------------------
  procedure load_headway is
    l_day  date;
    l_slot date;
    l_pk   number; l_inc number; l_h number; l_cv number; l_ev number;
    l_n    pls_integer;
  begin
    for i in 1 .. g_r.count loop
      l_n := split_stops(g_r(i).stops).count;
      for d in -(c_days - 1) .. 0 loop
        l_day := l_today + d;
        for h in 0 .. 23 loop
          exit when d = 0 and h > l_hnow;
          continue when not in_service(g_r(i), h);
          l_pk  := peak(h, l_day);
          l_inc := incident(g_r(i).short, d, h);
          for q in 0 .. 3 loop
            exit when d = 0 and h = l_hnow and q * 15 > l_mnow;
            l_slot := bp_to_utc(l_day + h / 24 + q / 96);
            continue when l_slot is null;
            l_h  := g_r(i).headway * (1.7 - 0.7 * l_pk) * case when l_pk < 0.2 then 2.2 else 1 end
                    * (1 + 0.1 * (l_inc - 1)) * noise(0.1);
            l_h  := least(greatest(l_h, 90), 1700);
            l_cv := least(greatest(0.28 + 0.32 * l_pk + 0.15 * (l_inc - 1) + dbms_random.normal * 0.08, 0.06), 1.4);
            l_ev := greatest(round(l_n * 2 * 900 / l_h * 0.5 * noise(0.2)), 1);
            insert into kfg_agg_headway (route_id, nap, slot, direction_id, headway_avg_s,
                                         headway_stddev_s, cv, extra_wait_s, events_count)
            values (g_r(i).id, l_day, l_slot, -1, round(l_h, 1), round(l_h * l_cv, 1),
                    round(l_cv, 3), round(l_h / 2 * l_cv * l_cv, 1), l_ev);
          end loop;
        end loop;
      end loop;
    end loop;
  end load_headway;

  -- ------------------------------------------------------------------------
  -- 6) day-level aggregates derived from the hourly rows (same SQL semantics
  --    as kfg_metrics.build_route_day / build_alerts)
  -- ------------------------------------------------------------------------
  procedure load_daily is
    l_stops t_stop_ids;
    l_f   number; l_med number; l_p90 number;
    l_sobs number; l_spct number; l_sid varchar2(64); l_rid varchar2(64);
  begin
    insert into kfg_agg_route_day (route_id, nap, obs_count, median_delay_s, p90_delay_s, pct_gt5, score)
    select a.route_id, a.nap, sum(a.obs_count),
           percentile_cont(0.5) within group (order by a.median_dep_delay),
           percentile_cont(0.9) within group (order by a.p90_dep_delay),
           round(avg(a.pct_dep_gt5), 1),
           kfg_metrics.reliability_score(a.route_id, a.nap)
    from kfg_agg_route_hour a
    where instr(c_route_ids, ',' || a.route_id || ',') > 0
    group by a.route_id, a.nap;

    insert into kfg_alert_feed (route_id, nap, ora, hourly_pct_gt5, daily_pct_gt5, created_at)
    select a.route_id, a.nap, a.ora, round(avg(a.pct_dep_gt5), 1), d.pct_gt5,
           -- local midnight always exists (DST-safe); +ora+1 h 7 min = after the hourly build
           cast(cast(sys_extract_utc(from_tz(cast(a.nap as timestamp), 'Europe/Budapest')) as date)
                + (a.ora + 1) / 24 + 7 / 1440 as timestamp)
    from kfg_agg_route_hour a
    join kfg_agg_route_day d on d.route_id = a.route_id and d.nap = a.nap
    where instr(c_route_ids, ',' || a.route_id || ',') > 0
    group by a.route_id, a.nap, a.ora, d.pct_gt5
    having avg(a.pct_dep_gt5) > d.pct_gt5 + 20;

    -- stop level: delay builds up along the line
    for i in 1 .. g_r.count loop
      l_stops := split_stops(g_r(i).stops);
      for d in (select nap, sum(obs_count) as obs, avg(median_dep_delay) as med
                  from kfg_agg_route_hour
                 where route_id = g_r(i).id
                 group by nap) loop
        for s in 1 .. l_stops.count loop
          l_f   := 0.45 + 1.1 * (s - 1) / greatest(l_stops.count - 1, 1);
          l_med := round(d.med * l_f * noise(0.15));
          l_p90 := round(l_med * (3.0 + 0.5 * dbms_random.value) + 20);
          l_sobs := greatest(round(d.obs / l_stops.count / 10 * noise(0.2)), 12);
          l_spct := round(pct_gt5(l_p90), 1);
          l_sid  := l_stops(s);
          l_rid  := g_r(i).id;
          insert into kfg_agg_stop_day (route_id, nap, stop_id, obs_count, avg_keses_s,
                                        median_keses_s, p90_keses_s, pct_gt5)
          values (l_rid, d.nap, l_sid, l_sobs, round(l_med * 1.4 + 4, 1), l_med, l_p90, l_spct);
        end loop;
      end loop;
    end loop;
  end load_daily;

  -- ------------------------------------------------------------------------
  -- 7) collector trace (last 48 h): fetch log, vehicles, trip updates, alerts
  -- ------------------------------------------------------------------------
  procedure load_raw is
    l_minutes pls_integer;
    l_z       date;
  begin
    l_minutes := floor((l_now_utc - l_start_utc) * 1440) + 1;
    -- TU + VP every minute, ALERTS every 5th minute (as kfg_fetch.fetch_rt)
    insert into kfg_rt_raw (feed_type, fetched_at, http_status, feed_timestamp, payload, payload_bytes,
                            error_msg, parse_status, parsed_at, entities_count, skipped_count)
    select f.feed_type,
           cast(l_start_utc + (m.lv - 1) / 1440 as timestamp)
             + numtodsinterval(f.off_s + mod(ora_hash(m.lv || f.feed_type), 900) / 1000, 'second'),
           200, null, null,
           round(f.bytes * (0.45 + 0.55 * p.pk) * (0.97 + mod(ora_hash(m.lv), 60) / 1000)),
           c_marker, 'OK',
           cast(l_start_utc + (m.lv - 1) / 1440 as timestamp) + numtodsinterval(30 + f.off_s, 'second'),
           round(f.ents * (0.4 + 0.6 * p.pk)), 0
    from (select level as lv from dual connect by level <= l_minutes) m
    cross join (select 'TRIP_UPDATES' as feed_type, 2 as off_s, 5400000 as bytes, 3600 as ents from dual
                union all select 'VEHICLE_POSITIONS', 4, 236000, 1400 from dual
                union all select 'ALERTS', 6, 207000, 110 from dual) f
    cross apply (select case
                          when to_number(to_char(from_tz(cast(l_start_utc + (m.lv - 1) / 1440 as timestamp), 'UTC')
                                                 at time zone 'Europe/Budapest', 'hh24')) in (7,8,15,16,17) then 1
                          when to_number(to_char(from_tz(cast(l_start_utc + (m.lv - 1) / 1440 as timestamp), 'UTC')
                                                 at time zone 'Europe/Budapest', 'hh24')) between 5 and 22 then 0.7
                          else 0.2 end as pk from dual) p
    where (f.feed_type <> 'ALERTS' or mod(m.lv - 1, 5) = 0)
      and cast(l_start_utc + (m.lv - 1) / 1440 as timestamp)
            + numtodsinterval(f.off_s + 1, 'second') <= cast(sys_extract_utc(systimestamp) as timestamp);

    -- daily static GTFS download at 03:40 Budapest
    for d in -2 .. 0 loop
      l_z := bp_to_utc(l_today + d + 3 / 24 + 40 / 1440);
      if l_z between l_start_utc and l_now_utc then
        insert into kfg_rt_raw (feed_type, fetched_at, http_status, payload, payload_bytes,
                                error_msg, parse_status, parsed_at)
        values ('GTFS_ZIP', cast(l_z as timestamp) + interval '2.4' second,
                200, null, 31457000 + d * 1200, c_marker, 'OK',
                cast(l_z + 6 / 1440 as timestamp));
      end if;
    end loop;
  end load_raw;

  procedure load_vehicles is
    l_stops t_stop_ids;
    l_lat   t_coord;
    l_lon   t_coord;
    l_tu_raw integer;
    l_bp    date;
    l_h     pls_integer;
    l_nveh  pls_integer;
    l_run   number;
    l_t     number;
    l_x     number; l_idx pls_integer; l_frac number; l_dir pls_integer;
    l_q     number; l_k pls_integer;  l_la number; l_lo number; l_brg number;
    l_trip  varchar2(100);
    l_veh   varchar2(64);
    l_last  timestamp;
    l_rid   varchar2(64); l_label varchar2(64); l_seq pls_integer; l_stop varchar2(64);
    l_spd   number; l_dly number;
  begin
    select max(fetched_at) into l_last
      from kfg_rt_raw where feed_type = 'VEHICLE_POSITIONS' and error_msg = c_marker;

    for v in (select raw_id, fetched_at
                from kfg_rt_raw
               where feed_type = 'VEHICLE_POSITIONS' and error_msg = c_marker
                 and (mod(to_number(to_char(fetched_at, 'mi')), 10) = 0 or fetched_at = l_last)
               order by fetched_at) loop
      select max(raw_id) into l_tu_raw
        from kfg_rt_raw
       where feed_type = 'TRIP_UPDATES' and error_msg = c_marker
         and fetched_at >= cast(trunc(cast(v.fetched_at as date), 'mi') as timestamp)
         and fetched_at <  cast(trunc(cast(v.fetched_at as date), 'mi') + 1 / 1440 as timestamp);

      l_bp := cast(from_tz(v.fetched_at, 'UTC') at time zone 'Europe/Budapest' as date);
      l_h  := to_number(to_char(l_bp, 'hh24'));
      l_t  := (cast(v.fetched_at as date) - date '2026-01-01') * 1440;   -- minutes

      for i in 1 .. g_r.count loop
        continue when not in_service(g_r(i), l_h);
        l_stops := split_stops(g_r(i).stops);
        for s in 1 .. l_stops.count loop
          select stop_lat, stop_lon into l_lat(s), l_lon(s) from kfg_st_stop where stop_id = l_stops(s);
        end loop;
        l_nveh := greatest(round(g_r(i).base_trips / 10 * (0.25 + 0.75 * peak(l_h, trunc(l_bp)))), 1);
        l_run  := l_stops.count * 2.2;                      -- one-way running time (min)
        for j in 1 .. l_nveh loop
          l_x    := l_t / l_run + (j - 1) / l_nveh * 2;
          l_idx  := floor(l_x);
          l_frac := l_x - l_idx;
          l_dir  := mod(l_idx, 2);
          l_q    := l_frac * (l_stops.count - 1);
          if l_dir = 1 then l_q := (l_stops.count - 1) - l_q; end if;
          l_k    := least(floor(l_q) + 1, l_stops.count - 1);
          l_la   := l_lat(l_k) + (l_lat(l_k + 1) - l_lat(l_k)) * (l_q - (l_k - 1));
          l_lo   := l_lon(l_k) + (l_lon(l_k + 1) - l_lon(l_k)) * (l_q - (l_k - 1));
          l_brg  := mod(atan2((l_lon(l_k + 1) - l_lon(l_k)) * 0.674, l_lat(l_k + 1) - l_lat(l_k))
                        * 180 / 3.14159265 + case when l_dir = 1 then 180 else 0 end + 360, 360);
          l_veh  := 'DM-' || g_r(i).id || '-' || lpad(j, 2, '0');
          l_trip := 'DM' || g_r(i).id || '-' || l_idx || '-' || j;
          l_rid  := g_r(i).id;
          l_label := case g_r(i).rtype when 0 then to_char(1300 + i * 20 + j)
                                       when 3 then 'NJ' || lpad(400 + i * 13 + j, 3, '0')
                                       else to_char(700 + i * 5 + j) end;
          l_seq  := case when l_dir = 0 then l_k + 1 else l_stops.count - l_k + 1 end;
          l_stop := case when l_dir = 0 then l_stops(l_k + 1) else l_stops(l_k) end;
          l_spd  := round(dbms_random.value(2, 11), 1);
          l_dly  := round(g_r(i).base_med * (0.65 + 1.2 * peak(l_h, trunc(l_bp))) * noise(0.5));

          insert into kfg_rt_vehicle_position (raw_id, entity_id, trip_id, route_id, direction_id,
              trip_start_date, trip_schedule_rel, vehicle_id, vehicle_label, latitude, longitude,
              bearing, speed, current_stop_sequence, stop_id, current_status, vp_timestamp,
              congestion_level, occupancy_status, observed_at)
          values (v.raw_id, 'DM-VP-' || l_veh, l_trip, l_rid, l_dir,
              to_char(l_bp, 'yyyymmdd'), 0, l_veh, l_label,
              round(l_la, 6), round(l_lo, 6), round(l_brg), l_spd, l_seq, l_stop,
              2,   -- IN_TRANSIT_TO (STOPPED_AT rows would feed build_headway)
              round((cast(v.fetched_at as date) - date '1970-01-01') * 86400) - 5,
              null, null, v.fetched_at);

          if l_tu_raw is not null then
            insert into kfg_rt_trip_update (raw_id, entity_id, trip_id, route_id, direction_id,
                trip_start_date, trip_start_time, trip_schedule_rel, vehicle_id, vehicle_label,
                tu_timestamp, tu_delay, observed_at)
            values (l_tu_raw, 'DM-TU-' || l_veh, l_trip, l_rid, l_dir,
                to_char(l_bp, 'yyyymmdd'), to_char(l_bp - l_frac * l_run / 1440, 'hh24:mi') || ':00', 0,
                l_veh, null,
                round((cast(v.fetched_at as date) - date '1970-01-01') * 86400) - 10,
                l_dly, v.fetched_at);
          end if;
        end loop;
      end loop;
    end loop;
  end load_vehicles;

  procedure insert_alert(p_id varchar2, p_route varchar2, p_rtype pls_integer, p_aff pls_integer,
                         p_from date, p_to date, p_cause pls_integer, p_effect pls_integer,
                         p_header varchar2, p_descr varchar2) is
  begin
    insert into kfg_rt_alert (raw_id, alert_id, cause, effect, header_text, description_text, observed_at)
    select raw_id, p_id, p_cause, p_effect, p_header, p_descr, fetched_at
      from kfg_rt_raw
     where feed_type = 'ALERTS' and error_msg = c_marker
       and fetched_at between cast(p_from as timestamp) and cast(p_to as timestamp);
    insert into kfg_rt_alert_entity (raw_id, alert_row_id, agency_id, route_id, route_type, affects_chosen)
    select a.raw_id, a.alert_row_id, 'BKK', p_route, p_rtype, p_aff
      from kfg_rt_alert a
     where a.alert_id = p_id
       and a.raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
  end insert_alert;

  procedure load_alerts is
    type t_bg is table of varchar2(200) index by pls_integer;
    l_bg t_bg;
    l_from date; l_to date; l_k pls_integer; l_rt pls_integer;
  begin
    -- disruptions on the chosen lines inside the 48 h raw window
    for i in 1 .. g_inc.count loop
      l_from := bp_to_utc(l_today + g_inc(i).dofs + g_inc(i).h1 / 24) - 10 / 1440;
      l_to   := least(bp_to_utc(l_today + g_inc(i).dofs + (g_inc(i).h2 + 1) / 24), l_now_utc);
      continue when l_to < l_start_utc or l_from > l_now_utc;
      for r in 1 .. g_r.count loop
        if g_r(r).short = g_inc(i).short then
          insert_alert('DM-INC-' || i, g_r(r).id, g_r(r).rtype, 1, l_from, l_to,
                       g_inc(i).cause, g_inc(i).effect, g_inc(i).header, g_inc(i).descr);
        end if;
      end loop;
    end loop;

    -- background: network-wide BKK alerts not touching the chosen lines
    l_bg(1) := '0090|3|Terelés|A 9-es busz terelt útvonalon közlekedik.';
    l_bg(2) := '0050|3|Megváltozott megállóhely|Az 5-ös busz megállója ideiglenesen áthelyezve.';
    l_bg(3) := '6230|2|Pótlóbusz|Az M3 metró helyett pótlóbusz közlekedik.';
    l_bg(4) := '3240|0|Késések|A 24-es villamos késésekkel közlekedik.';
    l_bg(5) := '1330|3|Terelés|A 133E busz terelt útvonalon közlekedik.';
    l_bg(6) := '0260|3|Ritkább közlekedés|A 26-os busz ritkábban közlekedik.';
    l_bg(7) := '5050|2|HÉV-pótlás|A H5 HÉV helyett pótlóbusz közlekedik.';
    l_bg(8) := '1780|3|Torlódás|A 178-as busz torlódás miatt késik.';
    l_bg(9) := '4750|11|Felsővezeték-munkálatok|A 75-ös trolibusz helyett autóbusz közlekedik.';
    l_bg(10):= '3170|0|Pályafelújítás|A 17-es villamos rövidített útvonalon közlekedik.';
    for k in 1 .. 90 loop
      l_from := l_start_utc + dbms_random.value(0, 2);
      l_to   := least(l_from + dbms_random.value(0.5, 6) / 24, l_now_utc);
      l_k    := trunc(dbms_random.value(1, 11));
      l_rt   := to_number(regexp_substr(l_bg(l_k), '[^|]+', 1, 2));
      insert_alert('DM-BG-' || k, regexp_substr(l_bg(l_k), '[^|]+', 1, 1), l_rt, 0, l_from, l_to,
                   trunc(dbms_random.value(1, 12)), trunc(dbms_random.value(1, 9)),
                   regexp_substr(l_bg(l_k), '[^|]+', 1, 3), regexp_substr(l_bg(l_k), '[^|]+', 1, 4));
    end loop;
  end load_alerts;

  -- ------------------------------------------------------------------------
  -- 8) API probes, daily digest
  -- ------------------------------------------------------------------------
  procedure load_api_status is
    l_t date := trunc(l_now_utc, 'hh24') - 2;
  begin
    while l_t <= l_now_utc loop
      insert into kfg_api_status (service, checked_at, http_status, latency_ms, ok_flag, note)
      values ('GROQ', cast(l_t as timestamp) + interval '1.3' second, 200,
              round(dbms_random.value(140, 420)), 1, c_marker);
      insert into kfg_api_status (service, checked_at, http_status, latency_ms, ok_flag, note)
      values ('NTFY', cast(l_t as timestamp) + interval '1.9' second, 200,
              round(dbms_random.value(70, 240)), 1, c_marker);
      insert into kfg_api_status (service, checked_at, http_status, latency_ms, ok_flag, note)
      values ('OPENMETEO', cast(l_t as timestamp) + interval '2.4' second, 200,
              round(dbms_random.value(60, 190)), 1, c_marker);
      l_t := l_t + 15 / 1440;
    end loop;
  end load_api_status;

  procedure load_digest is
    l_day date; l_atlag number;
    l_jv varchar2(64); l_jp number; l_rv varchar2(64); l_rp number;
    l_hi integer; l_ri integer; l_cr timestamp;
  begin
    -- one digest per completed day, same SQL as kfg_metrics.build_digest
    for d in -(c_days - 1) .. -1 loop
      l_day := l_today + d;
      select round(avg(median_delay_s) / 60, 1) into l_atlag
        from kfg_agg_route_day
       where nap = l_day and instr(c_route_ids, ',' || route_id || ',') > 0;
      select r.route_short_name, round(d2.median_delay_s / 60, 1) into l_jv, l_jp
        from kfg_agg_route_day d2 join kfg_st_route r on r.route_id = d2.route_id
       where d2.nap = l_day and instr(c_route_ids, ',' || d2.route_id || ',') > 0
       order by d2.score desc nulls last fetch first 1 rows only;
      select r.route_short_name, round(d2.median_delay_s / 60, 1) into l_rv, l_rp
        from kfg_agg_route_day d2 join kfg_st_route r on r.route_id = d2.route_id
       where d2.nap = l_day and instr(c_route_ids, ',' || d2.route_id || ',') > 0
       order by d2.score asc nulls last fetch first 1 rows only;
      select coalesce(sum(missing_trips), 0) into l_hi
        from kfg_agg_missing where nap = l_day and instr(c_route_ids, ',' || route_id || ',') > 0;
      select count(distinct alert_id) into l_ri
        from kfg_rt_alert
       where trunc(cast(from_tz(observed_at, 'UTC') at time zone 'Europe/Budapest' as date)) = l_day
         and raw_id in (select raw_id from kfg_rt_raw where error_msg = c_marker);
      if l_ri < 10 then
        l_ri := l_ri + trunc(dbms_random.value(35, 60));   -- days outside the 48 h raw window
      end if;

      l_cr := cast(bp_to_utc(l_day + 1 + 4 / 24 + 45 / 1440) as timestamp);
      insert into kfg_daily_digest (nap, created_at, atlag_median_perc, legjobb_vonal, legjobb_perc,
                                    legrosszabb_vonal, legrosszabb_perc, hianyzo_jaratok, riasztasok, szoveg)
      values (l_day, l_cr, l_atlag,
              l_jv, l_jp, l_rv, l_rp, l_hi, l_ri,
              'Tegnap (' || to_char(l_day, 'yyyy-mm-dd') || '): atlagos median keses '
              || l_atlag || ' perc. Legpontosabb: ' || l_jv || ' (' || l_jp
              || ' perc), legrosszabb: ' || l_rv || ' (' || l_rp
              || ' perc). Hianyzo jaratok: ' || l_hi || ', riasztasok: ' || l_ri || '.');
    end loop;
  end load_digest;

begin
  dbms_random.seed(20261018);
  l_now_bp    := cast(systimestamp at time zone 'Europe/Budapest' as date);
  l_today     := trunc(l_now_bp);
  l_hnow      := to_number(to_char(l_now_bp, 'hh24'));
  l_mnow      := to_number(to_char(l_now_bp, 'mi'));
  l_now_utc   := cast(sys_extract_utc(systimestamp) as date);
  l_start_utc := trunc(l_now_utc, 'hh24') - 2;

  cleanup;
  load_reference;
  define_incidents;
  load_weather;
  load_hourly;
  load_headway;
  load_daily;
  load_raw;
  load_vehicles;
  load_alerts;
  load_api_status;
  load_digest;
  commit;

  -- next-hour prediction: the real builder (reads kfg_agg_route_hour)
  kfg_metrics.build_prediction;

  dbms_output.put_line('Synthetic demo data loaded (Budapest date ' || to_char(l_today, 'yyyy-mm-dd')
                       || ', up to hour ' || l_hnow || ').');
end;
/

prompt Row counts after demo load:
set feedback off
set pagesize 100
set linesize 120
column tabla format a28
column sorok format 999999990
select 'kfg_st_route' as tabla, count(*) as sorok from kfg_st_route
union all select 'kfg_st_stop', count(*) from kfg_st_stop
union all select 'kfg_chosen_route (mapped)', count(route_id) from kfg_chosen_route
union all select 'kfg_agg_route_hour', count(*) from kfg_agg_route_hour
union all select 'kfg_agg_route_day', count(*) from kfg_agg_route_day
union all select 'kfg_agg_stop_day', count(*) from kfg_agg_stop_day
union all select 'kfg_agg_headway', count(*) from kfg_agg_headway
union all select 'kfg_agg_missing', count(*) from kfg_agg_missing
union all select 'kfg_agg_scheduled', count(*) from kfg_agg_scheduled
union all select 'kfg_agg_forecast', count(*) from kfg_agg_forecast
union all select 'kfg_alert_feed', count(*) from kfg_alert_feed
union all select 'kfg_weather_hour', count(*) from kfg_weather_hour
union all select 'kfg_pred_next', count(*) from kfg_pred_next
union all select 'kfg_daily_digest', count(*) from kfg_daily_digest
union all select 'kfg_api_status', count(*) from kfg_api_status
union all select 'kfg_rt_raw', count(*) from kfg_rt_raw
union all select 'kfg_rt_vehicle_position', count(*) from kfg_rt_vehicle_position
union all select 'kfg_rt_trip_update', count(*) from kfg_rt_trip_update
union all select 'kfg_rt_alert', count(*) from kfg_rt_alert
union all select 'kfg_rt_alert_entity', count(*) from kfg_rt_alert_entity;
