**English** · [Magyar](database-schema.hu.md)

# Database schema (KFG schema)

Raw and parsed data live in **strictly separate tables**: if processing goes
wrong, everything can be rebuilt from the raw data.

## Raw storage

| Table | Role |
|---|---|
| `kfg_rt_raw` | One row per download attempt: `feed_type`, `fetched_at`, `http_status`, `feed_timestamp` (the feed's own timestamp), `payload` (BLOB, unchanged), `error_msg`, `parse_status` (NEW/OK/ERROR/DUPLICATE) |
| `kfg_config` | Configuration (URLs, lock rows); the API key has `is_secret=1` |

Dedup: `unique index (feed_type, feed_timestamp)` on the OK/NEW rows (+ a
check before fetching). In the `kfg_vw_config_safe` view secrets are shown
masked.

## Parsed GTFS-RT

| Table | Contents | Unique key (idempotency) |
|---|---|---|
| `kfg_rt_trip_update` | Trip-level delay estimate, vehicle, trip identifiers | `(raw_id, entity_id)` |
| `kfg_rt_stop_time_update` | Stop-level arrival/departure delay + absolute estimated time | `(raw_id, trip_id, stop_seq, stop_id)` |
| `kfg_rt_vehicle_position` | Vehicle position time series: coordinates, current stop, status | `(raw_id, vehicle_id)` |
| `kfg_rt_alert` + `kfg_rt_alert_entity` | Disruptions + affected entities | `(raw_id, alert_id)` |

## Static GTFS

| Table | Contents |
|---|---|
| `kfg_st_route` | Routes (BKK column order: agency_id, route_id, short_name, long_name, type) |
| `kfg_st_trip` | Trips (route_id, trip_id, service_id, headsign, direction, shape) |
| `kfg_st_stop` | Stops |
| `kfg_st_stop_time` | Scheduled stop times **only for the 12 chosen routes** (`arrival_secs`/`departure_secs` can exceed 24h) |
| `kfg_st_calendar` / `kfg_st_calendar_dates` | Service days |
| `kfg_chosen_route` | short_name of the 12 chosen routes + resolved `route_id` |
| `kfg_gtfs_load` | Load log (from which ZIP, feed_version) |

## Views

| View | Purpose |
|---|---|
| `kfg_vw_quality_hourly` | Per hour: number of requests, successful ones, minutes covered, average size |
| `kfg_vw_quality_obs_hourly` | Number of vehicles/trips seen per hour |
| `kfg_vw_quality_gaps` | Gaps (hours with few successful fetches) |
| `kfg_vw_quality_gaps` / `kfg_vw_parse_backlog` / `kfg_vw_last_fetch` | Basis of the Data quality page |
| `kfg_vw_uptime` | Evidence of continuity: start and length of the uninterrupted recording to the millisecond (an interruption = a gap of more than 5 minutes between successful requests of the TU+VP feeds) |
| `kfg_api_status` | Health probes of external APIs (`KFG_PROBE_APIS` every 15 minutes: Groq, ntfy, open-meteo) – HTTP code, latency, success flag |
| `kfg_vw_dep_delay_obs` | Departure delay observations (based on TU) |
| `kfg_vw_scheduled_trips` | Planned vehicle service of the chosen routes |

## Aggregated analysis

| Table | Contents |
|---|---|
| `kfg_agg_route_hour` | Route punctuality per hour: median/P90/mean delay, >5 minute %, observation count |

(the headway and missing-trip aggregations will be added here in the next iteration)
