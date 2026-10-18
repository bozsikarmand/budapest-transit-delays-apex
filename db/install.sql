-- ============================================================================
-- install.sql - Teljes telepites a KFG semaba (futtatas a repó gyokerbol)
--   sql -name local-26ai-kfg @db/install.sql
-- Sorrend: tipusok -> tablak -> nezetek -> csomag-spec-ek -> csomag-torzsek
--          -> seed -> scheduler (a jobok TILTVA jonak letre, lasd
--          scripts/enable_jobs.sql)
-- ============================================================================

prompt ========================================================
prompt == 1/8 Tipusok ==
prompt ========================================================
@db/ddl/01_types.sql

prompt ========================================================
prompt == 2/8 Nyers tarolas + konfiguracio ==
prompt ========================================================
@db/ddl/02_tables_raw.sql

prompt ========================================================
prompt == 3/8 Feldolgozott tarolas ==
prompt ========================================================
@db/ddl/03_tables_parsed.sql

prompt ========================================================
prompt == 4/8 Statikus GTFS ==
prompt ========================================================
@db/ddl/04_tables_static.sql

prompt ========================================================
prompt == 5/8 Aggregalt elemzesi tablak ==
prompt ========================================================
@db/ddl/07_tables_agg.sql
@db/ddl/08_tables_headway.sql
@db/ddl/09_tables_api_status.sql
@db/ddl/10_tables_digest.sql

prompt ========================================================
prompt == 6/8 Nezetek (adatminoseg, elemzes) ==
prompt ========================================================
@db/ddl/05_views_quality.sql
@db/ddl/06_views_analysis.sql

prompt ========================================================
prompt == 7/8 Csomagok ==
prompt ========================================================
-- Spec-ek (fugoségi sorrendben)
@db/packages/kfg_conf.pks
@db/packages/kfg_notify.pks
@db/packages/kfg_gtfs_rt.pks
@db/packages/kfg_zip.pks
@db/packages/kfg_fetch.pks
@db/packages/kfg_parse.pks
@db/packages/kfg_gtfs_static.pks
@db/packages/kfg_metrics.pks
-- Torzsek
@db/packages/kfg_conf.pkb
@db/packages/kfg_gtfs_rt.pkb
@db/packages/kfg_zip.pkb
@db/packages/kfg_gtfs_static.pkb
@db/packages/kfg_parse.pkb
@db/packages/kfg_fetch.pkb
@db/packages/kfg_notify.pkb
@db/packages/kfg_metrics.pkb

prompt ========================================================
prompt == 8/8 Seed + Scheduler ==
prompt ========================================================
@db/seed/config.sql
@db/seed/chosen_routes.sql
@db/scheduler/jobs.sql

prompt ========================================================
prompt == KESZ. Kovetkezo lepesek: ==
prompt ==   1. scripts/set_api_key.sh  (a .env-ben levo kulccsal) ==
prompt ==   2. scripts/enable_jobs.sql ==
prompt ========================================================
