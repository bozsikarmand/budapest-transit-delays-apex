-- ============================================================================
-- kfg_metrics.pks - Aggregalt elemzesi mutatok epitese (idempotens)
-- A "hany perc keses" csak kiindulopont: medián + P90 + >5 perc arány adja
-- a megbizhatosag kepet; a pontszam a MODSZERTAN.md szerint.
-- ============================================================================
create or replace package kfg_metrics as

  -- Vonali pontossag orankent: torli es ujraepiti a megadott napot (null = minden nap)
  procedure build_route_hourly(p_day in date default null);

  -- Minden aggregacio ujraepitese (scheduler hivja orankent)
  procedure build_all;

  -- Megbizhatosagi pontszam 0..100 a vonal+nap alapjan (modszertan szerint)
  function reliability_score(p_route_id in varchar2, p_day in date) return number;

  -- Retencio (lasd a torzs kommentjet) - a build_all hivja
  procedure purge_old_data;

  -- Suru vonali (4-6) kovetesi ido: torol + ujraepiti a napot (null = minden nap)
  procedure build_headway(p_day in date default null);

  -- Tervezett vs. megfigyelt jaratok (vonal+ora): torol + ujraepiti a napot
  procedure build_missing_trips(p_day in date default null);

  -- Megalloszantu napi kesesaggregatum (a vonal-oldali "hol keletkezik" elemzes
  -- orokre megmarado resze)
  procedure build_stop_day(p_day in date default null);

  -- Napi vonali osszefoglalo (napok kozotti osszehasonlitas)
  procedure build_route_day(p_day in date default null);

  -- SAJAT KERDES: a FUTAR kesesbecslesenek pontossaga (TU vs VP)
  procedure build_forecast(p_day in date default null);

  -- Riasztasok: szokatlanul rossz orak a napi atlaghoz kepest
  procedure build_alerts(p_day in date default null);

  -- RT trip -> statikus GTFS trip parositas (route + irany + indulasi ido)
  procedure build_trip_map;

  -- Napi osszefoglalo: a tegnapi (vagy p_day) nap elemzese a kfg_daily_digest
  -- tablaba + ntfy push. A KFG_DIGEST job hivja reggelente.
  procedure build_digest(p_day in date default null);

  -- Elorejelzes a kovetkezo orara: ugyanazon ora elozo napi atlagai +
  -- a mai eddigi trend; a days_used mindig lathato
  procedure build_prediction;

end kfg_metrics;
/
