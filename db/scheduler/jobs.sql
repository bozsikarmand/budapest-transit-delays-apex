-- ============================================================================
-- scheduler/jobs.sql - DBMS_SCHEDULER jobok (letrehozva, de TILTVA)
-- Engedelyezes: scripts/enable_jobs.sql  (az API kulcs beallitasa utan!)
--
-- A gyujto az adatbazison BELUL fut (DBMS_SCHEDULER + UTL_HTTP): nincs kulon
-- szerver, amely kieshet, es a hibak a kfg_rt_raw tablaba naplozodnak.
-- ============================================================================

-- Percenkenti RT gyujtes (TU + VP; Alerts minden 5. percben)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_FETCH_RT',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_fetch.run_rt_fetch; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=minutely; interval=1',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: perces GTFS-RT gyujtes (BKK, kimeletesen)');
exception when others then
  if sqlcode != -27477 then raise; end if;  -- mar letezik
end;
/

-- Percenkenti feldolgozas (30. masodpercben, a fetch utan)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_PARSE_RT',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_fetch.run_parse; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=minutely; interval=1; bysecond=30',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: nyers -> feldolgozott parse');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

-- Napi statikus GTFS frissites (a menetrend valtozhat)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_FETCH_STATIC',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_fetch.run_static_fetch; end;',
    start_date      => systimestamp at time zone 'Europe/Budapest',
    repeat_interval => 'freq=daily; byhour=3; byminute=40',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: napi statikus GTFS frissites');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

-- Orankenti aggregacio (inkrementalis: a nehez builderek csak az utolso 2 orat
-- epitik ujra; a teljes napi ujraepitest az ejszakai KFG_BUILD_FULL vegzi)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_BUILD_METRICS',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_metrics.build_all; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=hourly; byminute=7',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: orankenti aggregalt mutatok (inkrementalis)');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

-- Ejszakai TELJES napi ujraepites: az orankenti inkrementalis futasok mellett
-- biztositek, hogy a lezart orak aggregatumai is pontosak (a 26 oras STU-retencio
-- meg fedezi a teljes budapesti szolgaltatasi napot)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_BUILD_FULL',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_metrics.build_all(p_full => true); end;',
    start_date      => cast(systimestamp at time zone 'Europe/Budapest' as timestamp),
    repeat_interval => 'freq=daily; byhour=3; byminute=30',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: ejszakai teljes napi aggregacio-ujraepites');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

commit;

-- Oraado: 3 percenkent ellenorzi, hogy erkezett-e sikeres fetch az utolso
-- 3 percben; ha nem, ujrainditja a gyujtot (on-gyogyito vedelem a scheduler
-- es az egyeb kiesesek ellen)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_WATCHDOG',
    job_type        => 'PLSQL_BLOCK',
    job_action      => q'[declare
  l_utolso timestamp;
begin
  select max(fetched_at) into l_utolso
  from kfg_rt_raw
  where feed_type in ('TRIP_UPDATES','VEHICLE_POSITIONS') and http_status = 200;
  if l_utolso is null or l_utolso < sys_extract_utc(systimestamp) - interval '3' minute then
    kfg_fetch.run_rt_fetch;
  end if;
end;]',
    start_date      => systimestamp,
    repeat_interval => 'freq=minutely; interval=3',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: oraado - fetch-mentes idoszak eseten ujrainditas');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/
commit;

-- Idojaras frissites (6 orankent, visszamenőleg 3 nap)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_FETCH_WEATHER',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_fetch.fetch_weather(3); end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=hourly; interval=6',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: idojaras frissites (open-meteo)');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/
commit;

-- API egeszsegugyi probek: Groq, ntfy, open-meteo (15 percenkent)
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_PROBE_APIS',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_fetch.probe_apis; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=minutely; interval=15',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: kulso API-k egeszsegugyi probenak');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

-- Napi osszefoglalo: reggelente (06:45 CEST = 04:45 UTC) a tegnapi nap
-- elemzese a kezdolapra + ntfy push
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_DIGEST',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_metrics.build_digest; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=daily; byhour=4; byminute=45',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: napi osszefoglalo + push');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/
