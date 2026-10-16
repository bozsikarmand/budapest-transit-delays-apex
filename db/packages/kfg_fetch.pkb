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
    if l_zip_id is not null then
      kfg_parse.parse_one(l_zip_id);
    end if;
  exception
    when others then null;
  end run_static_fetch;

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
