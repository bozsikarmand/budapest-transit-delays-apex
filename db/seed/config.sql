-- ============================================================================
-- seed/config.sql - Alapertelmezett konfiguracio (BKK vegpontok)
-- Az API kulcs SOHA nem kerul ide - azt kulon kell beallitani:
--   exec kfg_conf.set_api_key('...');  (vagy scripts/set_api_key.sh)
-- ============================================================================
begin
  kfg_conf.set_value('URL_TRIP_UPDATES',      'https://opendata.bkk.hu/gtfs-rt/tripUpdates.pb');
  kfg_conf.set_value('URL_VEHICLE_POSITIONS', 'https://opendata.bkk.hu/gtfs-rt/vehiclePositions.pb');
  kfg_conf.set_value('URL_ALERTS',            'https://opendata.bkk.hu/gtfs-rt/alerts.pb');
  kfg_conf.set_value('URL_GTFS_ZIP',          'https://opendata.bkk.hu/gtfs/budapest_gtfs.zip');

  -- Atfedes-vedelmi zarolasok (a kfg_fetch.try_lock hasznalja: for update skip locked)
  insert into kfg_config (key, value) values ('LOCK_FETCH_RT', 'lock');
  insert into kfg_config (key, value) values ('LOCK_FETCH_STATIC', 'lock');
  insert into kfg_config (key, value) values ('LOCK_PARSE', 'lock');
  commit;
end;
/
