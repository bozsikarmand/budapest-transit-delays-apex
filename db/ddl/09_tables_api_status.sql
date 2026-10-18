-- ============================================================================
-- 09_tables_api_status.sql - Kulso API-k egeszsegugyi probenak taroloja
--
-- A BKK feedek allapota a kfg_rt_raw-bol levezetheto (a gyujto ugyis minden
-- hivast naploz) - ezeket a KFG_PROBE_APIS job ellenorzi:
--   GROQ      (AI asszisztens)
--   NTFY      (push-ertesitesek)
--   OPENMETEO (idojaras)
-- ============================================================================

create table kfg_api_status (
  status_id   integer generated always as identity primary key,
  service     varchar2(32) not null,
  checked_at  timestamp    not null,
  http_status integer,
  latency_ms  integer,
  ok_flag     integer      not null,
  note        varchar2(400)
);

create index kfg_api_status_ix1 on kfg_api_status (service, checked_at desc);

comment on table kfg_api_status is 'Kulso API-k egeszsegugyi probenak (KFG_PROBE_APIS job irja)';
comment on column kfg_api_status.service is 'GROQ | NTFY | OPENMETEO';
