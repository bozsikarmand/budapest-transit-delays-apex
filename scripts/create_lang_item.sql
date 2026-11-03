-- ============================================================================
-- create_lang_item.sql - az FSP_LANGUAGE_PREFERENCE alkalmazas-item letrehozasa
-- az apexlang import NEM tartalmazza az alkalmazas-itemeket (az APEX exportja
-- sem - az adott verzio nem tamogatja), ezert minden app-import utan futtando.
-- Futtatas: SYSDBA-kent (vagy olyan felhasznaloval, ami latja az APEX-sémát)
--   sql sys/<jelszo>@<connect> as sysdba @scripts/create_lang_item.sql
-- ============================================================================
-- kontener: a csatlakozas altal meghatarozott PDB (helyi: FREEPDB1, MaxAPEX: XEPDB1)

declare
  l_ws  number;
  l_id  number;
  l_apex varchar2(30);
begin
  select schema into l_apex from dba_registry where comp_id like 'APEX%';
  execute immediate 'select security_group_id from ' || l_apex || '.wwv_flows where id = 103' into l_ws;
  execute immediate 'select nvl(max(id),0)+1 from ' || l_apex || '.wwv_flow_items' into l_id;

  execute immediate
    'delete from ' || l_apex || '.wwv_flow_items where flow_id = 103 and name = ''FSP_LANGUAGE_PREFERENCE''';
  execute immediate
    'insert into ' || l_apex || '.wwv_flow_items
       (id, flow_id, name, name_length, scope, data_type, is_persistent,
        protection_level, escape_on_http_output, required_patch,
        security_group_id, last_updated_by, last_updated_on, created_by, created_on)
     values
       (:1, 103, ''FSP_LANGUAGE_PREFERENCE'', 23, ''APP'', ''VARCHAR'', ''Y'',
        ''N'', ''N'', null, :2, ''KFG'', sysdate, ''KFG'', sysdate)'
    using l_id, l_ws;
  commit;
  dbms_output.put_line('FSP_LANGUAGE_PREFERENCE kesz (id=' || l_id || ')');
end;
/
