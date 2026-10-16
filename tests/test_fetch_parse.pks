-- ============================================================================
-- test_fetch_parse - A gyujto/parolo idempotenciajanak es szuresenek tesztjei
-- Szintetikus feedet epitunk, seedelunk statikus menetrendet, es ellenorizzuk:
--   * parse: a kivalasztott vonal bekerul, a nem kivalasztott kiszuresre kerul
--   * ujrafuttatas: nem keletkezik duplikatum
--   * (feed_type, feed_timestamp) unicitas visszautasitja az ismetlest
-- ============================================================================
create or replace package kfg_test_fetch_parse as
  procedure run;
end kfg_test_fetch_parse;
/
