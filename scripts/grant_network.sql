-- ============================================================================
-- grant_network.sql - Halozati ACL a kulso API-khoz (SYS/DBA jog kell!)
-- Network ACL for the external APIs (needs SYS/DBA). Idempotent.
--
-- Futtatas / usage:
--   PDB-hez kapcsolodva (ajanlott) / connected to the PDB (preferred):
--     sql sys/...@//host:1521/FREEPDB1 as sysdba @scripts/grant_network.sql KFG
--   CDB root-bol (pl. sqlplus / as sysdba) a script a FREEPDB1-re valt;
--   mas PDB-hez elobb: alter session set container = <PDB>;
--   From CDB root the script switches to FREEPDB1 (the Oracle Free default);
--   for any other PDB run "alter session set container = <PDB>" first.
-- Autonomous Database-on ugyanez a hivasminta mukodik.
-- ============================================================================
set echo off verify off
column kfg_target_container new_value kfg_target_container noprint
select case sys_context('userenv', 'con_name')
         when 'CDB$ROOT' then 'FREEPDB1'
         else sys_context('userenv', 'con_name')
       end as kfg_target_container
  from dual;
alter session set container = &kfg_target_container;

begin
  for h in (select column_value as host
              from table(sys.odcivarchar2list(
                     'opendata.bkk.hu', '*.bkk.hu', 'api.groq.com',
                     'ntfy.sh', 'api.open-meteo.com'))) loop
    dbms_network_acl_admin.append_host_ace(
      host       => h.host,   -- no port range: 'resolve' does not accept one
      ace        => xs$ace_type(privilege_list => xs$name_list('connect', 'resolve'),
                                principal_name => upper('&1'),
                                principal_type => xs_acl.ptype_db));
  end loop;
end;
/
commit;
