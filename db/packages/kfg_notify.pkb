create or replace package body kfg_notify as

  function topic return varchar2 is
    l_topic varchar2(200);
  begin
    begin
      select value into l_topic from kfg_config where key = 'NTFY_TOPIC';
    exception when no_data_found then
      l_topic := null;   -- nincs beallitva: ertesites kikapcsolva
    end;
    return l_topic;
  end topic;

  procedure send(p_title in varchar2, p_message in varchar2) is
    l_url  varchar2(1000);
    l_base varchar2(500);
    l_req  utl_http.req;
    l_resp utl_http.resp;
  begin
    -- Ures NTFY_TOPIC = kikapcsolt ertesites (alapertelmezes): nincs HTTP hivas.
    if topic() is null then
      return;
    end if;
    begin
      select value into l_base from kfg_config where key = 'NTFY_BASE_URL';
    exception when no_data_found then
      l_base := 'https://ntfy.sh';
    end;
    l_url := rtrim(l_base, '/') || '/' || topic();

    l_req := utl_http.begin_request(l_url, 'POST', 'HTTP/1.1');
    utl_http.set_header(l_req, 'Title', substr(p_title, 1, 200));
    utl_http.set_header(l_req, 'Priority', '3');
    utl_http.set_header(l_req, 'Content-Type', 'text/plain; charset=utf-8');
    utl_http.set_header(l_req, 'Content-Length', length(p_message));
    utl_http.write_text(l_req, p_message);
    l_resp := utl_http.get_response(l_req);
    if l_resp.status_code not in (200, 307) then
      raise_application_error(-20401, 'ntfy valasz: HTTP ' || l_resp.status_code);
    end if;
    utl_http.end_response(l_resp);
  end send;

end kfg_notify;
/
