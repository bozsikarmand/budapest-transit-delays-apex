-- ============================================================================
-- kfg_gtfs_static.pks - Statikus GTFS betolto (ZIP -> tablak)
-- A menetrend valtozhat, ezert a gyujto naponta ujratolti (delete+insert,
-- tranzakcionkent). A korabbi ZIP-ek a nyers tablaban megmaradnak.
-- ============================================================================
create or replace package kfg_gtfs_static as

  -- Egy GTFS_ZIP nyers sor feldolgozasa: kicsomagol, betolt, chosen route
  -- feloldas, raw sor lezarasa. Kivetelt dob serult zip eseten (a hivo, a
  -- parser allitja ERROR-ra a sort).
  procedure load_from_raw(p_raw_id in integer);

  -- GTFS "HH:MM:SS" -> masodperc a szolgaltatasi nap 0:00-jatol.
  -- Lehet > 24 ora (pl. "25:30:00" -> 91800); hibas formatum eseten null.
  function gtfs_time_to_secs(p_time in varchar2) return integer;

  -- Szam parse tizedesponttal, NLS-tol fuggetlenul (kulső SQL-bol is hivhato)
  function to_bd(p_val in varchar2) return binary_double;

end kfg_gtfs_static;
/
