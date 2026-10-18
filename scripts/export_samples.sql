-- Minta-adat export a fo aggregalt tablakbol (CSV, kerekített szamok).
-- Hasznalat: sql -name <kapcsolat> @scripts/export_samples.sql
-- A samples/ konyvtarba ir; a repoban tartva a mukodes bizonyiteka.

set sqlformat csv
set feedback off
set heading on

spool samples/kfg_agg_route_hour.csv
select route_id, nap, ora, obs_count, tu_count,
       round(median_dep_delay, 2) as median_dep_delay,
       round(p90_dep_delay, 2) as p90_dep_delay,
       round(avg_dep_delay, 2) as avg_dep_delay,
       round(pct_dep_gt5, 2) as pct_dep_gt5
from kfg_agg_route_hour order by nap, route_id, ora;
spool off

spool samples/kfg_agg_route_day.csv
select route_id, nap, obs_count,
       round(median_delay_s, 2) as median_delay_s,
       round(pct_gt5, 2) as pct_gt5,
       round(score, 1) as score
from kfg_agg_route_day order by nap, route_id;
spool off

spool samples/kfg_agg_stop_day.csv
select route_id, nap, stop_id, obs_count,
       round(avg_keses_s, 2) as avg_keses_s,
       round(median_keses_s, 2) as median_keses_s,
       round(pct_gt5, 2) as pct_gt5
from kfg_agg_stop_day order by nap, route_id, stop_id;
spool off

spool samples/kfg_agg_headway.csv
select route_id, nap, slot, direction_id,
       round(headway_avg_s, 1) as headway_avg_s,
       round(headway_stddev_s, 1) as headway_stddev_s,
       round(cv, 3) as cv,
       round(extra_wait_s, 1) as extra_wait_s,
       events_count
from kfg_agg_headway order by nap, route_id, slot;
spool off

spool samples/kfg_agg_missing.csv
select route_id, nap, ora, scheduled_trips, observed_trips, missing_trips, obs_count
from kfg_agg_missing order by nap, route_id, ora;
spool off

spool samples/kfg_agg_forecast.csv
select route_id, nap, ora,
       round(med_abs_err_s, 1) as med_abs_err_s,
       round(avg_abs_err_s, 1) as avg_abs_err_s,
       round(within_1min_pct, 1) as within_1min_pct,
       obs_count
from kfg_agg_forecast order by nap, route_id, ora;
spool off

spool samples/kfg_vw_uptime.csv
select szoveg as folyamatossag, run_start as futas_kezdete_utc from kfg_vw_uptime;
spool off

spool samples/kfg_daily_digest.csv
select nap, atlag_median_perc, legjobb_vonal, legjobb_perc,
       legrosszabb_vonal, legrosszabb_perc, hianyzo_jaratok, riasztasok, szoveg
from kfg_daily_digest order by nap;
spool off

spool samples/kfg_vw_quality_hourly.csv
select ora_budapest, feed_type, lekerdezesek, sikeresek, hibasak,
       percek_lefedve, atlag_meret_b
from kfg_vw_quality_hourly order by ora desc fetch first 200 rows only;
spool off

exit
