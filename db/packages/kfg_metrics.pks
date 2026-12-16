-- ============================================================================
-- kfg_metrics.pks - Aggregalt elemzesi mutatok epitese (idempotens)
-- A "hany perc keses" csak kiindulopont: medián + P90 + >5 perc arány adja
-- a megbizhatosag kepet; a pontszam a METHODOLOGY.md szerint.
-- ============================================================================
create or replace package kfg_metrics as

  -- Vonali pontossag orankent: torli es ujraepiti a megadott napot (null = ma).
  -- p_hours: inkrementalis uzemmod - csak az utolso p_hours orat epiti ujra
  -- (az idosebb orak megfigyelesei valtozatlanok, ezert az orankenti scheduler-futas
  -- igy O(ora) marad a teljes napi O(nap) ujraepites helyett; a teljes napot az
  -- ejszakai KFG_BUILD_FULL job epiti ujra 03:30-kor)
  procedure build_route_hourly(p_day in date default null, p_hours in number default null);

  -- Minden aggregacio ujraepitese (scheduler hivja orankent).
  -- Alapertelmezett: inkrementalis - a nehez builderek csak az utolso 2 orat
  -- epitik ujra. p_full = true: teljes napi ujraepites (ejszakai KFG_BUILD_FULL job)
  procedure build_all(p_full in boolean default false);

  -- Megbizhatosagi pontszam 0..100 a vonal+nap alapjan (modszertan szerint);
  -- p_hour megadasakor csak a nap adott orajabol
  function reliability_score(p_route_id in varchar2, p_day in date,
                             p_hour in integer default null) return number;

  -- Retencio (lasd a torzs kommentjet) - a build_all hivja
  procedure purge_old_data;

  -- A kfg_rt_raw.payload nullazasa (DUPLICATE azonnal, a tobbi 3 ora utan) -
  -- a build_all elsokent hivja, a purge_old_data is
  procedure purge_raw_payload;

  -- Suru vonali (4-6) kovetesi ido: torol + ujraepiti a napot (null = ma).
  -- p_hours: csak az utolso p_hours slotjanak ujraepitese (lasd build_route_hourly)
  procedure build_headway(p_day in date default null, p_hours in number default null);

  -- Tervezett vs. megfigyelt jaratok (vonal+ora): torol + ujraepiti a napot.
  -- p_hours: csak az utolso p_hours oraja (lasd build_route_hourly)
  procedure build_missing_trips(p_day in date default null, p_hours in number default null);

  -- Megalloszantu napi kesesaggregatum (a vonal-oldali "hol keletkezik" elemzes
  -- orokre megmarado resze)
  procedure build_stop_day(p_day in date default null);

  -- Napi vonali osszefoglalo (napok kozotti osszehasonlitas)
  procedure build_route_day(p_day in date default null);

  -- SAJAT KERDES: a FUTAR kesesbecslesenek pontossaga (TU vs VP).
  -- p_hours: csak az utolso p_hours tenyleges-erkezesi oraja (lasd build_route_hourly)
  procedure build_forecast(p_day in date default null, p_hours in number default null);

  -- Riasztasok: szokatlanul rossz orak a napi atlaghoz kepest
  procedure build_alerts(p_day in date default null);

  -- RT trip -> statikus GTFS trip parositas (route + irany + indulasi ido)
  procedure build_trip_map;

  -- Tervezett jaratszam (vonal+ora) a statikus GTFS-bol: NAPONTA egyszer
  -- (teljes build / statikus frissites utan). Az orankenti build_missing_trips
  -- ebbol a tablabol dolgozik - az orankenti statikus ujraszamolas a
  -- szabalyozott (0,2 ECPU) kornyezetben 20-40 perc volt.
  procedure build_scheduled(p_day in date default null);

  -- Napi osszefoglalo: a tegnapi (vagy p_day) nap elemzese a kfg_daily_digest
  -- tablaba + ntfy push. A KFG_DIGEST job hivja reggelente.
  procedure build_digest(p_day in date default null);

  -- Elorejelzes a kovetkezo orara: ugyanazon ora elozo napi atlagai +
  -- a mai eddigi trend; a days_used mindig lathato
  procedure build_prediction;

end kfg_metrics;
/
