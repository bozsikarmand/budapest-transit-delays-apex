create or replace package body kfg_zip as

  c_eocd_sig  constant raw(4) := hextoraw('504B0506');  -- End Of Central Directory
  c_cd_sig    constant raw(4) := hextoraw('504B0102');  -- Central Directory header
  c_lfh_sig   constant raw(4) := hextoraw('504B0304');  -- Local File Header

  function raw2int(p_raw in raw) return integer is
    -- little-endian bajtsorrend -> number (max 4 bajt)
    l_val number := 0;
  begin
    for i in reverse 1 .. utl_raw.length(p_raw) loop
      l_val := l_val * 256 +
               utl_raw.cast_to_binary_integer(utl_raw.substr(p_raw, 1, i));
    end loop;
    return l_val;
  end raw2int;

  function find_eocd(p_zip in blob) return integer is
    -- EOCD offset visszaadasa (0-tol), vagy -1
    l_len   integer := dbms_lob.getlength(p_zip);
    l_pos   integer;
    l_chunk raw(32767);
  begin
    -- Az EOCD az utolso 22 + legfeljebb 65535 bajtban van; 32K-s darabokban
    -- visszafele keresunk (egyszeruseg kedveert darabonkent vizsgalva).
    l_pos := greatest(l_len - 66000, 0);
    while l_pos < l_len loop
      declare
        l_from integer := l_pos + 1;
        l_n    integer := least(32000, l_len - l_pos);
      begin
        l_chunk := dbms_lob.substr(p_zip, l_n, l_from);
        for i in reverse 1 .. utl_raw.length(l_chunk) - 21 loop
          if utl_raw.substr(l_chunk, 4, i) = c_eocd_sig then
            return l_pos + i - 1;  -- 0-alapú offset
          end if;
        end loop;
      end;
      l_pos := l_pos + 32000 - 22;  -- átfedés, hogy a darabok hataran se csuszjon el
    end loop;
    return -1;
  end find_eocd;

  function inflate(p_data in raw) return blob is
    -- raw deflate -> zlib (RFC1950) fejlec prefixszel -> utl_compress
    l_in  blob;
    l_out blob;
  begin
    dbms_lob.createtemporary(l_in, true);
    dbms_lob.writeappend(l_in, 2, hextoraw('789C'));  -- zlib fejlec (FCHECK ertelmes)
    dbms_lob.writeappend(l_in, utl_raw.length(p_data), p_data);
    l_out := utl_compress.lz_uncompress(l_in);
    dbms_lob.freetemporary(l_in);
    return l_out;
  end inflate;

  function extract_entry(
    p_zip       in blob,
    p_lfh_off   in integer,   -- 0-alapú offset a local file headerre
    p_method    in integer,
    p_comp_size in integer
  ) return blob is
    l_name_len integer;
    l_extra_len integer;
    l_data_off integer;  -- 0-alapú
    l_raw raw(32767);
    l_buf blob;
  begin
    if dbms_lob.substr(p_zip, 4, p_lfh_off + 1) != c_lfh_sig then
      raise_application_error(-20301, 'ZIP: serult local file header');
    end if;
    l_name_len  := raw2int(dbms_lob.substr(p_zip, 2, p_lfh_off + 27));
    l_extra_len := raw2int(dbms_lob.substr(p_zip, 2, p_lfh_off + 29));
    l_data_off  := p_lfh_off + 30 + l_name_len + l_extra_len;

    if p_method = 0 then
      dbms_lob.createtemporary(l_buf, true);
      if p_comp_size > 0 then
        dbms_lob.writeappend(l_buf, p_comp_size, dbms_lob.substr(p_zip, p_comp_size, l_data_off + 1));
      end if;
      return l_buf;
    elsif p_method = 8 then
      -- osszefuzott darabokbol egy raw deflate folyam
      dbms_lob.createtemporary(l_buf, true);
      declare
        l_left integer := p_comp_size;
        l_pos  integer := l_data_off;
      begin
        while l_left > 0 loop
          declare
            l_n integer := least(32767, l_left);
          begin
            l_raw := dbms_lob.substr(p_zip, l_n, l_pos + 1);
            dbms_lob.writeappend(l_buf, l_n, l_raw);
            l_pos  := l_pos + l_n;
            l_left := l_left - l_n;
          end;
        end loop;
      end;
      declare
        l_out blob;
      begin
        l_out := inflate(l_buf);
        dbms_lob.freetemporary(l_buf);
        return l_out;
      end;
    else
      raise_application_error(-20302, 'ZIP: nem tamogatott tomoritesi modszer: ' || p_method);
    end if;
  end extract_entry;

  function extract_all(p_zip in blob) return t_zip_entry_list is
    l_entries t_zip_entry_list := t_zip_entry_list();
    l_eocd    integer;
    l_cd_off  integer;
    l_cd_cnt  integer;
    l_pos     integer;
    l_method  integer;
    l_csize   integer;
    l_nlen    integer;
    l_elen    integer;
    l_clen    integer;
    l_lfh_off integer;
    l_name    varchar2(400);
  begin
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
      l_method  := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 11));
      l_csize   := raw2int(dbms_lob.substr(p_zip, 4, l_pos + 21));
      l_nlen    := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 29));
      l_elen    := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 31));
      l_clen    := raw2int(dbms_lob.substr(p_zip, 2, l_pos + 33));
      l_lfh_off := raw2int(dbms_lob.substr(p_zip, 4, l_pos + 43));
      l_name    := utl_raw.cast_to_varchar2(dbms_lob.substr(p_zip, l_nlen, l_pos + 47));

      if l_name is not null and substr(l_name, -1) != '/' then  -- mappa kihagyasa
        l_entries.extend;
        l_entries(l_entries.count).file_name := l_name;
        l_entries(l_entries.count).compression_method := l_method;
        l_entries(l_entries.count).data :=
          extract_entry(p_zip => p_zip, p_lfh_off => l_lfh_off,
                        p_method => l_method, p_comp_size => l_csize);
      end if;
      l_pos := l_pos + 46 + l_nlen + l_elen + l_clen;
    end loop;
    return l_entries;
  end extract_all;

  function extract_file(p_zip in blob, p_file_name in varchar2) return blob is
    l_entries t_zip_entry_list;
  begin
    l_entries := extract_all(p_zip);
    for i in 1 .. l_entries.count loop
      if lower(l_entries(i).file_name) = lower(p_file_name) then
        return l_entries(i).data;
      end if;
    end loop;
    raise_application_error(-20305, 'ZIP: fajl nem talalhato: ' || p_file_name);
  end extract_file;

end kfg_zip;
/
