-- ============================================================================
-- seed/config.sql - Alapertelmezett konfiguracio (BKK vegpontok)
-- Az API kulcs SOHA nem kerul ide - azt kulon kell beallitani:
--   exec kfg_conf.set_api_key('...');  (vagy scripts/set_api_key.sh)
-- ============================================================================
begin
  kfg_conf.set_value('URL_TRIP_UPDATES',      'https://go.bkk.hu/api/query/v1/ws/gtfs-rt/full/TripUpdates.pb');
  kfg_conf.set_value('URL_VEHICLE_POSITIONS', 'https://go.bkk.hu/api/query/v1/ws/gtfs-rt/full/VehiclePositions.pb');
  kfg_conf.set_value('URL_ALERTS',            'https://go.bkk.hu/api/query/v1/ws/gtfs-rt/full/Alerts.pb');
  kfg_conf.set_value('URL_GTFS_ZIP',          'https://go.bkk.hu/api/static/v1/public-gtfs/budapest_gtfs.zip');
  kfg_conf.set_value('API_KEY_PARAM',         'key');

  -- Atfedes-vedelmi zarolasok (a kfg_fetch.try_lock hasznalja: for update skip locked)
  insert into kfg_config (key, value) values ('LOCK_FETCH_RT', 'lock');
  insert into kfg_config (key, value) values ('LOCK_FETCH_STATIC', 'lock');
  insert into kfg_config (key, value) values ('LOCK_PARSE', 'lock');
  commit;
end;
/
