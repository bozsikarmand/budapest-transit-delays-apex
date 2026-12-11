[English](database-schema.md) · **Magyar**

# Adatbázis-séma (KFG séma)

A nyers (raw) és a feldolgozott (parsed) adat **szigorúan külön táblákban**:
hibás feldolgozás esetén a nyers adatból minden újraépíthető.

## Nyers tárolás

| Tábla | Szerep |
|---|---|
| `kfg_rt_raw` | Minden letöltési kísérlet egy sor: `feed_type`, `fetched_at`, `http_status`, `feed_timestamp` (a feed saját ts-e), `payload` (BLOB, változatlan), `error_msg`, `parse_status` (NEW/OK/ERROR/DUPLICATE) |
| `kfg_config` | Konfiguráció (URL-ek, lock-sorok); az API kulcs `is_secret=1` |

Dedup: `unique index (feed_type, feed_timestamp)` az OK/NEW sorokon (+fetch-előtti
ellenőrzés). A `kfg_vw_config_safe` nézetben a titkok maszkoltan látszanak.

## Feldolgozott GTFS-RT

| Tábla | Tartalom | Unique kulcs (idempotencia) |
|---|---|---|
| `kfg_rt_trip_update` | Járatszintű késésbecslés, jármű, trip-azonosítók | `(raw_id, entity_id)` |
| `kfg_rt_stop_time_update` | Megállószintű érkezési/indulási delay + abszolút becsült idő | `(raw_id, trip_id, stop_seq, stop_id)` |
| `kfg_rt_vehicle_position` | Járműpozíció-idősor: koordináta, aktuális megálló, állapot | `(raw_id, vehicle_id)` |
| `kfg_rt_alert` + `kfg_rt_alert_entity` | Zavarok + érintett elemek | `(raw_id, alert_id)` |

## Statikus GTFS

| Tábla | Tartalom |
|---|---|
| `kfg_st_route` | Vonalek (BKK oszloprend: agency_id, route_id, short_name, long_name, type) |
| `kfg_st_trip` | Járatok (route_id, trip_id, service_id, headsign, direction, shape) |
| `kfg_st_stop` | Megállók |
| `kfg_st_stop_time` | Menetrendi megállóidők **csak a 12 választott vonalhoz** (`arrival_secs`/`departure_secs` > 24h-t is tud) |
| `kfg_st_calendar` / `kfg_st_calendar_dates` | Szolgáltatási napok |
| `kfg_chosen_route` | A 12 választott vonal short_name-je + feloldott `route_id` |
| `kfg_gtfs_load` | Betöltési napló (melyik ZIP-ből, feed_version) |

## Nézetek

| Nézet | Cél |
|---|---|
| `kfg_vw_quality_hourly` | Óránként: lekérdezések száma, sikeresek, lefedett percek, átlagos méret |
| `kfg_vw_quality_obs_hourly` | Óránként látott járművek/járatok száma |
| `kfg_vw_quality_gaps` | Lyukak (kevés sikeres fetch órája) |
| `kfg_vw_quality_gaps` / `kfg_vw_parse_backlog` / `kfg_vw_last_fetch` | Adatminőség-oldal alapjai |
| `kfg_vw_uptime` | Folyamatossági bizonyíték: a megszakítás nélküli rögzítés kezdete és hossza ezredmásodperc-pontosan (a megszakítás = 5 percnél hosszabb szünet a TU+VP feedek sikeres lekérdezései közt) |
| `kfg_api_status` | Külső API-k egészségügyi próbái (`KFG_PROBE_APIS` 15 percenként: Groq, ntfy, open-meteo) – HTTP kód, késleltetés, sikeres jelölés |
| `kfg_vw_dep_delay_obs` | Indulási késés-megfigyelések (TU alapján) |
| `kfg_vw_scheduled_trips` | Választott vonalak tervezett járműforgalma |

## Aggregált elemzés

| Tábla | Tartalom |
|---|---|
| `kfg_agg_route_hour` | Vonali pontosság óránként: medián/P90/átlag késés, >5 perc %, megfigyelésszám |

(a headway- és hianyzo-járat-aggregációk a következő iterációban kerülnek ide)
