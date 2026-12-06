-- docker/check.sql - short post-install summary (run as KFG).
set feedback off pagesize 100 linesize 200
column item format a40
column value format a60
select 'Invalid objects' as item, to_char(count(*)) as value from user_objects where status = 'INVALID'
union all
select 'Tables', to_char(count(*)) from user_tables
union all
select 'APEX app 103 pages', to_char(count(*)) from apex_application_pages where application_id = 103
union all
select 'App item FSP_LANGUAGE_PREFERENCE', to_char(count(*)) from apex_application_items
 where application_id = 103 and item_name = 'FSP_LANGUAGE_PREFERENCE'
union all
select 'Static file js/kfg-theme.js', to_char(count(*)) from apex_application_static_files
 where application_id = 103 and file_name = 'js/kfg-theme.js'
union all
select 'AI agent tool keses_adatok', to_char(count(*)) from apex_appl_ai_agent_tools
 where application_id = 103 and tool_name = 'keses_adatok'
union all
select 'Scheduler jobs enabled', to_char(count(*)) from user_scheduler_jobs
 where job_name like 'KFG%' and enabled = 'TRUE';
