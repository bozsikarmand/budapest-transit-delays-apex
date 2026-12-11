-- ============================================================================
-- kfg_zip.pks - ZIP olvaso
--
-- Kicsomagolas: APEX_ZIP (Oracle-által tamogatott, ADB-n is elerheto).
-- Döntés (METHODOLOGY.md): az eredeti tisztan PL/SQL inflate-ot készítettunk,
-- de az UTL_COMPRESS.LZ_UNCOMPRESS 26ain ellenorzi az Adler32-t, igy a nyers
-- deflate folyamra nem hasznalhato.
-- Fajllista: sajat central-directory bejaras (inflalas nelkul, czoma fuggoseg
-- nelkul) - az APEX_ZIP GET_FILES csomagszintu PL/SQL-tabla tipust ad vissza,
-- amire kivulrol nem hivatkozhatunk.
-- ============================================================================
create or replace package kfg_zip as

  -- A zipben levo fajlnevek (mappak nelkul)
  function file_list(p_zip in blob) return kfg_varchar_list;

  -- Egy adott fajl kicsomagolasa; kivetelt dob, ha nincs meg
  function extract_file(p_zip in blob, p_file_name in varchar2) return blob;

end kfg_zip;
/
