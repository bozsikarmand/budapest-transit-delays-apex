-- Egyoldalas, zaras-mentes stop_times feltolto (OCI ADB free tier-hez)
-- Miert letezik: a csomagos kfg_gtfs_static.load_from_raw ORA-12860 dead-
-- lockot kap a perces jobokkal versenyzesben a 0,2 ECPU-os free instance-on.
-- Ez a script FOR UPDATE nelkul, czupan INSERT-et csinal, igy nem utkozik.
-- Futtatas:  sql -name <adb-kapcsolat> @scripts/adb_stop_times_load.sql
set serveroutput on size unlimited
set define off
declare
  type t_trip_set is table of integer index by varchar2(64);
  l_trips t_trip_set;
  l_b blob; l_c clob;
  l_pos integer := 1; l_len integer;
  c_chunk constant integer := 30000;
  l_buf varchar2(32767); l_rest varchar2(32767); l_nl integer;
  l_line varchar2(32767); l_line_no integer := 0;
  l_tid varchar2(64); l_bad integer := 0; l_ins integer := 0;
  type t_f is table of varchar2(4000) index by pls_integer;
  l_f t_f; l_p integer; l_cpos integer;
begin
  for r in (select t.trip_id from kfg_st_trip t join kfg_chosen_route c on c.route_id = t.route_id) loop
    l_trips(r.trip_id) := 1;
  end loop;
  dbms_output.put_line('hash: '||l_trips.count);

  select payload into l_b from kfg_rt_raw where feed_type='GTFS_ZIP' order by raw_id desc fetch first 1 rows only;
  l_b := kfg_zip.extract_file(l_b, 'stop_times.txt');
  dbms_lob.createtemporary(l_c, true);
  declare l_w integer; l_d integer := 1; l_s integer := 1; l_ctx integer := 0;
  begin dbms_lob.converttoclob(l_c, l_b, dbms_lob.lobmaxsize, l_d, l_s, nls_charset_id('AL32UTF8'), l_ctx, l_w); end;
  l_len := dbms_lob.getlength(l_c);
  dbms_output.put_line('clob: '||l_len);

  while l_pos <= l_len loop
    l_buf := dbms_lob.substr(l_c, least(c_chunk, l_len - l_pos + 1), l_pos);
    l_pos := l_pos + length(l_buf);
    l_buf := l_rest || l_buf;
    l_rest := null;
    loop
      l_nl := instr(l_buf, chr(10));
      if l_nl = 0 then l_rest := l_buf; exit; end if;
      l_line := substr(l_buf, 1, l_nl - 1);
      l_buf := substr(l_buf, l_nl + 1);
      l_line_no := l_line_no + 1;
      if l_line_no = 1 then continue; end if;
      l_line := rtrim(l_line, chr(13));
      if l_line is null then continue; end if;
      l_tid := substr(l_line, 1, instr(l_line, ',') - 1);
      if not l_trips.exists(l_tid) then continue; end if;
      begin
        l_f.delete; l_p := 1; l_cpos := 0;
        loop
          l_cpos := instr(l_line, ',', l_p);
          if l_cpos = 0 then
            l_f(l_f.count + 1) := substr(l_line, l_p);
            exit;
          end if;
          l_f(l_f.count + 1) := substr(l_line, l_p, l_cpos - l_p);
          l_p := l_cpos + 1;
        end loop;
        insert into kfg_st_stop_time (trip_id, stop_sequence, stop_id, arrival_time, departure_time, arrival_secs, departure_secs)
        values (l_f(1), to_number(l_f(5) default null on conversion error), l_f(2), l_f(3), l_f(4),
                kfg_gtfs_static.gtfs_time_to_secs(l_f(3)), kfg_gtfs_static.gtfs_time_to_secs(l_f(4)));
        l_ins := l_ins + 1;
        if mod(l_ins, 50000) = 0 then commit; end if;
      exception when others then l_bad := l_bad + 1; end;
    end loop;
  end loop;
  commit;
  dbms_output.put_line('beszurva: '||l_ins||' | serult: '||l_bad);
end;
/
select count(*) as stop_time_sorok from kfg_st_stop_time;
