-- docker/install_schema.sql - db/install.sql + ntfy topic + recompile + report.
-- Run as KFG: @docker/install_schema.sql <ntfy_topic or empty>
set verify off define on serveroutput on
@db/install.sql
set define on
begin
  kfg_conf.set_value('NTFY_TOPIC', nvl(trim('&1'), null));
  commit;
end;
/
exec dbms_utility.compile_schema(schema => user, compile_all => false)
prompt Invalid objects (should be none):
select object_type, object_name from user_objects where status = 'INVALID' order by 1, 2;
