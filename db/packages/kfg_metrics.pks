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

end kfg_metrics;
/
