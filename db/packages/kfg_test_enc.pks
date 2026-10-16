-- ============================================================================
-- kfg_test_enc.pks - Minimalis protobuf ENCODER teszteleshez
-- Csak a tesztekben hasznaljuk: szintetikus, valos feedet imitalo
-- byte-folyamokat epitunk vele, es ellenorizzuk a dekodert.
-- ============================================================================
create or replace package kfg_test_enc as

  function varint(p_n in number) return raw;
  function key(p_field in integer, p_wire in integer) return raw;

  function f_varint(p_field in integer, p_n in number) return raw;
  function f_string(p_field in integer, p_str in varchar2) return raw;
  function f_float(p_field in integer, p_val in binary_float) return raw;
  function f_double(p_field in integer, p_val in binary_double) return raw;
  function f_msg(p_field in integer, p_payload in raw) return raw;

  function to_blob(p_raw in raw) return blob;

end kfg_test_enc;
/
