-- ============================================================================
-- kfg_fetch.pks - HTTP gyujto (UTL_HTTP) + scheduler entry pointok
-- Keveresi szabalyok:
--   * egy kiesett lekerdezes nem allitja le: minden hiba naplozodik a
--     kfg_rt_raw.error_msg-be, kivetel sosem szall tovabb a job felé
--   * duplikatum: ugyanannak a (feed_type, feed_timestamp) parjnak csak egy
--     NEW sora lehet (index + elozetes ellenorzes)
--   * atfedes-vedelem: ha az elozo futas meg megy, ez a futas kihagyodik
-- ============================================================================
create or replace package kfg_fetch as

  c_feed_trip_updates      constant varchar2(20) := 'TRIP_UPDATES';
  c_feed_vehicle_positions constant varchar2(20) := 'VEHICLE_POSITIONS';
  c_feed_alerts            constant varchar2(20) := 'ALERTS';
  c_feed_gtfs_zip          constant varchar2(20) := 'GTFS_ZIP';

  -- Egy feed letoltese es nyers mentese. Kizarolag sajat hibat kezel.
  procedure fetch_rt_feed(p_feed_type in varchar2);

  -- Statikus GTFS zip letoltese (nyers mentes; a kfg_gtfs_static parse-olja)
  procedure fetch_static_gtfs;

  -- ===== Scheduler entry pointok (a jobok ezeket hivjak) =====

  -- Percenkénti futas: TripUpdates + VehiclePositions minden percben,
  -- Alerts minden 5. percben. Hianyzo API kulcs eseten csendben visszater.
  procedure run_rt_fetch;

  -- Naponta: statikus GTFS frissites (a menetrend valtozhat)
  procedure run_static_fetch;

  -- Feldolgozas inditasa (atadja a kfg_parse-nek)
  procedure run_parse;

  -- Idojaras letoltese az open-meteo-rol (kulcs nelkul)
  procedure fetch_weather(p_days in integer default 3);

  -- Kulso API-k egeszsegugyi probenak (KFG_PROBE_APIS job hivja):
  -- Groq, ntfy, open-meteo. Egy szolgaltatas hibaja nem viszi el a tobbit.
  procedure probe_apis;

end kfg_fetch;
/
