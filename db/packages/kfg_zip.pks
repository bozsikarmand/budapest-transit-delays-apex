-- ============================================================================
-- kfg_zip.pks - Minimalis ZIP olvaso (store + deflate; ZIP64 nelkul)
-- Cel: a statikus GTFS zip kicsomagolasa tiszta PL/SQL-ben, kulso fugoseg
-- nelkul. A deflate adathoz az UTL_COMPRESS.LZ_UNCOMPRESS-t hasznaljuk
-- jol ismert zlib-fejléc prefix trukkel (RFC 1950 fejlec + raw deflate).
-- ============================================================================
create or replace package kfg_zip as

  type t_zip_entry is record (
    file_name         varchar2(400),
    compression_method integer,       -- 0 = store, 8 = deflate
    data              blob
  );
  type t_zip_entry_list is table of t_zip_entry;

  -- Osszes fajl kicsomagolasa (kivéve mappakat)
  function extract_all(p_zip in blob) return t_zip_entry_list;

  -- Egy adott fajl kicsomagolasa; kivetelt dob, ha nincs meg
  function extract_file(p_zip in blob, p_file_name in varchar2) return blob;

end kfg_zip;
/
