# Késésfigyelő – terv (egy oldal)

**Budapesti közösségi közlekedés megbízhatósága valós időben.** A BKK GTFS-RT
feedjeiből (TripUpdates, VehiclePositions, Alerts) és statikus GTFS-ből azt
mérjük: **melyik vonalon, mikor és hol romlik el a menetrend – és mennyi plusz
várakozást jelent ez az utasnak?**

## Architektúra (minden az adatbázison belül fut)

```
 BKK GTFS-RT feedek ──percenként──► Oracle 26ai / ADB
   (TU, VP, Alerts)                  ├─ KFG_FETCH_RT: nyers BLOB → kfg_rt_raw (deduplikált)
                                     ├─ KFG_PARSE_RT: protobuf-dekódolás (PL/SQL) → kfg_rt_*
                                     ├─ KFG_BUILD_METRICS: óránkénti aggregálás → kfg_agg_*
                                     └─ APEX webapp (nyilvános, bejelentkezés nélkül)
 BKK GTFS zip (nap) ──────────────►  statikus menetrend: kfg_st_*
```

Nincs külön alkalmazásszerver – a gyűjtő életciklusa az adatbáziséval azonos,
így a „3 nap felügyelet nélkül" a DB-vel együtt garantált.

## Választott vonalak (12)

1, 2, 47 villamos · 4–6 a közös pályás sűrű vonal (követési-idő vizsgálathoz) ·
7, 8E, 105 busz · 70, 72, 79 trolibusz. Szándékosan kevert: csúcsidő-sűrű és
ritkább, pályás és buszos – hogy a mutatók eltérő viselkedése is látszódjon.

## Első mutatóötlet (bővebben: MODSZERTAN.md)

Nem „hány perc a késés”, hanem **megbízhatósági pontszám**: medián indulási késés +
P90 + a >5 perces késések aránya, sűrű vonalon a menetrendhez mért késés helyett
a **követési szabálytalanság** (CV → plusz várakozás másodpercben, utasnyelven).
Minden állításhoz megfigyelésszám tartozik.

## Bővítések (saját kérdéssel)

FUTÁR-becslés pontosságának mérése (saját kérdés), időjárás- és zavar-korreláció,
élő térkép, naptár, AI-asszisztens, riasztások push-szal.

## Bizonyítékok

- **Repó:** github.com/bozsikarmand/kesesfigyelo-apex (gitlab mirror)
- **Futó app:** helyi fejlesztői környezet: `http://localhost:8181/ords/r/kfg/kesfig/`
  (éles: OCI Always Free ADB + `kesesfigyelo.armands.dev` – telepítés alatt);
  indítás nulláról: README.md „Gyors kezdés”
- **Adatminta:** `samples/` – a fő aggregátumtáblák CSV-kivonatai
  (`scripts/export_samples.sql` újragenerálja)
