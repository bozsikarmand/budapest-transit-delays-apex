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
  -- ntfy tema: alapbol ures = push-ertesites kikapcsolva. Bekapcsolas:
  --   exec kfg_conf.set_value('NTFY_TOPIC', '<sajat-tema>');
  -- (a helyi Docker-telepito a .env NTFY_TOPIC erteket irja be)
  merge into kfg_config c using (select 'NTFY_TOPIC' as key from dual) s
  on (c.key = s.key)
  when not matched then insert (key, value) values ('NTFY_TOPIC', null);
  kfg_conf.set_value('NTFY_BASE_URL',         'https://ntfy.sh');

  -- Atfedes-vedelmi zarolasok (a kfg_fetch.try_lock hasznalja: for update skip locked)
  merge into kfg_config c
  using (select 'LOCK_FETCH_RT' as key, 'lock' as value from dual union all
         select 'LOCK_FETCH_STATIC', 'lock' from dual union all
         select 'LOCK_PARSE', 'lock' from dual union all
         select 'LOCK_BUILD', 'lock' from dual) s
  on (c.key = s.key)
  when not matched then insert (key, value) values (s.key, s.value);
  commit;
end;
/
