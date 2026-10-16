-- ============================================================================
-- kfg_test.pks - Minimalis, fuggetlen teszt-keretrendszer
-- Cel: kulso dependency (pl. utPLSQL) nelul, SQLcl-bol futtathato tesztek.
-- Hasznalat: a tesztcsomagok kfg_test.assert_* hivasaival jelzik az
-- allitasokat; a vegen kfg_test.summary() hiba dob, ha barmi bukott
-- (igy CI / SQLcl exit kod is jelet ad).
-- ============================================================================
create or replace package kfg_test as

  g_passed pls_integer := 0;
  g_failed pls_integer := 0;

  procedure assert_eq(p_name in varchar2, p_expected in varchar2, p_actual in varchar2);
  procedure assert_eq(p_name in varchar2, p_expected in number,   p_actual in number);
  procedure assert_eq(p_name in varchar2, p_expected in boolean,  p_actual in boolean);
  procedure assert_true(p_name in varchar2, p_condition in boolean);
  procedure assert_null(p_name in varchar2, p_actual in varchar2);
  procedure assert_not_null(p_name in varchar2, p_actual in varchar2);

  -- Osszegzes; hiba dob, ha volt bukott allitas.
  procedure summary;

end kfg_test;
/
