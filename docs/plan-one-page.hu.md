*Internal working note, Hungarian only.*

# Késésfigyelő – terv és helyzet (egy oldal)

**Budapesti közösségi közlekedés megbízhatósága valós időben.** A BKK GTFS-RT
feedjeiből (TripUpdates, VehiclePositions, Alerts) és a statikus GTFS-ből azt
mérem: **mely vonalakon, mikor és hol késnek a járatok, és ez mennyi többletvárakozást okoz az utasoknak.**

## Architektúra (minden az adatbázison belül)

```
 BKK GTFS-RT feedek ──percenként──► Oracle 26ai / ADB (OCI Always Free)
   (TU, VP, Alerts)                  ├─ KFG_FETCH_RT: nyers BLOB → kfg_rt_raw (deduplikált)
                                     ├─ KFG_PARSE_RT: protobuf-dekódolás (PL/SQL) → kfg_rt_*
                                     ├─ KFG_BUILD_METRICS: óránkénti aggregálás → kfg_agg_*
                                     └─ APEX app (9 oldal + AI-asszisztens, nyilvános)
 BKK GTFS zip (nap) ──────────────►  statikus menetrend: kfg_st_*
```

Nincs külön alkalmazásszerver – a gyűjtő életciklusa az adatbáziséval azonos,
így a felügyelet nélküli futás az adatbázis futásával garantált (és az appban
ezredmásodperc-pontosan bizonyított).

## Választott vonalak (12)

1, 2, 47 villamos · 4–6 a közös pályás sűrű vonal (követési-idő vizsgálathoz;
a „4" és „6" betétjáratok is külön) · 7, 8E, 105 busz · 70, 72, 79 trolibusz.
Szándékosan kevertem: csúcsidő-sűrű és ritkább, pályás és buszos – hogy a
mutatók eltérő viselkedése is látszódjon.

## A mutató, amit építek

Nem „hány perc a késés", hanem **megbízhatósági pontszám** (0–100): medián
indulási késés + P90 + a >5 perces késések aránya; sűrű vonalon a menetrendi
késés helyett a **követési szabálytalanság** (CV → plusz várakozás másodpercben,
utasnyelven). Minden számhoz megfigyelésszám tartozik. A teljes indoklás:
METHODOLOGY.hu.md.

## Hogyan áll a munka (az 1.0-s kiadáskor)

- ✅ Percenkénti gyűjtő (deduplikált, hibatűrő, naplózott) + napi statikus frissítés
- ✅ Adatminőség-nézet: óránkénti sikeresség, látott járművek/járatok, lyukak – **üres**
- ✅ 9 oldal: áttekintő, vonal, térkép, elemzés, összehasonlítás, naptár,
  adatminőség, **3 nap egyben**, funkciók + AI-asszisztens (magyarul, adatból)
- ✅ **Folyamatossági bizonyíték**: ezredmásodperc-pontos számláló, 3 nap megszakítás nélkül
- ✅ 64 automatizált teszt, tiszta-sémára telepítés bizonyítva, promóvideó

## Bizonyítékok

- **Repó:** github.com/bozsikarmand/budapest-transit-delays-apex (gitlab mirror)
- **Éles app:** https://g2a70dee9aecf2c-kesfigyel.adb.eu-frankfurt-1.oraclecloudapps.com/ords/r/kfg/kesfig/
  (OCI Always Free ADB; helyi indítás: README + docs/installation.hu.md)
- **Adatminta:** `samples/` – a fő aggregátumtáblák CSV-kivonatai az élő
  rendszerből (`scripts/export_samples.sql` újragenerálja)
