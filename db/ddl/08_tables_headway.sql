-- ============================================================================
-- 08_tables_headway.sql - Sűrű vonali (4-6) követési idő + hiányzó járatok
-- ============================================================================

-- Követési idő (headway) aggregátum: 4-6 villamos, 15 perces slotok
-- A mutató: esemény = jármű első STOPPED_AT perce egy megállóban (irány szerint).
-- Egy megállóban az egymást követő érkezések időkülönbsége = headway.
-- CV = szórás/átlag; plusz várakozás ≈ (H/2)·CV²  (utasnyelv)
create table kfg_agg_headway (
  route_id         varchar2(64) not null,
  nap              date         not null,
  slot             date         not null,   -- 15 perces ablak kezdete (UTC, APEX átváltja)
  direction_id     integer,
  headway_avg_s    number,
  headway_stddev_s number,
  cv               number,
  extra_wait_s     number,                 -- (H/2)·CV² - az utas plusz várakozása
  events_count     integer default 0 not null,
  constraint kfg_agg_headway_pk primary key (route_id, nap, slot, direction_id)
);

-- Tervezett vs. megfigyelt járatok (vonal+óra). FONTOS: az RT trip_id
-- FUTÁR-belső azonosító, nem kapcsolható a statikus GTFS trip_id-hez -
-- ezért DARABSZÁM-összevetés (MODSZERTAN 1.1).
create table kfg_agg_missing (
  route_id        varchar2(64) not null,
  nap             date         not null,
  ora             integer      not null,
  scheduled_trips integer default 0 not null,
  observed_trips  integer default 0 not null,
  missing_trips   integer default 0 not null,
  obs_count       integer default 0 not null,   -- TU sorok száma az órában
  constraint kfg_agg_missing_pk primary key (route_id, nap, ora)
);
