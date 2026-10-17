-- ============================================================================
-- run_tests.sql - Minden teszt futtatasa (futtatas a repó gyokerbol)
--   sql -name local-26ai-kfg @tests/run_tests.sql
-- Hiba eseten nem-nulla exit koddal all le (CI-barat).
-- ============================================================================
set serveroutput on size unlimited
set define off
whenever sqlerror exit sql.sqlcode

-- Teszt infrastruktura (nem resze az eles telepitesnek)
@db/packages/kfg_test.pks
@db/packages/kfg_test.pkb
@db/packages/kfg_test_enc.pks
@db/packages/kfg_test_enc.pkb

-- Tesztcsomagok
@tests/test_gtfs_rt.pks
@tests/test_gtfs_rt.pkb
@tests/test_fetch_parse.pks
@tests/test_fetch_parse.pkb
@tests/test_metrics.pks
@tests/test_metrics.pkb
@tests/test_anal.pks
@tests/test_anal.pkb

-- Futtatas
exec kfg_test_gtfs_rt.run;
exec kfg_test_fetch_parse.run;
exec kfg_test_metrics.run;
exec kfg_test_anal.run;
exec kfg_test.summary;

prompt MINDEN TESZT LEFUTOTT
