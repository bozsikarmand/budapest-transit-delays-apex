set define off
create or replace package body kfg_fetch as

  -- --------------------------------------------------------------------------
  -- Belső: atfedes-vedelmi zarolas. A kfg_config-ban LOCK_* sorokon
  -- select ... for update skip locked: ha az elozo futas meg tart, false.
  -- (A sorokat a seed/config.sql hozza letre.)
  -- --------------------------------------------------------------------------
  function try_lock(p_name in varchar2) return boolean is
    cursor c_lock is
      select value from kfg_config
      where key = 'LOCK_' || upper(p_name)
      for update skip locked;
    l_val varchar2(100);
  begin
    open c_lock;
    fetch c_lock into l_val;
    if c_lock%found then
      close c_lock;
      return true;
    end if;
    close c_lock;
    return false;
  end try_lock;

  -- --------------------------------------------------------------------------
  -- Belső: nyers HTTP GET. A válasz BLOB-ját és a statuszt adja vissza;
  -- a hívó minden hibát naplóz. A kulcsos URL SOHA nem kerül logba.
  -- --------------------------------------------------------------------------
  procedure http_get(p_url in varchar2, p_blob out nocopy blob, p_status out integer) is
    l_req   utl_http.req;
    l_resp  utl_http.resp;
    l_raw   raw(32767);
    l_buf   blob;
  begin
    dbms_lob.createtemporary(l_buf, true);
    l_req := utl_http.begin_request(p_url, 'GET', 'HTTP/1.1');
    utl_http.set_header(l_req, 'Accept', '*/*');
    utl_http.set_transfer_timeout(l_req, 20);
    l_resp := utl_http.get_response(l_req);
    p_status := l_resp.status_code;
    if p_status = 200 then
      begin
        loop
          utl_http.read_raw(l_resp, l_raw, 32767);
          exit when utl_raw.length(l_raw) = 0;
          dbms_lob.writeappend(l_buf, utl_raw.length(l_raw), l_raw);
        end loop;
      exception
        when utl_http.end_of_body then null;
      end;
    end if;
    utl_http.end_response(l_resp);
    p_blob := l_buf;
  exception
    when others then
      begin utl_http.end_response(l_resp); exception when others then null; end;
      if dbms_lob.istemporary(l_buf) = 1 then
        dbms_lob.freetemporary(l_buf);
      end if;
      raise;
  end http_get;

  -- --------------------------------------------------------------------------
  -- Belső: feed header timestamp kinyerése deduplikáláshoz
  -- --------------------------------------------------------------------------
  function extract_feed_timestamp(p_blob in blob) return integer is
    l_top kfg_proto_field_list;
    l_hdr kfg_proto_field_list;
  begin
    l_top := kfg_gtfs_rt.parse_fields(p_blob);
    l_hdr := kfg_gtfs_rt.parse_fields(kfg_gtfs_rt.f_blob(l_top, 1));
    return kfg_gtfs_rt.f_varint(l_hdr, 3);
  exception
    when others then return null;
  end extract_feed_timestamp;

  -- --------------------------------------------------------------------------
  -- Egy RT feed letöltése es nyers mentese.
  -- --------------------------------------------------------------------------
  procedure fetch_rt_feed(p_feed_type in varchar2) is
    l_url      varchar2(1000);
    l_blob     blob := null;
    l_status   integer := null;
    l_feed_ts  integer := null;
    l_bytes    integer := null;
    l_dup      integer;
    l_err      varchar2(4000);
    l_errm     varchar2(4000);
  begin
    l_url := kfg_conf.feed_url(p_feed_type);
    begin
      http_get(l_url || '?' || kfg_conf.get_value('API_KEY_PARAM') || '='
               || kfg_conf.get_api_key, l_blob, l_status);
      if l_status = 200 then
        l_feed_ts := extract_feed_timestamp(l_blob);
        l_bytes   := dbms_lob.getlength(l_blob);
      else
        l_err := 'HTTP ' || l_status;
      end if;
    exception
      when others then
        l_errm := sqlerrm;
        l_err := substr('HTTP/SSL hiba: ' || l_errm, 1, 4000);
        -- kulcsbiztonsag: a hibaszoveg soha nem tartalmazhat URL-t vagy kulcsot;
        -- az UTL_HTTP alap SQLERRM ezeket nem tartalmazza.
    end;

    if l_err is null and l_feed_ts is not null then
      -- Duplikatum-ellenorzes: mar van ilyen (feed_type, feed_timestamp)?
      select count(*) into l_dup
      from kfg_rt_raw
      where feed_type = p_feed_type
        and feed_timestamp = l_feed_ts
        and parse_status <> 'DUPLICATE';

      if l_dup > 0 then
        insert into kfg_rt_raw (feed_type, http_status, feed_timestamp, parse_status)
        values (p_feed_type, l_status, l_feed_ts, 'DUPLICATE');
        commit;
        return;
      end if;
    end if;

    insert into kfg_rt_raw (
      feed_type, fetched_at, http_status, feed_timestamp, payload, payload_bytes,
      error_msg, parse_status
    ) values (
      p_feed_type, cast(sys_extract_utc(systimestamp) as timestamp), l_status, l_feed_ts, l_blob, l_bytes,
      l_err,
      case when l_err is not null then 'ERROR'
           when l_feed_ts is null then 'ERROR'
           else 'NEW' end
    );
    commit;
  exception
    when others then
      -- Utolsó vedelem: a fetch SOHA nem dobja vissza a hibát a schedulernek.
      l_errm := sqlerrm;
      begin
        insert into kfg_rt_raw (feed_type, fetched_at, http_status, error_msg, parse_status)
        values (p_feed_type, cast(sys_extract_utc(systimestamp) as timestamp), l_status,
                substr('Váratlan fetch hiba: ' || l_errm, 1, 4000), 'ERROR');
        commit;
      exception when others then
        rollback; -- az adatbazis maga sérült/hozzáférhetetlen: nincs mit naplózni
      end;
  end fetch_rt_feed;

  -- --------------------------------------------------------------------------
  -- Statikus GTFS zip letöltése
  -- --------------------------------------------------------------------------
  procedure fetch_static_gtfs is
    l_url    varchar2(1000);
    l_blob   blob := null;
    l_bytes  integer := null;
    l_status integer := null;
    l_err    varchar2(4000);
    l_errm   varchar2(4000);
  begin
    l_url := kfg_conf.feed_url(c_feed_gtfs_zip);
    begin
      http_get(l_url, l_blob, l_status);
      if l_status = 200 then
        l_bytes := dbms_lob.getlength(l_blob);
      else
        l_err := 'HTTP ' || l_status;
      end if;
    exception
      when others then
        l_errm := sqlerrm;
        l_err := substr('HTTP/SSL hiba: ' || l_errm, 1, 4000);
    end;

    insert into kfg_rt_raw (
      feed_type, fetched_at, http_status, payload, payload_bytes, error_msg, parse_status
    ) values (
      c_feed_gtfs_zip, cast(sys_extract_utc(systimestamp) as timestamp), l_status, l_blob, l_bytes, l_err,
      case when l_err is not null then 'ERROR' else 'NEW' end
    );
    commit;
  exception
    when others then
      l_errm := sqlerrm;
      begin
        insert into kfg_rt_raw (feed_type, fetched_at, http_status, error_msg, parse_status)
        values (c_feed_gtfs_zip, cast(sys_extract_utc(systimestamp) as timestamp), l_status,
                substr('Váratlan fetch hiba: ' || l_errm, 1, 4000), 'ERROR');
        commit;
      exception when others then rollback;
      end;
  end fetch_static_gtfs;

  -- --------------------------------------------------------------------------
  -- Scheduler entry: perces RT gyujtes (TU + VP, Alerts minden 5. percben)
  -- --------------------------------------------------------------------------
  procedure run_rt_fetch is
  begin
    if not kfg_conf.api_key_configured then
      return;  -- kulcs hianyaban csendes visszateres (a job log nem telik hibaval)
    end if;
    if not try_lock('FETCH_RT') then
      return;  -- az elozo futas meg tart
    end if;

    fetch_rt_feed(c_feed_trip_updates);
    fetch_rt_feed(c_feed_vehicle_positions);
    if mod(to_number(to_char(sysdate, 'mi')), 5) = 0 then
      fetch_rt_feed(c_feed_alerts);
    end if;
  exception
    when others then null;  -- minden hiba mar naplozva a raw tablaban
  end run_rt_fetch;

  -- --------------------------------------------------------------------------
  -- Scheduler entry: napi statikus GTFS
  -- --------------------------------------------------------------------------
  procedure run_static_fetch is
    l_zip_id integer;
    l_new_hash raw(32);
    l_old_hash raw(32);
  begin
    if not kfg_conf.api_key_configured then
      return;
    end if;
    if not try_lock('FETCH_STATIC') then
      return;
    end if;
    fetch_static_gtfs;
    -- a zip azonnali betoltese (a perces parse job a GTFS_ZIP-et nem erinti,
    -- lasd kfg_parse.parse_pending)
    select max(raw_id) into l_zip_id
    from kfg_rt_raw
    where feed_type = 'GTFS_ZIP' and parse_status = 'NEW';

    -- Valtozatlan-feed detektalas: a napi zip tobbsegukben byte-ra ugyanaz.
    -- A ~70 MB-os PL/SQL kicsomagolo a kis CPU-ju peldanyokon (ADB free,
    -- 26ai Free 2 szal) ORAKIG falhassa a perces gyujtot (resmgr eheztetes,
    -- >5 perces RT-lyuk = uptime-reset), ezert hash-egyezes eseten a nehez
    -- parse-t kihagyjuk.
    if l_zip_id is not null then
      select dbms_crypto.hash(r.payload, dbms_crypto.HASH_SH256) into l_new_hash
      from kfg_rt_raw r where r.raw_id = l_zip_id;
      select max(g.payload_sha256) into l_old_hash
      from kfg_gtfs_load g
      where g.load_id = (select max(load_id) from kfg_gtfs_load);
      if l_old_hash is not null and l_new_hash = l_old_hash then
        update kfg_rt_raw
        set parse_status = 'DUPLICATE', parsed_at = systimestamp,
            error_msg = 'valtozatlan feed - a nehez parse kihagyva (hash-egyezes)'
        where raw_id = l_zip_id;
        commit;
        return;
      end if;
      kfg_parse.parse_one(l_zip_id);
    end if;
  exception
    when others then null;
  end run_static_fetch;

  -- --------------------------------------------------------------------------
  -- Idojaras (open-meteo, kulcs nelkul) - JSON, json_table-dal dolgozzuk fel
  -- --------------------------------------------------------------------------
  procedure fetch_weather(p_days in integer default 3) is
    l_url    varchar2(1000);
    l_req    utl_http.req;
    l_resp   utl_http.resp;
    l_raw    raw(32767);
    l_buf    clob;
    l_status integer;
    l_errm   varchar2(4000);
  begin
    l_url := 'https://api.open-meteo.com/v1/forecast?latitude=47.4979' || chr(38) || 'longitude=19.0402'
          || chr(38) || 'hourly=precipitation,temperature_2m'
          || chr(38) || 'timezone=Europe%2FBudapest'
          || chr(38) || 'past_days=' || least(p_days, 90);
    begin
      dbms_lob.createtemporary(l_buf, true);
      l_req := utl_http.begin_request(l_url, 'GET', 'HTTP/1.1');
      utl_http.set_header(l_req, 'Accept', 'application/json');
      utl_http.set_transfer_timeout(l_req, 30);
      l_resp := utl_http.get_response(l_req);
      l_status := l_resp.status_code;
      if l_status = 200 then
        begin
          loop
            utl_http.read_raw(l_resp, l_raw, 32767);
            exit when utl_raw.length(l_raw) = 0;
            dbms_lob.writeappend(l_buf, utl_raw.length(l_raw),
                                 utl_raw.cast_to_varchar2(l_raw));
          end loop;
        exception when utl_http.end_of_body then null;
        end;
      end if;
      utl_http.end_response(l_resp);

      if l_status = 200 then
        merge into kfg_weather_hour w
        using (
          select to_date(substr(jt.ido, 1, 10), 'yyyy-mm-dd') as nap,
                 to_number(substr(jt.ido, 12, 2)) as ora,
                 jp.precip as precip_mm,
                 jt2.temp as temp_c
          from json_table(l_buf, '$.hourly.time[*]'
                 columns (ido varchar2(20) path '$', ord for ordinality)) jt
          join json_table(l_buf, '$.hourly.precipitation[*]'
                 columns (precip number path '$', ord for ordinality)) jp
            on jp.ord = jt.ord
          join json_table(l_buf, '$.hourly.temperature_2m[*]'
                 columns (temp number path '$', ord for ordinality)) jt2
            on jt2.ord = jt.ord
        ) u
        on (w.nap = u.nap and w.ora = u.ora)
        when matched then update set w.precip_mm = u.precip_mm, w.temp_c = u.temp_c
        when not matched then insert (nap, ora, precip_mm, temp_c)
             values (u.nap, u.ora, u.precip_mm, u.temp_c);
      else
        l_errm := 'HTTP ' || l_status;
      end if;
    exception
      when others then
        l_errm := substr('Idojaras-hiba: ' || sqlerrm, 1, 4000);
    end;

    insert into kfg_rt_raw (feed_type, fetched_at, http_status, payload_bytes, error_msg, parse_status)
    values ('WEATHER', cast(sys_extract_utc(systimestamp) as timestamp), l_status,
            case when l_status = 200 then dbms_lob.getlength(l_buf) end,
            l_errm, case when l_errm is null then 'OK' else 'ERROR' end);
    commit;
    if dbms_lob.istemporary(l_buf) = 1 then
      dbms_lob.freetemporary(l_buf);
    end if;
  end fetch_weather;

  -- --------------------------------------------------------------------------
  -- Egeszsegugyi probek: Groq, ntfy, open-meteo.
  -- A BKK feedek allapota a kfg_rt_raw-bol levezetheto, azokat nem probaljuk.
  -- --------------------------------------------------------------------------
  procedure probe_apis is

    procedure probe_one(p_service in varchar2, p_url in varchar2,
                        p_accept_401 in boolean default false) is
      l_http  utl_http.req;
      l_resp  utl_http.resp;
      l_t0    integer;
      l_buf   varchar2(1000);
      l_code  integer;
      l_ms    integer;
      l_ok    integer;
      l_note  varchar2(400);
    begin
      l_t0 := dbms_utility.get_time;
      begin
        l_http := utl_http.begin_request(p_url, 'GET');
        l_resp := utl_http.get_response(l_http);
        l_code := l_resp.status_code;
        begin
          utl_http.read_text(l_resp, l_buf, 200);
        exception when others then null;
        end;
        utl_http.end_response(l_resp);
        if l_code between 200 and 299 then
          l_ok := 1;
        elsif l_code = 401 and p_accept_401 then
          -- elerheto a szolgaltatas; az auth kulcsa az APEX credentialben el
          l_ok   := 1;
          l_note := 'elerheto (401: auth az APEX credentialben ellenorizett)';
        else
          l_ok := 0;
        end if;
      exception
        when others then
          l_code := null;
          l_ok   := 0;
          l_note := substr(sqlerrm, 1, 380);
          begin utl_http.end_response(l_resp); exception when others then null; end;
      end;
      l_ms := (dbms_utility.get_time - l_t0) * 10;
      insert into kfg_api_status (service, checked_at, http_status, latency_ms, ok_flag, note)
      values (p_service, cast(sys_extract_utc(systimestamp) as timestamp), l_code, l_ms, l_ok, l_note);
      commit;
    end probe_one;

  begin
    probe_one('GROQ',      'https://api.groq.com/openai/v1/models', true);
    if kfg_conf.get_value('NTFY_TOPIC') is not null then
      probe_one('NTFY',    'https://ntfy.sh/' || kfg_conf.get_value('NTFY_TOPIC') || '/json?poll=1');
    end if;
    probe_one('OPENMETEO', 'https://api.open-meteo.com/v1/forecast?latitude=47.4979&longitude=19.0402&current=temperature_2m');
  exception
    when others then
      -- a probe sosem dobhatja el a jobot
      null;
  end probe_apis;

  -- --------------------------------------------------------------------------
  -- Scheduler entry: parse inditas
  -- --------------------------------------------------------------------------
  procedure run_parse is
  begin
    if not try_lock('PARSE') then
      return;
    end if;
    kfg_parse.parse_pending;
  exception
    when others then null;
  end run_parse;

end kfg_fetch;
/
