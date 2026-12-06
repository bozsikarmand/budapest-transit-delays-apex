-- ============================================================================
-- raw_lob_maint.sql - kfg_rt_raw.payload LOB-karbantartas meglevo peldanyon
--
-- 1. RETENTION NONE (idempotens; uj telepitesen a 02_tables_raw.sql mar igy hozza
--    letre): a nullazott payload helye azonnal ujrahasznosithato.
--    Autonomous Database-en (OCI) a parancs hiba nelkul lefut, de hatastalan:
--    a user_lobs.retention_type DEFAULT marad (az ADB kezeli a LOB-tarolast).
-- 2. Opcionalis visszanyeres: ha a szegmens joval nagyobb a hasznalt resznel (pl.
--    egy kimaradt retencio utan), az online MOVE ujraepiti a LOB-szegmenst. A
--    SHRINK SPACE SecureFile-on ezt nem oldja meg (2026-12-06, OCI: 9,1 GB maradt).
--    A move online, a gyujtes kozben is futhat; a tablespace adatfajljat nem
--    kicsinyiti (az ADMIN feladata: dbms_space.shrink_tablespace).
--
-- Futtatas: scripts/deploy_maxapex.sh db/ops/raw_lob_maint.sql
--           (MAXAPEX_CONN="Kesfigy OCI FREE" az OCI-hoz)
-- ============================================================================
set serveroutput on
alter session set ddl_lock_timeout = 300;

alter table kfg_rt_raw modify lob (payload) (retention none);

declare
  l_seg  varchar2(128);
  l_ssb number; l_ssby number; l_ub number; l_uby number;
  l_eb  number; l_eby  number; l_xb number; l_xby number;
begin
  select segment_name into l_seg from user_lobs
  where table_name = 'KFG_RT_RAW' and column_name = 'PAYLOAD';
  dbms_space.space_usage(user, l_seg, 'LOB', l_ssb, l_ssby, l_ub, l_uby, l_eb, l_eby, l_xb, l_xby);
  dbms_output.put_line('payload LOB: szegmens ' || round(l_ssby/1048576) || ' MB, hasznalt '
    || round(l_uby/1048576) || ' MB, lejart ' || round(l_eby/1048576) || ' MB, nem lejart '
    || round(l_xby/1048576) || ' MB');
  -- 3 GB folott es ha a fele sem hasznalt: online ujraepites
  if l_ssby > 3 * power(1024, 3) and l_uby < l_ssby / 2 then
    dbms_output.put_line('online MOVE indul ...');
    execute immediate 'alter table kfg_rt_raw move online lob (payload) store as securefile (retention none)';
    select bytes into l_ssby from user_segments where segment_name = l_seg;
    dbms_output.put_line('kesz, uj szegmensmeret: ' || round(l_ssby/1048576) || ' MB');
  end if;
end;
/
