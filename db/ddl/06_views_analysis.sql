-- ============================================================================
-- 06_views_analysis.sql - Elemzesi alapnezetek
-- Nehezebb aggregaciok (reliability mutatok, headway, hianyzo jaratok) a
-- kfg_metrics csomagban, idempot modon toltott aggregalt tablakban vannak.
-- ============================================================================

-- Megallosinti INDULASI keses-megfigyelesek a TripUpdates-bol.
-- A feed kesesBECSLest ad (delay mezo az elorejelzett keses mp-ben a
-- menetrendhez kepest); az abszolut departure_time + delay konzisztencia-
-- ellenorzeskent szolgal. A statikus menetrenddel valo parositas a
-- kfg_metrics feladata.
create or replace view kfg_vw_dep_delay_obs as
select
  s.stu_id,
  s.trip_id,
  t.route_id,
  t.direction_id,
  t.vehicle_id,
  s.stop_id,
  s.stop_sequence,
  s.departure_delay                            as keses_mp,          -- BECSLT indulasi keses
  s.departure_time                             as becsult_indulas_epoch,
  s.departure_uncertainty,
  s.schedule_relationship,
  s.observed_at,
  trunc(s.observed_at)                         as nap,
  to_number(to_char(s.observed_at, 'hh24'))    as ora
from kfg_rt_stop_time_update s
join kfg_rt_trip_update t
  on t.raw_id = s.raw_id and t.trip_id = s.trip_id
where s.departure_delay is not null;

-- Menetrendi alap: kivalasztott vonalak jaratai megalloidokkel
create or replace view kfg_vw_scheduled_trips as
select
  r.route_id,
  r.route_short_name,
  r.route_type,
  t.trip_id,
  t.direction_id,
  t.service_id
from kfg_st_trip t
join kfg_st_route r on r.route_id = t.route_id
join kfg_chosen_route c on c.route_id = t.route_id;

-- Reliability per vonal/nap/ora: a kfg_metrics tolti, itt csak a szerkezet
-- ( CREATE TABLE az aggregalt adathoz a 03-as helyett itt, mert a metrics kezeli )
