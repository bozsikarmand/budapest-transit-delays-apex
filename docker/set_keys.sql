-- docker/set_keys.sql - optional API keys from .env (run as KFG).
--   &1 = GROQ_API_KEY (empty: AI assistant stays without a key)
--   &2 = BKK_API_KEY  (empty or placeholder: no live collection, use demo data)
-- Key values are never printed.
set verify off define on serveroutput on feedback off
declare
  l_groq varchar2(400) := trim('&1');
  l_bkk  varchar2(400) := trim('&2');
begin
  if l_groq is not null and l_groq not like 'ide_jon%' then
    apex_util.set_workspace(p_workspace => 'KFG');
    apex_credential.set_persistent_credentials(
      p_credential_static_id => 'kfg-groq-key',
      p_key   => 'Authorization',
      p_value => 'Bearer ' || l_groq);
    dbms_output.put_line('Groq credential set.');
  else
    dbms_output.put_line('GROQ_API_KEY not set: AI assistant is installed without a key (optional).');
  end if;
  if l_bkk is not null and l_bkk not like 'ide_jon%' then
    kfg_conf.set_api_key(l_bkk);
    dbms_output.put_line('BKK key set. Enable live collection with: ./run.sh sql, then @scripts/enable_jobs.sql');
  else
    dbms_output.put_line('BKK_API_KEY not set: no live collection; load demo data with ./run.sh demo.');
  end if;
  commit;
end;
/
