create or replace package body kfg_test as

  procedure report(p_name in varchar2, p_ok in boolean, p_detail in varchar2) is
  begin
    if p_ok then
      g_passed := g_passed + 1;
      dbms_output.put_line('  OK   ' || p_name);
    else
      g_failed := g_failed + 1;
      dbms_output.put_line('  FAIL ' || p_name || '  --  ' || p_detail);
    end if;
  end report;

  procedure assert_eq(p_name in varchar2, p_expected in varchar2, p_actual in varchar2) is
  begin
    report(p_name, p_expected = p_actual or (p_expected is null and p_actual is null),
           'varhato: "' || p_expected || '" tenyleges: "' || p_actual || '"');
  end assert_eq;

  procedure assert_eq(p_name in varchar2, p_expected in number, p_actual in number) is
  begin
    report(p_name, p_expected = p_actual or (p_expected is null and p_actual is null),
           'varhato: ' || p_expected || ' tenyleges: ' || p_actual);
  end assert_eq;

  procedure assert_eq(p_name in varchar2, p_expected in boolean, p_actual in boolean) is
  begin
    report(p_name, nvl((p_expected = p_actual), false),
           'varhato: ' || case when p_expected then 'true' else 'false' end);
  end assert_eq;

  procedure assert_true(p_name in varchar2, p_condition in boolean) is
  begin
    report(p_name, nvl(p_condition, false), 'allitas hamis volt');
  end assert_true;

  procedure assert_null(p_name in varchar2, p_actual in varchar2) is
  begin
    report(p_name, p_actual is null, 'varhato: NULL tenyleges: "' || p_actual || '"');
  end assert_null;

  procedure assert_not_null(p_name in varchar2, p_actual in varchar2) is
  begin
    report(p_name, p_actual is not null, 'NULL volt');
  end assert_not_null;

  procedure summary is
  begin
    dbms_output.put_line('----------------------------------------');
    dbms_output.put_line('TESZTEK: ' || g_passed || ' sikeres, ' || g_failed || ' sikertelen');
    if g_failed > 0 then
      raise_application_error(-20999, g_failed || ' teszt bukott');
    end if;
  end summary;

end kfg_test;
/
