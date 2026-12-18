[English](METHODOLOGY.md) · **Magyar**

# Módszertan – Késésfigyelő

Ebben a dokumentumban elmesélem, **hogyan és miért mérem** a megbízhatóságot:
a mutatók definícióját, a döntéseim indoklását és az ismert korlátokat. Ez
egyben a válaszom arra, hogy a „hány perc
a késés" kiindulóponton túl mit építettem és miért.

## 1. Adatforrás és annak természete

- **Statikus GTFS** (`kfg_st_*`): menetrend, a BKK nyilvános, kulcs nélkül
  letölthető ZIP-je naponta frissül (a rendszer naponta 03:40-kor újratölti).
- **GTFS-Realtime** (`kfg_rt_*`):
  - `TripUpdates`: járat- és megállószintű **késésbecslés** (`delay` mező,
    másodperc, a menetrendi induláshoz/érkezéshez képest), abszolút
    becsült időponttal (`time`), bizonytalansággal (`uncertainty`).
  - `VehiclePositions`: járműpozíció, aktuális megálló, jármű-állapot
    (`INCOMING_AT / STOPPED_AT / IN_TRANSIT_TO`), fedélzeti timestamp.
  - `Alerts`: forgalmi zavarok.

### 1.1 A feed becslést vagy tényleges időt ad?

Három, az adatban rejtve lévő tulajdonság, amit a nyers feedből kellett észrevenni
(lásd: MODSZERTAN-adatcsapdák):

1. **A BKK TripUpdatese a `delay` mezőt nem (vagy szinte nem) tölti ki** – a
   StopTimeEventben csak az abszolút becsült időpont (`time`, epoch mp) áll.
2. **A menetrendi referencia a realcity kiterjesztésben érkezik**
   (`gtfs-realtime-realcity.proto`, mező 1006): `scheduled_arrival` /
   `scheduled_departure`. Így a késés közvetlenül a feedből számítható:
   `késés = becsült indulás − menetrendi indulás` (mindkettő epoch mp).
3. **Az RT `trip_id` FUTÁR-belső azonosító, de gyakran megegyezik a statikus
   GTFS `trip_id`-vel** (~64% az élő adatban; a hosszú összetett id-k extra
   járatok). Ezért a `kfg_trip_map` **közvetlen azonosító-egyezéssel** párosít,
   és a statikus `stop_times`-ból pótolja a menetrendi indulást ott, ahol a
   realcity-kiterjesztés nem küldi (pl. a 4-6 esetében egyáltalán nem).
   A hiányzó-járat elemzés ettől függetlenül vonal+óra szinten marad.

**Statikus idők és az elfogadott sáv:** a statikus indulási idő a GTFS
szolgáltatási nap kezdetétől számít, ami budapesti idő szerint dél mínusz 12 óra.
Az óraátállítás két napján ez egy órával eltér az éjféltől. A −5 perc és +3 óra
közötti sávon kívüli késés hibás adat, és egyik késésmutatóba sem számít bele.

A `VehiclePositions` timestampje a **fedélzeti GPS-állapot** ideje: ez közelebb
áll a tényleges eseményhez.

**Döntés – „mikor indult el valóban egy jármű egy megállóból?":** két
megfigyelési csatornát külön kezelünk:
- *Becslés-alapú* indulási késés: a TripUpdates `departure.delay` (percenkénti
  mintából, a járat teljes útvonalára).
- *Esemény-alapú* indulás: a VehiclePositions sorok időrendi feldolgozásával –
  ha egy jármű `STOPPED_AT` állapotból (`stop_id` = S) átmegy `IN_TRANSIT_TO`
  állapotba a következő mintában, akkor az az első olyan minta **fedélzeti
  timestampje** az indulás ideje S-ből. Ez a módszer később pontosabb, de a
  60 mp-es mintavételezés miatt kb. ±1 perces felbontású.

### 1.2 Eltűnő és meg nem jelentő járatok

