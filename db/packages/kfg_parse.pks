-- ============================================================================
-- kfg_parse.pks - NYERS -> FELDOLGOZOTT átalakító
-- Idempotens: unique kulcsok a (raw_id, ...) szinten + parse_status allapotgep.
-- A kivalasztott vonalak szuresenek alapja a statikus GTFS (trip_id -> route_id);
-- ha a static meg nincs betoltve, minden entitas bekerul (route_id nelkul).
-- ============================================================================
create or replace package kfg_parse as

  -- Feldolgozasra varo sorok feldolgozasa (RT feedek + GTFS_ZIP)
  procedure parse_pending(p_limit in integer default 100);

  -- Egy konkret nyers sor feldolgozasa
  procedure parse_one(p_raw_id in integer);

  -- Hibas parse ujraprobalsa: visszaallitja NEW-ra (csak ERROR soron ertelmes)
  procedure reparse(p_raw_id in integer);

end kfg_parse;
/
