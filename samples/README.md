# Minta-adatcsomag

A `scripts/export_samples.sql` scripttel generált CSV-kivonatok a fő **aggregált**
tábláinkból – a működés bizonyítékai, hogy az elemzések mögött valódi, mennyiségileg
is látható adat áll. (A nyers feed-sorok a retenció miatt rövidebb ideig élnek;
a minta az értelmezett, végleges mutatókat tartalmazza.)

| Fájl | Tartalom |
|---|---|
| `kfg_agg_route_hour.csv` | Vonali késésstatisztika óránként (medián/P90/átlag mp, >5 perc %) |
| `kfg_agg_route_day.csv` | Napi vonali összesítés + megbízhatósági pontszám |
| `kfg_agg_stop_day.csv` | Megállónkénti késés a választott vonalakon (napi) |
| `kfg_agg_headway.csv` | Követési idő szabálytalanság (CV, plusz várakozás mp) időszeletekben |
| `kfg_agg_missing.csv` | Hiányzó járatok (tervezett vs. látott) óránként |
| `kfg_agg_forecast.csv` | FUTÁR becslés pontossága (saját kérdés) óránként |
| `kfg_vw_quality_hourly.csv` | Adatminőség: sikeres lekérdezések száma óránként, feedenként |
| `kfg_vw_uptime.csv` | Folyamatossági pillanatkép: a megszakítás nélküli futás kezdete és hossza |
| `kfg_daily_digest.csv` | Napi automatikus összefoglalók (reggeli digest + push tartalma) |

Az aktuális csomag az **OCI Always Free ADB-n futó éles gyűjtésből** készült
(2026-10-18, a 3 napos futás első napján); `scripts/export_samples.sql`
bármikor újragenerálja.

Újragenerálás (pl. a 3 napos OCI-futás után a végleges csomaghoz):

```bash
sql -name <kapcsolat> @scripts/export_samples.sql
```

Oszlopdefiníciók: [docs/adatbazis-sema.md](../docs/adatbazis-sema.md).
