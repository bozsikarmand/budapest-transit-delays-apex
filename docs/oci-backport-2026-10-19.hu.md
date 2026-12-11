*Internal working note, Hungarian only.*

# OCI visszaportolási runbook (2026-10-19 javítócsomag)

A `c86c91b` commit tartalmának éles (OCI Always Free ADB) telepítése.
**A csomag nem tartalmaz DDL-t és nem töröl meglévő adatot** – a retenció-emelés
csak a jövőbeli purge-ökre hat; a `kfg_agg_*` táblák érintetlenek.

## Mi változik

1. `purge_old_data`: STU-retenció 4 óra → **26 óra** (a napi teljes újraépítés
   így minden órai futáskor látja a teljes budapesti napot — eddig a nap végén
   a kora reggeli órák elvesztek a `kfg_agg_route_hour`-ból).
2. `build_route_hourly`: a `tu_count` órája UTC helyett Europe/Budapest
   (1–2 órás elcsúszás szűnt meg; a múltbeli napok `tu_count`-ja nem
   számítódik újra — csak a maiaktól pontos).
3. `build_all`: `build_prediction` bekötve (a `kfg_pred_next` eddig üres volt).
4. APEX 4-es oldal (`hianyzo-report`): az `ora >= 16` szűrő törlése
   (a gyűjtés első napjára szólt).

## 1. Előellenőrzés (OCI, sqlcl)

```sql
-- a hiba mintázata (várt: naponta csak ~4-6 ora latszik a regi kod miatt)
select nap, min(ora) elso_ora, max(ora) utolso_ora, count(distinct ora) orak
from kfg_agg_route_hour group by nap order by nap;

-- tarhely: a KFG-sema jelenlegi merete + becsult novekedes
select sum(bytes)/1024/1024 as kfg_mb from dba_segments where owner = 'KFG';
-- STU novekedes: orankenti sorok * 26h; a samples alapjan ~120e sor/ora
--   -> ~3,1M sor -> becsult +0,5-1 GB (indexekkel). A 20 GB-s keretbe belefer,
--   de a fenti lekerdezes eredmenyet nezd meg (ha > 15 GB foglalt, szolj).
select count(*) as stu_sorok_jelenleg_4h_ablak from kfg_rt_stop_time_update;
```

## 2. Telepítés

```bash
cd kesesfigyelo-apex
# 2a) a csomagtorzs (CREATE OR REPLACE - atomikus, adathoz nem nyul)
sql -name <oci-kfg> @db/packages/kfg_metrics.pkb
```

```sql
-- 2b) ellenorzes: forditas + azonnali build
show errors package body kfg_metrics
begin kfg_metrics.build_all; end;
/
select count(*) pred_sorok from kfg_pred_next;          -- varhatoan > 0
select nap, min(ora), max(ora), count(distinct ora)     -- a mai nap mar a teljes
from kfg_agg_route_hour group by nap order by nap desc  -- meglevo ablakbol epul
fetch first 2 rows only;
```

## 3. APEX-oldal (4-es, hianyzo-report)

Az `apex/pages/p00004-elemzes.apx` már javítva; az éles appban:
- apexlang-bol: `scripts/build_oci_variant.sh` + ujraimport, **vagy**
- Page Designerben a „Tervezett vs. megfigyelt járatok" regio SQL-jéből a
  `and m.ora >= 16` sor törlése (1 perc, ujraimport nelkul).

(Az app-ujraimport a tablakat/adatokat nem erinti — az APEX csak metaadat.)

## 4. Visszaállás (ha bármi furcsa)

```bash
git checkout HEAD~1 -- db/packages/kfg_metrics.pkb
sql -name <oci-kfg> @db/packages/kfg_metrics.pkb
```

Az `ora >= 16` visszaállítása a Page Designerben hasonlóan egy sor.

## Ismert következmények (nem hibák)

- A **múltbeli napok** reggeli órái nem állíthatók vissza (az STU-sorok már
  törölve voltak) — a javítás a mai naptól teljesít.
- A `tu_count` a mai naptól budapesti órába kerül; a régi napok UTC-ben
  maradnak (eltérés: 1-2 óra, csak ez az egy oszlop).
- Az első 26 órás purge-ciklusig az STU-sorszám nő (~6,5×); a
  `kfg_vw_quality_hourly`-n és a tárhelyen követhető.
