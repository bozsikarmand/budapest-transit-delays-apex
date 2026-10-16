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
    start_date      => systimestamp,
    repeat_interval => 'freq=daily; byhour=3; byminute=40',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: napi statikus GTFS frissites');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

-- Orankenti aggregacio
begin
  dbms_scheduler.create_job(
    job_name        => 'KFG_BUILD_METRICS',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'begin kfg_metrics.build_all; end;',
    start_date      => systimestamp,
    repeat_interval => 'freq=hourly; byminute=7',
    enabled         => false,
    auto_drop       => false,
    comments        => 'Kesesfigyelo: orankenti aggregalt mutatok');
exception when others then
  if sqlcode != -27477 then raise; end if;
end;
/

commit;
