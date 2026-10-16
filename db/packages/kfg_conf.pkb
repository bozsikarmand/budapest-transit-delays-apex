create or replace package body kfg_conf as

  function get_value(p_key in varchar2) return varchar2 is
    l_val varchar2(4000);
  begin
    select value into l_val from kfg_config where key = p_key;
    return l_val;
  exception
    when no_data_found then
      raise_application_error(-20201, 'KFG config hianyzik: ' || p_key);
  end get_value;

  procedure set_value(p_key in varchar2, p_value in varchar2) is
  begin
    merge into kfg_config c
    using (select p_key as key, p_value as value from dual) s
    on (c.key = s.key)
    when matched then update set c.value = s.value, c.updated_at = systimestamp
    when not matched then insert (key, value, is_secret)
      values (s.key, s.value, 0);
  end set_value;

  procedure set_api_key(p_key in varchar2) is
  begin
    if p_key is null or length(trim(p_key)) < 10 then
      raise_application_error(-20202, 'Az API kulcs uresnek vagy tul rovidenek tunik');
    end if;
    merge into kfg_config c
    using (select 'BKK_API_KEY' as key, trim(p_key) as value from dual) s
    on (c.key = s.key)
    when matched then update set c.value = s.value, c.updated_at = systimestamp
    when not matched then insert (key, value, is_secret)
      values (s.key, s.value, 1);
  end set_api_key;

  function get_api_key return varchar2 is
  begin
    return get_value('BKK_API_KEY');
  end get_api_key;

  function api_key_configured return boolean is
    l_n integer;
  begin
    select count(*) into l_n from kfg_config
    where key = 'BKK_API_KEY' and value is not null;
    return l_n > 0;
  exception
    when no_data_found then return false;
  end api_key_configured;

  function feed_url(p_feed_type in varchar2) return varchar2 is
  begin
    return get_value('URL_' || p_feed_type);
  end feed_url;

end kfg_conf;
/
