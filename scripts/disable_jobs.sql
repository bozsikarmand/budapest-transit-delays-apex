-- Jobok tiltasa (pl. karbantartashoz)
begin
  dbms_scheduler.disable('KFG_FETCH_RT');
  dbms_scheduler.disable('KFG_PARSE_RT');
  dbms_scheduler.disable('KFG_FETCH_STATIC');
  dbms_scheduler.disable('KFG_BUILD_METRICS');
end;
/