- Ha egy járat az adatból eltűnik, majd visszatér: a megállószintű
  `schedule_relationship` figyelésével és az érintett szakasz különjelölésével
  kezeljük (a `NO_DATA`/`SKIPPED` értékek és a hiányzó minták számolva).
- Ha egy járat egyáltalán nem jelenik meg az adatban: a tervezett (statikus)
  és megfigyelt járatok összevetésével, naponként és vonalanként
  (`kfg_agg_missing`).

## 2. A megbízhatósági mutatóim (definíció és hangolás az adatok alapján)

Minden mutató mögött ott a **megfigyelésszám** (`obs_count`).

### 2.1 Vonali pontosság, óránként (`kfg_agg_route_hour`)

- `medián_dep_delay`: az órában mért indulási késések **mediánja** (mp) –
  a medián ellenáll a kiugró értékeknek (elakadt járművek, végállomási
  várakozások).
- `p90_dep_delay`: 90. percentilis – a „rossz nap" mutatója.
- `pct_dep_gt5`: az 5 percnél nagyobb késésű megálló-megfigyelések aránya (%).
- `avg_dep_delay`: átlag (érzékeny a torlódások hosszára, ezért csak
  kiegészítő).

**Reliability pontszám (0–100, v0):**
`100 − min(átlag_késés,600)/600·50 − (>5perc_arány)/100·50`
– azaz max. 50 pont levonható az átlagos késésért (10 perc fölött teljes),
és max. 50 a gyakori nagy késésekért. *A v0 súlyokat az első adatnapok után
kalibráljuk és itt dokumentáljuk a változást.*

### 2.2 Sűrű vonal – követési idő (4–6)

Menetrendi késés helyett az **utas szempontból releváns mutató a várakozás**:
szabályos H perces követésnél az átlagos várakozás H/2; szabálytalan követésnél
(irregularitási együttható CV = szórás/átlag):

  E[várakozás] ≈ (H/2)·(1 + CV²),  **plusz várakozás ≈ (H/2)·CV²**

A járműpozíciók alapján azonos megálló-érkezési események páronkénti időkülönbségéből
számolunk headway-sorozatot irányonként, és ebből H és CV-t (csúcsidőre és
egész napra is).

### 2.3 Késéshalmozódás a vonal mentén

Megállószakaszonként (irány + stop_sequence pár) az indulási késés
átlaga/mediánja: ahol a késés **keletkezik**, ott a szakasz-késés ugrása
növekszik, nem csak az összkésés.

### 2.4 Hiányzó járatok (`kfg_agg_missing`)

Mivel az RT `trip_id` FUTÁR-belső azonosító (1.1), a tervezett és a megfigyelt
járatok **vonal+óra szinten, darabszámként** vethetők össze: a statikus
menetrendből a szolgáltatási napon üzemelő járatok első indulásának órája,
az RT-ből az órában látott különböző járatok száma. A különbség lehet
valódi kiesés vagy azonosítási határ – ezért a táblázat mellett mindig ott
a megfigyelésszám.

## 2.5 A saját kérdésem – mennyire pontos a FUTÁR késésbecslése?

**Kérdés:** a feed `departure_time` mezője előrejelzés. Elég-e hinni neki?

**Módszer:** ugyanazon FUTÁR `trip_id` alapján összepárosítottuk a becsült
indulást (`kfg_rt_stop_time_update.departure_time`) a tényleges megálló-érkezéssel
(a jármű első `STOPPED_AT` perce). Csak **őszinte előrejelzést** nézünk: az
esemény előtt legalább 5 perccel készült legfrissebb becslést. A |hiba| > 30 perc
párosításokat eldobjuk (hibás egyeztetés). Eredmény: `kfg_agg_forecast`.

**Első eredmény (élő adat):** a becslés medián abszolút hibája vonalanként
**18–40 mp**, a becslések **~70–90%-a 1 percen belül** talál – a FUTÁR
előrejelzése meglepően pontos. (Korlát: a minta az estére esik; a csúcsidős
pontosságot a többnapos adatból kalibráljuk.)

