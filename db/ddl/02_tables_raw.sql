-- ============================================================================
-- 02_tables_raw.sql - NYERS tarolas
-- Minden lekerdezesi kiserlet egy sor. A payload BLOB a valtozatlan valasz.
-- A nyers es a feldolgozott szigetelve van: hibas feldolgozas utan a parse
-- ujrafuttathato (parse_status visszaallithato NEW-ra), az adat nem veszik el.
-- ============================================================================

create table kfg_rt_raw (
  raw_id          integer generated always as identity primary key,
  feed_type       varchar2(20)  not null,  -- TRIP_UPDATES / VEHICLE_POSITIONS / ALERTS / GTFS_ZIP
  fetched_at      timestamp     default systimestamp not null,
  http_status     integer,                -- HTTP statusz; null = HTTP hiba (lasd error_msg)
  feed_timestamp  integer,                -- a feed sajat timestampje (epoch mp, a headerbol)
  payload         blob,                   -- nyers valasz; DUPLICATE sorokban null (helytakarékossag)
  payload_bytes   integer,
  error_msg       varchar2(4000),         -- hiba leirasa (TITKOK nelkul - soha ne keruljon ide URL+kulcs!)
  parse_status    varchar2(10)  default 'NEW' not null,  -- NEW / OK / ERROR / DUPLICATE
  parsed_at       timestamp,
  entities_count  integer,
  skipped_count   integer,
  constraint kfg_rt_raw_ck check (parse_status in ('NEW','OK','ERROR','DUPLICATE'))
)
-- RETENTION NONE: a nullazott/torolt payload helye azonnal ujrahasznosithato
-- (nincs LOB-szintu flashback, nincs ra szukseg). Meglevo peldanyon:
-- db/ops/raw_lob_maint.sql
lob (payload) store as securefile (retention none);

create index kfg_rt_raw_ix1 on kfg_rt_raw (parse_status, feed_type, raw_id);
create index kfg_rt_raw_ix2 on kfg_rt_raw (feed_type, fetched_at);

-- Igazi duplikacio-vedelem: egy (feed_type, feed_timestamp) parbol csak egy
-- feldolgozott/pending (OK/NEW) sor lehet. A fetch elore is ellenorzi, ez az
-- index az esetleges versenyhelyzetet zarja ki. A harmadik kifejezes azert
-- kell, hogy az ERROR/DUPLICATE sorok (NULL, NULL) kulcsai ne utkozzenek:
-- azokat a raw_id egyedive teszi. (Az ERROR sor ujraprobálható, a DUPLICATE
-- a letoltesi kiserlet naplozasa.)
create unique index kfg_rt_raw_uq on kfg_rt_raw (
  case when parse_status in ('NEW','OK') and feed_timestamp is not null then feed_type end,
  case when parse_status in ('NEW','OK') and feed_timestamp is not null then feed_timestamp end,
  case when parse_status not in ('NEW','OK') or feed_timestamp is null then raw_id end
);

comment on table  kfg_rt_raw is 'Nyers GTFS-RT feed futasok: minden lekerdezesi kiserlet egy sor, payload valtozatlanul';
comment on column kfg_rt_raw.parse_status is 'NEW=feldolgozasra var, OK=sikeres parse, ERROR=parse hiba, DUPLICATE=ismert feed_timestamp ujboli letoltese';

-- ============================================================================
-- Konfiguracio (URL-ek, futasi parameterek; az API kulcs titokkent, is_secret=1)
-- ============================================================================
create table kfg_config (
  key        varchar2(100) primary key,
  value      varchar2(4000),
  is_secret  integer default 0 not null,
  updated_at timestamp default systimestamp not null
);

-- Csak nem-titok ertekek olvashatok konnyen; a titkok kifelé sosem mennek.
create or replace view kfg_vw_config_safe as
select key, case when is_secret = 1 then '<titok>' end as value, is_secret, updated_at
from kfg_config;
