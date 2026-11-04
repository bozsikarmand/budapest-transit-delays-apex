create or replace package body kfg_gtfs_static as

  -- Forward deklaraciok
  procedure load_stop_times_filtered(p_blob in blob);

  -- --------------------------------------------------------------------------
  -- CSV sor feldarabolasa (idezojelek kezelesevel, "" escape)
  -- --------------------------------------------------------------------------
  function parse_csv_line(p_line in varchar2) return kfg_varchar_list is
    l_fields kfg_varchar_list := kfg_varchar_list();
    l_field  varchar2(32767);
    l_ch     varchar2(1 char);   -- FONTOS: byte-szemantika alatt az ekezetes karakter 2 bajt!
    l_in_q   boolean := false;
  begin
    for i in 1 .. length(p_line) loop
      l_ch := substr(p_line, i, 1);
      if l_in_q then
        if l_ch = '"' then
          if substr(p_line, i + 1, 1) = '"' then
            l_field := l_field || '"';
          else
            l_in_q := false;
          end if;
        else
          l_field := l_field || l_ch;
        end if;
      else
        if l_ch = ',' then
          l_fields.extend; l_fields(l_fields.count) := l_field; l_field := null;
        elsif l_ch = '"' then
          l_in_q := true;
        else
          l_field := l_field || l_ch;
        end if;
      end if;
    end loop;
    l_fields.extend; l_fields(l_fields.count) := l_field;
    return l_fields;
  end parse_csv_line;

  function blob_to_clob(p_blob in blob) return clob is
    l_clob     clob;
    l_w        integer;
    l_dest_off integer := 1;
    l_src_off  integer := 1;
    l_ctx      integer := 0;
  begin
    dbms_lob.createtemporary(l_clob, true);
    dbms_lob.converttoclob(l_clob, p_blob, dbms_lob.lobmaxsize,
                           l_dest_off, l_src_off,
                           nls_charset_id('AL32UTF8'), l_ctx, l_w);
    return l_clob;
  end blob_to_clob;

  -- --------------------------------------------------------------------------
  -- GTFS ido -> masodperc (lehet > 24 ora, pl. "25:30:00" -> 91800)
  -- --------------------------------------------------------------------------
  function gtfs_time_to_secs(p_time in varchar2) return integer is
    l_h integer; l_m integer; l_s integer;
  begin
    if p_time is null or not regexp_like(p_time, '^\d{1,3}:\d{2}:\d{2}$') then
      return null;
    end if;
    l_h := to_number(substr(p_time, 1, instr(p_time, ':') - 1));
    l_m := to_number(substr(p_time, instr(p_time, ':') + 1, 2));
    l_s := to_number(substr(p_time, instr(p_time, ':', 1, 2) + 1, 2));
    return l_h * 3600 + l_m * 60 + l_s;
  end gtfs_time_to_secs;

  -- --------------------------------------------------------------------------
  -- Szam parse tizedesponttal, NLS-tol fuggetlenul
  -- --------------------------------------------------------------------------
  function to_bd(p_val in varchar2) return binary_double is
  begin
    return to_binary_double(replace(p_val, ',', '.') default null on conversion error);
  end to_bd;

  -- --------------------------------------------------------------------------
  -- Fajl sorain iteralo seged (sor-szintu hibaturo: rossz sor kihagyva)
  -- --------------------------------------------------------------------------
  procedure load_file(
    p_blob       in blob,
    p_handler    in varchar2   -- 'ROUTES'|'TRIPS'|'STOPS'|'CALENDAR'|'CAL_DATES'
  ) is
    l_clob  clob;
    l_len   integer;
    l_pos   integer := 1;
    l_eol   integer;
    l_line  varchar2(32767);
    l_f     kfg_varchar_list;
    l_line_no integer := 0;
    l_bad   integer := 0;
    l_first_err varchar2(4000);
  begin
    if p_blob is null then
      return;  -- opcionalis fajl hianyozhat
    end if;
    l_clob := blob_to_clob(p_blob);
    l_len  := dbms_lob.getlength(l_clob);

    while l_pos <= l_len loop
      l_eol := dbms_lob.instr(l_clob, chr(10), l_pos);
      if l_eol = 0 then
        l_eol := l_len + 1;
      end if;
      l_line := dbms_lob.substr(l_clob, least(l_eol - l_pos, 32767), l_pos);
      l_pos  := l_eol + 1;
      l_line := rtrim(l_line, chr(13));
      l_line_no := l_line_no + 1;

      if l_line_no = 1 then
        continue;  -- fejlec kihagyva
      end if;
      if l_line is null then
        continue;
      end if;

      begin
        l_f := parse_csv_line(l_line);
        case p_handler
          when 'ROUTES' then
            -- BKK: agency_id, route_id, route_short_name, route_long_name, route_type, ...
            insert into kfg_st_route (route_id, agency_id, route_short_name, route_long_name, route_type)
            values (l_f(2), l_f(1), l_f(3), l_f(4),
                    to_number(l_f(5) default null on conversion error));
          when 'TRIPS' then
            -- BKK: route_id, trip_id, service_id, trip_headsign, direction_id, block_id, shape_id, ...
            insert into kfg_st_trip (route_id, service_id, trip_id, trip_headsign, direction_id, shape_id)
            values (l_f(1), l_f(3), l_f(2), l_f(4),
                    to_number(l_f(5) default null on conversion error),
                    l_f(7));
          when 'STOPS' then
            -- BKK: stop_id, stop_name, stop_lat, stop_lon, stop_code, ...
            insert into kfg_st_stop (stop_id, stop_name, stop_lat, stop_lon)
            values (l_f(1), l_f(2), to_bd(l_f(3)), to_bd(l_f(4)));
          when 'CALENDAR' then
            insert into kfg_st_calendar (service_id, monday, tuesday, wednesday, thursday,
                                         friday, saturday, sunday, start_date, end_date)
            values (l_f(1),
                    to_number(l_f(2) default null on conversion error),
                    to_number(l_f(3) default null on conversion error),
                    to_number(l_f(4) default null on conversion error),
                    to_number(l_f(5) default null on conversion error),
                    to_number(l_f(6) default null on conversion error),
                    to_number(l_f(7) default null on conversion error),
                    to_number(l_f(8) default null on conversion error),
                    l_f(9), l_f(10));
          when 'CAL_DATES' then
            insert into kfg_st_calendar_dates (service_id, date_str, exception_type)
            values (l_f(1), l_f(2), to_number(l_f(3) default null on conversion error));
        end case;
      exception
        when others then
          l_bad := l_bad + 1;  -- serult sor nem viheti el a betoltest
          if l_first_err is null then
            l_first_err := sqlerrm;
          end if;
      end;
    end loop;
    dbms_lob.freetemporary(l_clob);
    if l_bad > 0 then
      dbms_output.put_line('load_file(' || p_handler || '): ' || l_bad || ' serult sor kihagyva; elso hiba: ' || l_first_err);
    end if;
  end load_file;

  -- --------------------------------------------------------------------------
  -- stop_times betoltese csak a kivalasztott vonalak jarataihoz
  -- Gyorsitas: a trip_id a sor elotagja (az elso vesszoig), igy a ~96%-nyi
  -- erintetlen sorhoz EGYALTALAN nem kell CSV-t parolni, csak egy hash
  -- letezes-ellenorzes. (Az 5M soros fajl soronkenti SQL alapszuresere
  -- tul lassu lenne.)
  -- --------------------------------------------------------------------------
  procedure load_stop_times_filtered(p_blob in blob) is
    type t_trip_set is table of integer index by varchar2(64);
    l_trips  t_trip_set;
    l_clob   clob;
    l_len    integer;
    l_pos    integer := 1;
    l_line   varchar2(32767);
    l_tid    varchar2(64);
    l_f      kfg_varchar_list;
    l_line_no integer := 0;
    l_bad    integer := 0;
    l_ok     integer := 0;
    -- darabos beolvasas: 7k-s chunkok, a sorokat egy puffertartalekbol
    -- folytatjuk (a dbms_lob.instr-os sor-per-sor ciklus a kis CPU-ju
    -- ADB free peldanykon CPU-idokorlatot üthet).
    -- 2026-11-01 javitas (ket hiba):
    --  1) BYTE-biztos chunk: a 30k karakteres chunk UTF-8 multibyte
    --     tartalomnal atlepte a varchar2(32767) bajtkorlatot es
    --     ORA-06502-vel eldobta a betoltest (~16%-nal, a BKK feedben
    --     ~5% a nem-ASCII arany). 7000 karakter * 4 bajt = 28000 < 32767.
    --  2) O(n) sor-scan: az eredeti ciklus soronkent ujramasolta a
    --     maradek buffert (substr(l_buf, l_nl+1)) - a 435M karakteres
    --     stop_times-on ez ~1 milliard karaktermuvelet volt, az 0,2 ECPU-s
    --     ADB free peldanykon ORAKIG futhatott. A futo offset (l_off)
    --     egyetlen athaladast csinal.
    c_chunk  constant integer := 7000;
    l_buf    varchar2(32767);
    l_rest   varchar2(32767);
    l_nl     integer;
    l_off    integer;
  begin
    for r in (
      select t.trip_id
      from kfg_st_trip t
      join kfg_chosen_route c on c.route_id = t.route_id
    ) loop
      l_trips(r.trip_id) := 1;
    end loop;

    l_clob := blob_to_clob(p_blob);
    l_len  := dbms_lob.getlength(l_clob);

    while l_pos <= l_len loop
      l_buf  := dbms_lob.substr(l_clob, least(c_chunk, l_len - l_pos + 1), l_pos);
      l_pos  := l_pos + length(l_buf);
      -- LF nelkuli, 2700 karakternel hosszabb maradek = sertett szakasz:
      -- eldobjuk es az elso kovetkezo LF-nel ujraszinkronizalunk (a valodi
      -- GTFS-sorok joval rovidebbek, adatvesztes nincs)
      if length(l_rest) > 2700 then
        dbms_output.put_line('load_stop_times_filtered: figyelmeztetes - ' ||
          length(l_rest) || ' karakter LF nelkul a ' || l_line_no ||
          '. sor utan, eldobva, ujraszinkron');
        l_rest := null;
      end if;
      l_buf  := l_rest || l_buf;
      l_rest := null;
      l_off  := 1;
      loop
        l_nl := instr(l_buf, chr(10), l_off);
        exit when l_nl = 0;
        l_line := substr(l_buf, l_off, l_nl - l_off);
        l_off  := l_nl + 1;
        l_line_no := l_line_no + 1;
        if l_line_no = 1 then
          continue;  -- fejlec
        end if;
        l_line := rtrim(l_line, chr(13));
        if l_line is null then
          continue;
        end if;

        -- elotag-ellenorzes parse nelkul
        l_tid := substr(l_line, 1, instr(l_line, ',') - 1);
        if not l_trips.exists(l_tid) then
          continue;
        end if;

        begin
          l_f := parse_csv_line(l_line);
          -- BKK: trip_id, stop_id, arrival_time, departure_time, stop_sequence, ...
          insert into kfg_st_stop_time (
            trip_id, stop_sequence, stop_id,
            arrival_time, departure_time, arrival_secs, departure_secs)
          values (
            l_f(1),
            to_number(l_f(5) default null on conversion error),
            l_f(2), l_f(3), l_f(4),
            gtfs_time_to_secs(l_f(3)), gtfs_time_to_secs(l_f(4)));
          l_ok := l_ok + 1;
        exception
          when others then
            l_bad := l_bad + 1;
        end;
      end loop;
      -- a chunk LF nelkuli vege a kovetkezo chunk elejere csuszik at
      l_rest := substr(l_buf, l_off);
    end loop;
    dbms_lob.freetemporary(l_clob);
    dbms_output.put_line('load_stop_times_filtered: ' || l_ok || ' sor beillesztve, ' || l_bad || ' kihagyva');
    -- csendes nulla tilott: ha a szuro egyaltalan nem talalt part, az bug,
    -- nem "ures nap" - mostanig ilyenkor a betoltes sikeresnek latszott
    if l_ok = 0 then
      raise_application_error(-20901,
        'stop_times: egy sor sem illesztheto be (ures a szurt trip-halmaz vagy tomeges FK/attrhiba)');
    end if;
  end load_stop_times_filtered;

  -- --------------------------------------------------------------------------
  -- Fo belepesi pont: egy GTFS_ZIP nyers sor feldolgozasa
  -- --------------------------------------------------------------------------
  procedure load_from_raw(p_raw_id in integer) is
    l_raw     kfg_rt_raw%rowtype;
    l_dummy   varchar2(100);
    l_zip     blob;
    l_routes  blob; l_trips blob; l_stops blob; l_stimes blob;
    l_cal     blob; l_caldates blob; l_feedinfo blob;
    l_version varchar2(64);
    l_f       kfg_varchar_list;
    l_n_routes integer; l_n_trips integer; l_n_stops integer; l_n_stimes integer;
    l_errm    varchar2(4000);
  begin
    -- Auto-parallel tiltasa: a medium szolgaltatas AUTO fokuszaba allithatja a
    -- nagy delete/insert utasitasokat, a slave-ok pedig az ADB free 0,2 ECPU-n
    -- PS-enqueue eheztetest es testverzar-deadlockot (ORA-12860) okoznak -
    -- a 2026-10-19-i beragadt toltot ez okozta. (A parallel_degree_policy
    -- szintje ADB-n nem allithato sessionbol - ORA-01031 -, ezert a disable
    -- utasitasok + NOPARALLEL hintek a hordozhato ut.)
    begin execute immediate 'alter session disable parallel dml';
    exception when others then null; end;
    begin execute immediate 'alter session disable parallel query';
    exception when others then null; end;
    -- Atfedes-vedelem: a statikus toltot csak a fetch_static job hivja (a
    -- perces parse job nem erinti a GTFS_ZIP-et), ezert a sajat zarunkat
    -- hasznaljuk - a LOCK_PARSE-t a perces parse job tartja sokat, amitol
    -- kis CPU-n (pl. ADB free) a betoltes szinte mindig elvesztene a versenyt
    select value into l_dummy
    from kfg_config
    where key = 'LOCK_FETCH_STATIC'
    for update skip locked;
    select * into l_raw from kfg_rt_raw where raw_id = p_raw_id for update;
    if l_raw.parse_status != 'NEW' then
      commit;
      return;
    end if;
    l_zip := l_raw.payload;

    -- Kicsomagolas (opcionalis fajlok hianya nem hiba)
    l_routes   := kfg_zip.extract_file(l_zip, 'routes.txt');
    l_trips    := kfg_zip.extract_file(l_zip, 'trips.txt');
    l_stops    := kfg_zip.extract_file(l_zip, 'stops.txt');
    l_stimes   := kfg_zip.extract_file(l_zip, 'stop_times.txt');
    begin l_cal      := kfg_zip.extract_file(l_zip, 'calendar.txt');       exception when others then null; end;
    begin l_caldates := kfg_zip.extract_file(l_zip, 'calendar_dates.txt'); exception when others then null; end;
    begin l_feedinfo := kfg_zip.extract_file(l_zip, 'feed_info.txt');      exception when others then null; end;

    -- feed_version: a feed_info elso ADATSoranak 7. oszlopa (a fejlecet atugorva)
    if l_feedinfo is not null then
      declare
        l_clob  clob; l_len integer; l_eol integer;
        l_start integer; l_eol2 integer;
      begin
        l_clob := blob_to_clob(l_feedinfo);
        l_len  := dbms_lob.getlength(l_clob);
        l_eol  := dbms_lob.instr(l_clob, chr(10), 1);   -- fejlec vege
        if l_eol > 0 and l_eol < l_len then
          l_start := l_eol + 1;
          l_eol2  := dbms_lob.instr(l_clob, chr(10), l_start);
          l_f := parse_csv_line(rtrim(dbms_lob.substr(l_clob,
                   least(case when l_eol2 > 0 then l_eol2 - l_start
                              else l_len - l_start + 1 end, 32767), l_start), chr(13)));
        end if;
        -- BKK feed_info: feed_id, feed_publisher_name, feed_publisher_url, feed_lang,
        --                 feed_start_date, feed_end_date, feed_version
        if l_f.count >= 7 then l_version := l_f(7); end if;
        dbms_lob.freetemporary(l_clob);
      end;
    end if;

    -- Regi torlese (child -> parent), igy a betoltes ujrafuttathato
    delete /*+ noparallel(kfg_st_stop_time) */  from kfg_st_stop_time;
    delete /*+ noparallel(kfg_st_trip) */       from kfg_st_trip;
    delete /*+ noparallel(kfg_st_stop) */       from kfg_st_stop;
    delete /*+ noparallel(kfg_st_route) */      from kfg_st_route;
    delete /*+ noparallel(kfg_st_calendar_dates) */ from kfg_st_calendar_dates;
    delete /*+ noparallel(kfg_st_calendar) */   from kfg_st_calendar;

    load_file(l_routes,   'ROUTES');
    load_file(l_trips,    'TRIPS');
    load_file(l_stops,    'STOPS');
    load_file(l_cal,      'CALENDAR');
    load_file(l_caldates, 'CAL_DATES');
    -- koztes commit: igy a perces parse job (amely a kfg_st_trip-et olvassa
    -- a trip-feloldashoz) nem var sokaig a zarokra, es a deadlock-ablak
    -- (ORa-12860 a kis CPU-ju ADB free peldanyokon) jelentosen csokken
    commit;
    -- Chosen route feloldas a stop_times szures ELOTT: az elso telepiteskor
    -- meg NULL volt a route_id, igy a szuro ures halmazra futott es a
    -- stop_times csendben 0 soros maradt (2026-10-19-i bug)
    merge into kfg_chosen_route c
    using (
      select short_name, route_id from (
        select r.route_short_name as short_name, r.route_id,
               count(t.trip_id) as trip_db,
               row_number() over (partition by r.route_short_name
                                  order by count(t.trip_id) desc) as rn
        from kfg_st_route r
        left join kfg_st_trip t on t.route_id = r.route_id
        group by r.route_short_name, r.route_id
      ) where rn = 1
    ) s
    on (c.route_short_name = s.short_name)
    when matched then update set c.route_id = s.route_id;

    load_stop_times_filtered(l_stimes);
    commit;

    -- a tervezett-jaratszam aggregatum ujraepitese az uj menetrend alapjan
    -- (az orankenti build_missing_trips a kfg_agg_scheduled-bol dolgozik)
    begin
      kfg_metrics.build_scheduled;
    exception when others then
      null;  -- nem kritikus: az ejszakai teljes build ugyis megcsinalja
    end;

    select count(*) into l_n_routes from kfg_st_route;
    select count(*) into l_n_trips  from kfg_st_trip;
    select count(*) into l_n_stops  from kfg_st_stop;
    select count(*) into l_n_stimes from kfg_st_stop_time;

    insert into kfg_gtfs_load (raw_id, feed_version, payload_sha256)
    values (p_raw_id, l_version, dbms_crypto.hash(l_raw.payload, dbms_crypto.HASH_SH256));

    update kfg_rt_raw
    set parse_status = 'OK', parsed_at = systimestamp,
        entities_count = l_n_routes + l_n_trips + l_n_stops + l_n_stimes,
        error_msg = 'routes:' || l_n_routes || ' trips:' || l_n_trips ||
                    ' stops:' || l_n_stops || ' stop_times:' || l_n_stimes
    where raw_id = p_raw_id;
    commit;
  exception
    when others then
      rollback;
      l_errm := sqlerrm;
      if sqlcode in (-60, -12860) then
        -- deadlock: a raw NEW marad, a kovetkezo (napi) futas ujraprobalkozik;
        -- az ERROR vegleges allapot lenne, a retry viszont gyogyithato
        begin
          update kfg_rt_raw
          set error_msg = substr('GTFS betoltesi halasztva (deadlock, ujraprobalva lesz): ' || l_errm, 1, 4000)
          where raw_id = p_raw_id and parse_status = 'NEW';
          commit;
        exception when others then rollback;
        end;
      else
        begin
          update kfg_rt_raw
          set parse_status = 'ERROR', parsed_at = systimestamp,
              error_msg = substr('GTFS betoltesi hiba: ' || l_errm, 1, 4000)
          where raw_id = p_raw_id and parse_status = 'NEW';
          commit;
        exception when others then rollback;
        end;
      end if;
  end load_from_raw;

end kfg_gtfs_static;
/
