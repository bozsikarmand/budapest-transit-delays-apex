-- ============================================================================
-- docker/sys_setup.sql - SYS part of the local install (idempotent).
-- Run as SYS connected to the PDB:  @docker/sys_setup.sql <kfg_pw> <apex_admin_pw>
-- Creates the KFG schema, its grants, the network ACL and the APEX workspace
-- KFG with a workspace admin user KFG_ADMIN.
-- ============================================================================
set verify off define on serveroutput on
whenever sqlerror exit failure

declare
  l_cnt number;
begin
  select count(*) into l_cnt from dba_users where username = 'KFG';
  if l_cnt = 0 then
    execute immediate 'create user kfg identified by "&1" default tablespace users quota unlimited on users';
    dbms_output.put_line('User KFG created.');
  else
    execute immediate 'alter user kfg identified by "&1" account unlock';
    dbms_output.put_line('User KFG exists, password reset.');
  end if;
end;
/
grant connect, resource, create view, create job, create procedure,
      create sequence, create table, create type, create synonym,
      create trigger, create materialized view to kfg;
grant execute on dbms_scheduler to kfg;
grant execute on utl_http to kfg;
grant execute on dbms_crypto to kfg;
grant execute on dbms_lock to kfg;

-- network ACL (BKK, Groq, ntfy, open-meteo); no container switch needed here
@scripts/grant_network.sql KFG

-- APEX workspace + workspace admin (App Builder login: KFG / KFG_ADMIN)
declare
  l_ws number;
begin
  begin
    l_ws := apex_util.find_security_group_id(p_workspace => 'KFG');
  exception when others then l_ws := null;
  end;
  if l_ws is null or l_ws = 0 then
    apex_instance_admin.add_workspace(p_workspace => 'KFG', p_primary_schema => 'KFG');
    dbms_output.put_line('Workspace KFG created.');
  end if;
  apex_util.set_workspace(p_workspace => 'KFG');
  if apex_util.get_user_id('KFG_ADMIN') is null then
    apex_util.create_user(
      p_user_name                    => 'KFG_ADMIN',
      p_web_password                 => '&2',
      p_developer_privs              => 'ADMIN:CREATE:DATA_LOADER:EDIT:HELP:MONITOR:SQL',
      p_default_schema               => 'KFG',
      p_change_password_on_first_use => 'N');
    dbms_output.put_line('Workspace admin KFG_ADMIN created.');
  end if;
  commit;
end;
/
