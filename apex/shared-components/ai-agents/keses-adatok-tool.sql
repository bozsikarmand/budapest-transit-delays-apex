-- ============================================================================
-- keses_adatok AI TOOL - a "Kesesfigyelo asszisztens" AI agenthez
--
-- Az APEXlang jelenleg nem tamogatja az AI eszkozok adatforrasat, ezert
-- ezt az eszkozt egyszer a Page Designerben kell felvenni:
--   App Builder -> Shared Components -> AI Agents -> Kesesfigyelo asszisztens
--   -> Tools -> Create:
--     Name:            keses_adatok
--     Type:            Retrieve Data
--     Execution Point: Augment System Prompt
--     SQL Query:       (lasd lentebb)
--
-- Az eredmenyt APEX CSV-kent kapja meg a modell minden uzenetnel.
-- ============================================================================
with s as (
    select r.route_short_name as vonal,
           round(avg(a.median_dep_delay)/60, 1) as median_keses_perc,
           round(avg(a.p90_dep_delay)/60, 1)    as p90_keses_perc,
           round(avg(a.pct_dep_gt5), 1)         as pct_gt5,
           sum(a.obs_count)                     as megfigyeles
    from kfg_agg_route_hour a
    join kfg_st_route r on r.route_id = a.route_id
    where a.nap = trunc(sysdate)
    group by r.route_short_name
)
select vonal, median_keses_perc, p90_keses_perc, pct_gt5, megfigyeles
from s
order by median_keses_perc desc;
