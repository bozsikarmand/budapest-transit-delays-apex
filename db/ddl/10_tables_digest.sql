-- ============================================================================
-- 10_tables_digest.sql - Napi automatikus osszefoglalo taroloja
-- A KFG_DIGEST job (reggelente) tolti: a tegnapi nap elemzese + ntfy push.
-- ============================================================================

create table kfg_daily_digest (
  digest_id         integer generated always as identity primary key,
  nap               date not null,          -- az osszefoglalt nap (budapesti)
  created_at        timestamp not null,
  atlag_median_perc number,
  legjobb_vonal     varchar2(64),
  legjobb_perc      number,
  legrosszabb_vonal varchar2(64),
  legrosszabb_perc  number,
  hianyzo_jaratok   integer,
  riasztasok        integer,
  szoveg            varchar2(4000) not null
);

create index kfg_daily_digest_ix1 on kfg_daily_digest (nap desc);

comment on table kfg_daily_digest is 'Napi osszefoglalo (KFG_DIGEST job); az app kezdolapjan lathato';
