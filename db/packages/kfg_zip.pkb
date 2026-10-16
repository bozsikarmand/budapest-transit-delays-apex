create or replace package body kfg_zip as

  c_eocd_sig constant raw(4) := hextoraw('504B0506');  -- End Of Central Directory
  c_cd_sig   constant raw(4) := hextoraw('504B0102');  -- Central Directory header

  function raw2int(p_raw in raw) return integer is
    -- little-endian bajtsorrend -> number (max 4 bajt)
    l_val number := 0;
  begin
    for i in reverse 1 .. utl_raw.length(p_raw) loop
      l_val := l_val * 256 +
               utl_raw.cast_to_binary_integer(utl_raw.substr(p_raw, i, 1));
    end loop;
    return l_val;
  end raw2int;

  function find_eocd(p_zip in blob) return integer is
    -- EOCD 0-alapu offset visszaadasa, vagy -1
    l_len   integer := dbms_lob.getlength(p_zip);
    l_pos   integer;
    l_chunk raw(32767);
  begin
    l_pos := greatest(l_len - 66000, 0);
    while l_pos < l_len loop
      declare
        l_from integer := l_pos + 1;
        l_n    integer := least(32000, l_len - l_pos);
      begin
        l_chunk := dbms_lob.substr(p_zip, l_n, l_from);
        for i in reverse 1 .. utl_raw.length(l_chunk) - 21 loop
          if utl_raw.substr(l_chunk, i, 4) = c_eocd_sig then
            return l_pos + i - 1;
          end if;
        end loop;
      end;
      l_pos := l_pos + 32000 - 22;  -- atfedes, hogy a darabok hataran se csuszjon el
    end loop;
    return -1;
  end find_eocd;

  function file_list(p_zip in blob) return kfg_varchar_list is
    l_files kfg_varchar_list := kfg_varchar_list();
    l_eocd  integer;
    l_cd_off integer;
    l_cd_cnt integer;
    l_pos   integer;
    l_nlen  integer;
    l_elen  integer;
    l_clen  integer;
    l_name  varchar2(400);
  begin
    if p_zip is null or dbms_lob.getlength(p_zip) < 22 then
      raise_application_error(-20303, 'ZIP: ures vagy tul kicsi input (nem ZIP?)');
    end if;
    l_eocd := find_eocd(p_zip);
    if l_eocd < 0 then
      raise_application_error(-20303, 'ZIP: End Of Central Directory nem talalhato (nem ZIP?)');
    end if;
    l_cd_off := raw2int(dbms_lob.substr(p_zip, 4, l_eocd + 17));
    l_cd_cnt := raw2int(dbms_lob.substr(p_zip, 2, l_eocd + 11));

    l_pos := l_cd_off;
    for i in 1 .. l_cd_cnt loop
      if dbms_lob.substr(p_zip, 4, l_pos + 1) != c_cd_sig then
        raise_application_error(-20304, 'ZIP: serult central directory a(z) ' || i || '. bejegyzesnel');
      end if;
      l_nlen := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 29));
      l_elen := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 31));
      l_clen := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 33));
      l_name := utl_raw.cast_to_varchar2(dbms_lob.substr(p_zip, l_nlen, l_pos + 47));
      if l_name is not null and substr(l_name, -1) != '/' then
        l_files.extend;
        l_files(l_files.count) := l_name;
      end if;
      l_pos := l_pos + 46 + l_nlen + l_elen + l_clen;
    end loop;
    return l_files;
  end file_list;

  function extract_file(p_zip in blob, p_file_name in varchar2) return blob is
    l_data blob;
  begin
    l_data := apex_zip.get_file_content(p_zipped_blob => p_zip, p_file_name => p_file_name);
    return l_data;
  exception
    when no_data_found then
      raise_application_error(-20305, 'ZIP: fajl nem talalhato: ' || p_file_name);
    when others then
      if sqlcode between -20301 and -20305 then
        raise;
      end if;
      raise_application_error(-20303, 'ZIP: serult vagy nem tamogatott archivum');
  end extract_file;

end kfg_zip;
/
