-- Egyoldalas, zaras-mentes stop_times feltolto (OCI ADB free tier-hez)
-- Ket fazis, kulon blokkban (a dbms_output igy fazisonkent kinyomodik):
--   1) zip letoltese es tarolasa egy staging-sorban (transfer-timeouttal)
--   2) kicsomagolas + konvertalas + FORALL batch-ek (20k)
-- Futtatas:  sql -name <adb-kapcsolat> @scripts/adb_stop_times_load.sql
set serveroutput on size unlimited
set define off

-- staging tabla (a statikus SQL mar forditasidoben latja)
begin execute immediate 'drop table kfg_stage_lob'; exception when others then null; end;
/
create table kfg_stage_lob (id integer primary key, payload blob);

-- ---------------------------------------------------------------------------
-- 1. fazis: letoltes + staging
-- ---------------------------------------------------------------------------
declare
  l_url   varchar2(500);
  l_key   varchar2(200);
  l_http  utl_http.req;
  l_resp  utl_http.resp;
  l_raw   raw(32767);
  l_b     blob;
begin
  l_url := kfg_conf.get_value('URL_GTFS_ZIP');
  l_key := kfg_conf.get_api_key;
  l_url := l_url || case when instr(l_url,'?') > 0 then '&' else '?' end || 'key=' || l_key;
  dbms_output.put_line('FAZIS1: letoltes indul (kulcs maszkolva, '||length(l_url)||' karakteres URL)');
  dbms_lob.createtemporary(l_b, true);
  l_http := utl_http.begin_request(l_url, 'GET');
  utl_http.set_transfer_timeout(l_http, 180);
  l_resp := utl_http.get_response(l_http);
  if l_resp.status_code != 200 then
    raise_application_error(-20901, 'GTFS letoltesi hiba: HTTP '||l_resp.status_code);
  end if;
  begin
    loop
      utl_http.read_raw(l_resp, l_raw, 32767);
      dbms_lob.append(l_b, to_blob(l_raw));
    end loop;
  exception when utl_http.end_of_body then null;
  end;
  utl_http.end_response(l_resp);
  dbms_output.put_line('FAZIS1: letoltve '||dbms_lob.getlength(l_b)||' bajt, tarolas...');
  delete from kfg_stage_lob where id = 1;
  insert into kfg_stage_lob values (1, l_b);
  commit;
  dbms_output.put_line('FAZIS1 KESZ');
end;
/

-- ---------------------------------------------------------------------------
-- 2. fazis: kicsomagolas + darabolt scan + FORALL batch insert
-- ---------------------------------------------------------------------------
declare
  type t_trip_set is table of integer index by varchar2(64);
  l_trips t_trip_set;
  l_b blob; l_c clob;
  l_pos integer := 1; l_len integer;
  -- 2026-11-01: BYTE-biztos chunk (30000 karakter UTF-8 multibyte tartalomnal
  -- atlepte a varchar2(32767) bajtkorlatot, ORA-06502) + O(n) sor-scan
  c_chunk constant integer := 7000;
  l_buf varchar2(32767); l_rest varchar2(32767); l_nl integer; l_off integer;
  l_line varchar2(32767); l_line_no integer := 0;
  l_tid varchar2(64); l_bad integer := 0; l_ins integer := 0; l_anom integer := 0;
  type t_vc is table of varchar2(4000) index by pls_integer;
  type t_num is table of number index by pls_integer;
  b_trip t_vc; b_seq t_num; b_stop t_vc; b_arr t_vc; b_dep t_vc;
  b_arrs t_num; b_deps t_num; b_n integer := 0;
  c_batch constant integer := 20000;

  procedure flush_batch is
  begin
    if b_n = 0 then return; end if;
    forall i in 1 .. b_n
      insert into kfg_st_stop_time (trip_id, stop_sequence, stop_id, arrival_time, departure_time, arrival_secs, departure_secs)
      values (b_trip(i), b_seq(i), b_stop(i), b_arr(i), b_dep(i), b_arrs(i), b_deps(i));
    l_ins := l_ins + b_n;
    b_n := 0;
    b_trip.delete; b_seq.delete; b_stop.delete; b_arr.delete; b_dep.delete; b_arrs.delete; b_deps.delete;
    commit;
    dbms_output.put_line('beszurva eddig: '||l_ins);
  end;
