-- ============================================================================
-- 07_tables_agg.sql - Aggregalt elemzesi eredmenyek (a kfg_metrics tolti,
-- idempot modon: torol+toltson ujra)
-- ============================================================================

-- Vonali pontossag orankenti bontasban
create table kfg_agg_route_hour (
  route_id         varchar2(64) not null,
  nap              date         not null,
  ora              integer      not null,
  obs_count        integer      default 0 not null,  -- megfigyelesszam: minden allitas mogott
  tu_count         integer      default 0 not null,  -- megfigyelt kulonbozo jaratok
  median_dep_delay number,                            -- percben ertelmezendo (mp)
  p90_dep_delay    number,
  avg_dep_delay    number,
  pct_dep_gt5      number,                            -- %: >5 perc indulasi keses
  constraint kfg_agg_route_hour_pk primary key (route_id, nap, ora)
);

-- Tervezett jaratszam (vonal+ora) a statikus GTFS-bol: NAPONTA egyszer epul
-- (a kfg_metrics.build_scheduled; az orankenti build_missing_trips ebbol dolgozik,
-- igy nem kell orankent ujraszamolni a ~700e soros statikus osszevetest)
create table kfg_agg_scheduled (
  route_id        varchar2(64) not null,
  nap             date         not null,
  ora             integer      not null,
  scheduled_trips integer      default 0 not null,
  constraint kfg_agg_scheduled_pk primary key (route_id, nap, ora)
);
