create or replace package body kfg_test_enc as

  function varint(p_n in number) return raw is
    l_n    number := floor(p_n);
    l_out  raw(32767) := hextoraw('');
    l_byte integer;
  begin
    if l_n < 0 then
      raise_application_error(-20901, 'encoder: negativ varint nem tamogatott');
    end if;
    loop
      l_byte := mod(l_n, 128);
      l_n    := floor(l_n / 128);
      if l_n > 0 then
        l_byte := l_byte + 128;  -- folytatas-bit
      end if;
      l_out := l_out || hextoraw(to_char(l_byte, 'fm0X'));
      exit when l_n = 0;
    end loop;
    return l_out;
  end varint;

  function key(p_field in integer, p_wire in integer) return raw is
  begin
    return varint(p_field * 8 + p_wire);
  end key;

  function f_varint(p_field in integer, p_n in number) return raw is
  begin
    return key(p_field, 0) || varint(p_n);
  end f_varint;

  function f_string(p_field in integer, p_str in varchar2) return raw is
    l_raw raw(32767);
  begin
    if p_str is null then
      return null;
    end if;
    l_raw := utl_i18n.string_to_raw(p_str, 'AL32UTF8');
    return key(p_field, 2) || varint(utl_raw.length(l_raw)) || l_raw;
  end f_string;

  function f_float(p_field in integer, p_val in binary_float) return raw is
  begin
    return key(p_field, 5) || utl_raw.cast_from_binary_float(p_val, utl_raw.little_endian);
  end f_float;

  function f_double(p_field in integer, p_val in binary_double) return raw is
  begin
    return key(p_field, 1) || utl_raw.cast_from_binary_double(p_val, utl_raw.little_endian);
  end f_double;

  function f_msg(p_field in integer, p_payload in raw) return raw is
  begin
    if p_payload is null then
      return null;
    end if;
    return key(p_field, 2) || varint(utl_raw.length(p_payload)) || p_payload;
  end f_msg;

  function to_blob(p_raw in raw) return blob is
    l_blob blob;
  begin
    dbms_lob.createtemporary(l_blob, true);
    dbms_lob.writeappend(l_blob, utl_raw.length(p_raw), p_raw);
    return l_blob;
  end to_blob;

end kfg_test_enc;
/
