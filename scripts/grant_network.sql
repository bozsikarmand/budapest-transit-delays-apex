-- ============================================================================
-- grant_network.sql - Halozati ACL a BKK opendata elereshez (SYS/DBA jog kell!)
-- Futtatas: sqlplus / as sysdba @grant_network.sql KFG
--          (vagy podman exec local-26ai sqlplus -s / as sysdba @/tmp/grant_network.sql KFG)
-- Autonomous Database-on ugyanez a hivasminta mukodik (ADB tamogatja az
-- DBMS_NETWORK_ACL_ADMIN-t), lasd docs/ADB-TELEPITES.md.
-- ============================================================================
set echo on
alter session set container = FREEPDB1;
begin
  -- ACL letrehozasa (ha mar letezik, kivetel: akkor csak privilegiumot adunk)
  begin
    dbms_network_acl_admin.drop_acl('kfg_network_acl.xml');
  exception when others then null;
  end;
  dbms_network_acl_admin.create_acl(
    acl         => 'kfg_network_acl.xml',
    description => 'Kesesfigyelo: BKK opendata.bkk.hu hozzaferes (443)',
    principal   => upper('&1'),
    is_grant    => true,
    privilege   => 'connect');
  dbms_network_acl_admin.add_privilege(
    acl       => 'kfg_network_acl.xml',
    principal => upper('&1'),
    is_grant  => true,
    privilege => 'resolve');
  dbms_network_acl_admin.assign_acl(
    acl        => 'kfg_network_acl.xml',
    host       => 'opendata.bkk.hu',
    lower_port => 443,
    upper_port => 443);
  dbms_network_acl_admin.assign_acl(
    acl        => 'kfg_network_acl.xml',
    host       => '*.bkk.hu',
    lower_port => 443,
    upper_port => 443);
  dbms_network_acl_admin.assign_acl(
    acl        => 'kfg_network_acl.xml',
    host       => 'api.groq.com',
    lower_port => 443,
    upper_port => 443);
  dbms_network_acl_admin.assign_acl(
    acl        => 'kfg_network_acl.xml',
    host       => 'ntfy.sh',
    lower_port => 443,
    upper_port => 443);
  dbms_network_acl_admin.assign_acl(
    acl        => 'kfg_network_acl.xml',
    host       => 'api.open-meteo.com',
    lower_port => 443,
    upper_port => 443);
end;
/
commit;
