-- Jobok engedelyezese (AZ API KULCS BEALLITASA UTAN futtasd!)
begin
  dbms_scheduler.enable('KFG_FETCH_RT');
  dbms_scheduler.enable('KFG_PARSE_RT');
  dbms_scheduler.enable('KFG_FETCH_STATIC');
  dbms_scheduler.enable('KFG_BUILD_METRICS');
  dbms_scheduler.enable('KFG_PROBE_APIS');
  dbms_scheduler.enable('KFG_DIGEST');
  dbms_scheduler.enable('KFG_FETCH_WEATHER');
  dbms_scheduler.enable('KFG_WATCHDOG');
end;
/
select job_name, enabled, repeat_interval
from user_scheduler_jobs
where job_name like 'KFG\_%' escape '\'
order by job_name;