begin
  for r in (select t.trip_id from kfg_st_trip t join kfg_chosen_route c on c.route_id = t.route_id) loop
    l_trips(r.trip_id) := 1;
  end loop;
  dbms_output.put_line('FAZIS2: hash '||l_trips.count);

  select payload into l_b from kfg_stage_lob where id = 1;
  l_b := kfg_zip.extract_file(l_b, 'stop_times.txt');
  dbms_output.put_line('FAZIS2: stop_times kicsomagolva: '||dbms_lob.getlength(l_b)||' bajt');
  dbms_lob.createtemporary(l_c, true);
  declare l_w integer; l_d integer := 1; l_s integer := 1; l_ctx integer := 0;
  begin dbms_lob.converttoclob(l_c, l_b, dbms_lob.lobmaxsize, l_d, l_s, nls_charset_id('AL32UTF8'), l_ctx, l_w); end;
  l_len := dbms_lob.getlength(l_c);
  dbms_output.put_line('FAZIS2: clob '||l_len||' karakter, scan indul');

  while l_pos <= l_len loop
    l_buf := dbms_lob.substr(l_c, least(c_chunk, l_len - l_pos + 1), l_pos);
    l_pos := l_pos + length(l_buf);
    -- LF nelkuli, 2700 karakternel hosszabb maradek = sertett szakasz:
    -- eldobjuk es az elso kovetkezo LF-nel ujraszinkronizalunk
    if length(l_rest) > 2700 then
      l_anom := l_anom + 1;
      dbms_output.put_line('ANOMALIA: '||length(l_rest)||' karakter LF nelkul a '||l_line_no||'. sor utan, eldobva');
      l_rest := null;
    end if;
    l_buf := l_rest || l_buf;
    l_rest := null;
    l_off := 1;
    loop
      l_nl := instr(l_buf, chr(10), l_off);
      exit when l_nl = 0;
      l_line := substr(l_buf, l_off, l_nl - l_off);
      l_off := l_nl + 1;
      l_line_no := l_line_no + 1;
      if l_line_no = 1 then continue; end if;
      l_line := rtrim(l_line, chr(13));
      if l_line is null then continue; end if;
      l_tid := substr(l_line, 1, instr(l_line, ',') - 1);
      if not l_trips.exists(l_tid) then continue; end if;
      declare
        l_cp integer; l_c1 integer;
        l_f5 varchar2(4000); l_f2 varchar2(4000); l_f3 varchar2(4000); l_f4 varchar2(4000);
      begin
        l_c1 := instr(l_line, ',', 1);
        l_cp := instr(l_line, ',', l_c1 + 1);
        l_f2 := substr(l_line, l_c1 + 1, l_cp - l_c1 - 1);
        l_c1 := instr(l_line, ',', l_cp + 1);
        l_f3 := substr(l_line, l_cp + 1, l_c1 - l_cp - 1);
        l_cp := instr(l_line, ',', l_c1 + 1);
        l_f4 := substr(l_line, l_c1 + 1, l_cp - l_c1 - 1);
        l_c1 := instr(l_line, ',', l_cp + 1);
        l_f5 := case when l_c1 > 0 then substr(l_line, l_cp + 1, l_c1 - l_cp - 1) else substr(l_line, l_cp + 1) end;
        b_n := b_n + 1;
        b_trip(b_n) := substr(l_tid, 1, 64);
        b_stop(b_n) := substr(l_f2, 1, 64);
        b_arr(b_n)  := substr(l_f3, 1, 20);
        b_dep(b_n)  := substr(l_f4, 1, 20);
        b_arrs(b_n) := kfg_gtfs_static.gtfs_time_to_secs(l_f3);
        b_deps(b_n) := kfg_gtfs_static.gtfs_time_to_secs(l_f4);
        b_seq(b_n)  := to_number(l_f5 default null on conversion error);
        if b_n >= c_batch then flush_batch; end if;
      exception when others then l_bad := l_bad + 1; end;
    end loop;
    -- a chunk LF nelkuli vege a kovetkezo chunk elejere csuszik at
    l_rest := substr(l_buf, l_off);
  end loop;
  flush_batch;
  dbms_output.put_line('FAZIS2 KESZ: beszurva '||l_ins||' | serult '||l_bad||' | anomalia '||l_anom||' | sorok '||l_line_no);
end;
/
select count(*) as stop_time_sorok from kfg_st_stop_time;