## 3. „Utasnyelv": így fordítom le a mutatót plusz várakozásra

- Ritkább vonal (H > 5 perc): a menetrendi induláshoz mért késés ≈ közvetlen
  plusz várakozás (ha a járatot menetrend szerint várja az utas).
- Sűrű vonal: a követési szabálytalanság + konkrét járatkiesés számít –
  lásd 2.2.
- Minden vonalra: „átlagosan ennyi perc plusz várakozás óránként" =
  `avg_dep_delay`-ből és a headway-CV-ből számolt érték, az oldalon
  szövegesen is megjelenítve.

## 4. A gyűjtési döntéseim

- **Miért Oracle 26ai / Autonomous Database (és nem PostgreSQL)?** Kézenfekvő
  választás a PostgreSQL lett volna, Oracle viszont az a technológia, amiben a
  legmélyebben otthon vagyok (APEX, PL/SQL, DBMS_SCHEDULER), így erre esett a
  választásom. Az egyetlen fontos eltérés, ami számít: a mutatók és a
  módszertan adatbázis-függetlenek; a gyűjtő az adatbázison belül fut mindkettőn
  (DBMS_SCHEDULER vs. pg_cron). A döntés indoka: az APEX webfelület és a
  PL/SQL-feldolgozás egy adatbázisban, külön szerver nélkül – így a felügyelet nélküli futás az adatbázis futásával azonos feltétel. (Ha PostgreSQL
  kellene, a gyűjtő egy pg_cron + plpython/psql változatban ugyanígy épülne.)

- **A vonalak kiválasztása (12+1):** 1, 2, 47 villamos · 4–6 közös pálya a
  sűrű vonalhoz (csúcsidőben 2–3 percenként – az 5 percnél gyakoribb kritérium
  ezért) · 7, 8E, 105 busz · 70, 72, 79 trolibusz. Szándékosan kevertem:
  pályás és buszos, csúcsidőben sűrű és ritka, így a mutatók eltérő viselkedése
  is láthatóvá válik. A „4" és „6" betétjáratok külön sorok maradnak, hogy a
  közös pálya (route 3046) és a betétek különülése is mérhető legyen.

## 4. A gyűjtési döntéseim

- **Gyakoriság**: 60 mp (TU+VP), Alerts 5 percenként. Indoklás: a FUTÁR feedje
  kb. 10–20 mp-en frissül; 60 mp a perces schedulerrel megbízhatóan tartható, a
  BKK irányelveivel (ne terheld) összhangban van; az esemény-detektáláshoz
  (indulás) ±1 perc pontosságot ad.
- **Hol fut**: az adatbázison belül (DBMS_SCHEDULER), élesben Oracle Cloud
  Always Free Autonomous Database (eu-frankfurt-1). A „hol fusson" kérdésnél
  három opciót mérlegeltem: a saját gépem azért esett ki, mert a többnapos, felügyelet nélküli futást tenné kockázatosabbá (alvás, újraindulás);
  a GitHub Action perces ütemezésre nem való, és az adatbázist akkor is
  máshol kellene tartani. Az OCI Always Free azért nyert: nulla forintért
  ad egy 7/24 adatbázist ÉS a hozzá tartozó APEX-webfelület tárhelyét egyben
  – nincs külön hoszt, amely kieshet, a gyűjtő életciklusa az adatbáziséval
  azonos, és a 3 napos futás a laptopomtól teljesen függetlenül bizonyítható.
- **Újrafuttathatóság**: nyers BLOB + `parse_status` állapotgép + unique
  kulcsok; a parse tetszőlegesen újraindítható.
- **Retenció** (a tárhely-igény kordában tartásához): nyers payload 3 óra
  (a parse percen belül lefut, hibakereséshez ennyi bőven elegendő),
  `DUPLICATE` payload azonnal törlődik; STU **26 óra** (2026-10-19: 4 óráról
  emelve — a 4 órás ablak mellett a teljes-napi újraépítések a nap végén
  elveszítették a kora reggeli órákat; a 26 óra minden órai futáskor fedezi
  a teljes budapesti napot), TU/VP 48 óra, alertek 48 óra; az aggregátumok
  véglegesen megmaradnak. A nyers payload a
  legnagyobb fogyasztó (~0,5 GB / 3 óra), így a teljes rendszer
  állandó tárhely-igénye jóval 2 GB alatt marad – az OCI Always Free ADB
  20 GB-os kerete tetszőlegesen soká elegendő.
- **Folyamatossági bizonyíték**: a `kfg_vw_uptime` nézet a jelenlegi,
  megszakítás nélküli rögzítés kezdetét és hosszát adja
  ezredmásodperc-pontossággal. Megszakításnak a TRIP_UPDATES és
  VEHICLE_POSITIONS feedek sikeres (HTTP 200) lekérdezései között 5
  percnél hosszabb szünet minősül (a gyűjtő percenként fut). Az
  Adatminőség oldalon és a kezdőlap KPI-k között is látható; a „Lyukak"
  tábla ugyanezen feedek óránkénti sikeres-lekérdezésszámát veti össze
  a várható ~60-cal.

## 5. Az ismert korlátaim (őszintén)

- **Menetrend szerinti időpont két forrásból**: a késést a feed `StopTimeUpdate`-jainak
  `schedule_relationship`-adata (realcity-kiterjesztés) adja; ha hiányzik, a
  statikus GTFS `stop_times`-ából számoljuk (`kfg_trip_map`-on át). Amíg a
  statikus betöltés folyamatban van / új instance-nél, egyes vonalaknál (pl. a
  4-6-nál, amelynek STU-i gyakran menetrend szerinti időpont nélkül jönnek) a medián késés
  átmenetileg NULL lehet megfigyelésszám mellett is - ez indulási állapot,
  nem hiba; az óránkénti build a következő körben kitölti.
- **Az „8E 0 perc" jelenség**: a FUTÁR a hétvégén is küldhet **D-betűs
  (dinamikusan hozzáadott) járatokat** olyan route_id-kra, amelyek menetrend
  szerint nem közlekednek - ezekhez nincs menetrend szerinti időpont, így a késésük
  0/NULL, az obs-számuk viszont magas. A jelenség a BKK feed sajátossága,
  a rendszer hűen rögzíti.
- **OCI Always Free ADB (0,2 ECPU) sajátosságok**: a perces parse job hosszan
  tartja a `LOCK_PARSE`-t - a statikus betöltő ezért saját zárat
  (`LOCK_FETCH_STATIC`) kapott; a nagy betöltés a perces jobokkal deadlockot
  (ORA-12860) válthat ki - retry-val kezeljük; az 5,3M soros stop_times
  feltöltéséhez FORALL batch-ek kellenek (soronkénti insert órákig tartana).
- A `TripUpdates.delay` **becslés**: a vonal elején (nagy `uncertainty`)
  kevésbé megbízható; ezért medián + P90, nem max.
- 60 mp-es mintavételezés: az esemény-időpontok ±1 perc; a headway-CV ennek
  megfelelően enyhén torzított (a mintavételi zajt a CV-becslésnél
  figyelembe vesszük).
- Az eltűnő járművek oka (GPS-hiba vs. tényleges kiesés) a feedből nem
  dönthető el: a `schedule_relationship` és az ismétlődés vizsgálatával
  becsüljük, és a bizonytalanságot jelöljük.
- A statikus GTFS betöltése (410 MB stop_times, PL/SQL) percekig tart -
  ezért fut éjjel 3:40-kor.
- Minden tárolt idő UTC (a scheduler-job sessionök és az SQLcl session
  időzónája eltért - lásd a történetet a repóban); a megjelenítés Europe/Budapest.
