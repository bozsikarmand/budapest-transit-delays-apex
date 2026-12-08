# Késésfigyelő

**Írtam egy rendszert, amely percenként gyűjti a budapesti közösségi közlekedés
(BKK) valós idejű adatait, és megmutatja: melyik vonalon, mikor és hol romlik el
a menetrend – és mennyi plusz várakozást jelent ez az utasnak.**

Azért így építettem, hogy **minden az Oracle adatbázison belül fusson**: a gyűjtő
is (DBMS_SCHEDULER + UTL_HTTP), a feldolgozás is (saját PL/SQL protobuf-decoder),
az adattárolás is (Oracle 26ai), a webes felület is (Oracle APEX). Így nincs külön
alkalmazásszerver, amely kieshet – a „3 nap felügyelet nélkül" követelménye az
adatbázis folyamatos futásával teljesül, és ezt az appban, ezredmásodperc-pontosan
bizonyítom is.

## Quick start for reviewers (English)

The whole system runs locally in containers: Oracle AI Database 26ai Free,
ORDS and APEX 26.2. Requirements: Docker with Compose v2 (or Podman with
`podman compose`), bash, about 20 GB free disk, 4 GB RAM and internet access
for the first start. No Oracle account, SQLcl or Java is needed on the host.

```bash
git clone https://github.com/bozsikarmand/budapest-transit-delays-apex.git
cd kesesfigyelo-apex
./run.sh up        # first run: pulls images, downloads APEX 26.2 and installs it (about 15-25 min)
./run.sh install   # KFG schema, APEX workspace, app 103 (about 1 min)
./run.sh test      # PL/SQL test suite (65 tests, synthetic data, no network)
./run.sh demo      # synthetic demo data for the last 14 days (no BKK key needed)
```

`make up install test demo` does the same. Then open
http://localhost:8191/ords/r/kfg/kesfig/ (the app is public, no login).

- **Demo data** is synthetic and marked as such (`docker/demo_data.sql`). The
  scheduler jobs stay disabled, so nothing calls external APIs. Run `test`
  before `demo`: the tests rebuild today's aggregates and remove today's demo
  rows (`./run.sh demo` again restores them).
- **Passwords** are generated into `.env` on the first run (template:
  `.env.example`). App Builder: http://localhost:8191/ords/apex, workspace
  `KFG`, user `KFG_ADMIN`, password `APEX_ADMIN_PASSWORD` from `.env`.
- **Optional keys** in `.env`, applied by `./run.sh install`: `GROQ_API_KEY`
  enables the AI assistant (it needs your own Groq key; the rest of the app
  works without it); `BKK_API_KEY` allows live collection, started
  with `@scripts/enable_jobs.sql` in `./run.sh sql`; `NTFY_TOPIC` enables push
  notifications (empty by default, the bell link is hidden then).
- **Ports** (127.0.0.1 only): database 1531 (`localhost:1531/FREEPDB1`), ORDS
  8191; change them in `.env`. `./run.sh down` stops the containers,
  `./run.sh clean` also deletes the volumes.
- **Versions:** the APEXlang export needs APEX 26.2. The ORDS image does not
  contain APEX, so the compose file downloads `apex_26.2_en.zip` from
  oracle.com and the ORDS container installs it on its first start. The SQLcl
  in the ORDS image (26.1) cannot import 26.2 APEXlang, so SQLcl 26.3 is
  downloaded as well.

The rest of this README is in Hungarian. Manual installation into an existing
database: [docs/TELEPITES.md](docs/TELEPITES.md).

## Hogyan működik (architektúra)

```
                +------------------- ORACLE 26ai / ADB -------------------+
                |                                                        |
 BKK GTFS-RT    |  KFG_FETCH_RT (perc)  ->  kfg_rt_raw (NYERS BLOB)      |
 feedek  ------> |  KFG_PARSE_RT  (perc)  ->  kfg_rt_* (feldolgozott)    |
 (TripUpdates,   |  KFG_FETCH_STATIC (nap)-> kfg_st_* (statikus GTFS)     |
  VehiclePos,    |  KFG_BUILD_METRICS (óra)-> kfg_agg_* (mutatók)          |
  Alerts)        |  KFG_PROBE_APIS (15 perc)-> kfg_api_status (API-egészség)|
                |  KFG_DIGEST (naponta) -> kfg_daily_digest + ntfy push   |
                |                                                        |
                |  APEX app 103 (9 oldal + AI-asszisztens):              |
 BKK GTFS zip ->|  áttekintő · vonal · térkép · elemzés · összehasonlítás ·|
                |  naptár · adatminőség · 3 nap egyben · funkciók        |
                +--------------------------------------------------------+
```

A legfontosabb döntéseim:

- **Nyers és feldolgozott adat szigorúan külön** (`kfg_rt_raw` vs `kfg_rt_*`):
  ha a feldolgozás hibázik, a nyers adatból minden újraépíthető.
- **Deduplikáció** feed-szinten (unique kulcs + fetch-előtti ellenőrzés) és
  parse-szinten – ugyanazt az adatot kétszer betölteni nem lehet (teszteltem).
- **Hibatűrés**: egy kiesett lekérdezés sosem állítja le a gyűjtőt; minden
  hívás naplózva, a lyukak kimutathatók. Egy hárompercenkénti őrfolyamat
  magától újraindítja a gyűjtést, ha kell.
- **Retenció** (a tárhely kordában tartásához): nyers payload 3 óra, STU 26 óra
  (2026-10-19: 4 óráról emelve — a 4 órás ablakkal a napi újraépítés
  elveszítette a kora reggeli órákat),
  TU/VP 48 óra; az aggregátumok véglegesen megmaradnak – így a 20 GB-os Always Free
  keret bőven elég hónapokra.

## Éles környezet

**Az app él és nyilvános – két példányban:**

- **Elsődleges (OCI Always Free):**
  https://g2a70dee9aecf2c-kesfigyel.adb.eu-frankfurt-1.oraclecloudapps.com/ords/r/kfg/kesfig/
  OCI **Always Free Autonomous Database** (Transaction Processing, eu-frankfurt-1),
  APEX 26.1.5.
- **Másodlagos (MaxAPEX, saját szerver):**
  https://kesesfigyelo-apex.armands.dev/ords/r/kfg/kesfig/
  (közvetlenül: https://hermes.maxapex.net/ords/r/kfg/kesfig/)
  Oracle AI Database 26ai Free + APEX 26.1.4, dedikált erőforrásokkal.

Mindkettő önállóan gyűjt és számol (külön adatbázis, külön üzemidő-számláló) –
ha az egyik lassulna vagy karbantartás alatt állna, a másik akkor is kint marad.
Bejelentkezés nélkül, bárki megtekintheti – az adatok nyilvánosak
(BKK OpenData, CC BY 4.0), az app csak olvas. A helyi fejlesztői környezetem
Oracle 26ai + APEX 26.2 konténer (indítás: docs/TELEPITES.md).

## Választott vonalak (12+1)

| short | típus | megjegyzés |
|---|---|---|
| 1, 2, 47 | villamos | több szakaszon, eltérő forgalommal |
| 4, 6 | villamos (betét) | a közös pálya betétjáratai – a különülésük is mérhető |
| 4-6 | villamos | a közös pályás sűrű vonal (csúcsidőben 2–3 percenként): a követési-idő vizsgálathoz |
| 7, 8E, 105 | busz | 7: legforgalmasabb; 8E: csúcsidőben sűrű; 105: helyi gyűjtő |
| 70, 72, 79 | trolibusz | harmadik jellegű mód, kisebb forgalommal |

**Szándékosan kevertem a mintát:** csúcsidőben sűrű és ritka, pályás és buszos
vonalak együtt – így a mutatók eltérő viselkedése is látszik. A sűrű vonal a
4–6 (csúcsidőben 2–3 percenként) – az „5 percnél gyakoribb" kritérium ezért.

## Amit az app tud (9 oldal + AI)

1. **Áttekintő** – KPI-kártyák (átlagos medián késés, legjobb/legrosszabb vonal,
   folyamatos rögzítés ideje ezredmásodperc-pontosan), riasztások, hálózati pontszám,
   napi alakulás, vonalankénti összesítés, **reggeli automatikus összefoglaló**.
2. **Vonal részletesen** – óránkénti késés, megállónkénti halmozódás, headway-CV,
   és a **többnapos nézet** (napi alakulás + ma vs tegnap).
3. **Térkép** – élő járművek (utolsó 3 perc) + megállónkénti késés rétegekkel.
4. **Elemzés** – Top3/Bottom3, teljes rangsor, hiányzó járatok, FUTÁR-becslés
   pontossága (a saját kérdésem), eső vs késés, zavarok vs késés, előrejelzés.
5. **Összehasonlítás** – két tetszőleges vonal egymás mellett (grafikon + mutatók).
6. **Naptár** – vonalankénti napi pontszám, színkódolva.
7. **Adatminőség** – a folyamatossági bizonyíték, az óránkénti sikeresség, a
   lyukak, és a **külső API-k állapotkijelzője**.
8. **3 nap egyben** – minden riport a teljes gyűjtési időszakra,
   megfigyelésszámokkal.
9. **Funkciók** – az alapfunkciók és az extrák készültsége egy helyen.

Plusz: **AI-asszisztens** (Select AI + Groq), **riasztások ntfy push-szal**,
**PWA** (telepíthető), **világos/sötét téma**, **CSV-export** minden táblázathoz.

## Ahol a szavakat adatokkal tudom alátámasztani

- **Folyamatosság**: az Adatminőség oldalon ezredmásodperc-pontos számláló
  mutatja, hogy
  a rögzítés megszakítás nélkül fut; a „lyukak" tábla üresen marad. Definíció és
  mérési mód: MODSZERTAN.md.
- **Adatmennyiség**: minden állításhoz megfigyelésszám tartozik; a
  `scripts/export_samples.sql` a teljes aggregált adatot CSV-be menti
  (a `samples/` csomag az élő rendszerből készült).
- **Hibakezelés**: a fejlesztés során ténylegesen előfordult hibák
  (tárhelytelítődés, zárfajta-verseny a free tier CPU-ján) naplózva lettek,
  javítottam őket, és a megoldás benne van a repóban (commit-üzenetek).
- **Tesztek**: 64 automatizált teszt a kulcslogikára (protobuf-dekódolás,
  késésszámítás, duplikátumszűrés, aggregálás) – zöld.
- **Promóvideó**: AI-generált háttérfelvételekkel és magyar narrációval;
  a legyártásának lépései is benne vannak a repóban.

## Miért így döntöttem – módszertan

A mutatót nem „hány perc a késés"-re, hanem **megbízhatósági pontszámra** cseréltem
(medián + P90 + >5 perc aránya), mert egy elakadt jármű nem torzíthatja el az
egész vonal képét; sűrű vonalon pedig a menetrendi késés helyett a **követési
szabálytalanságot** (CV → plusz várakozás perc) mérem, mert az utas úgyis felszáll
az elsőre. A teljes indoklás, a feed-beli csapdák (becslés vs. tényleges idő,
eltűnő járatok, betétjáratok) és az ismert korlátok: **MODSZERTAN.md**.

## Repó és reprodukálhatóság

Nyilvános repó, fokozatos commit-előzménnyel: **github.com/bozsikarmand/budapest-transit-delays-apex**
(mirror: gitlab.com/bozsikarmand/budapest-transit-delays-apex). Nulláról telepítés
konténerben: `./run.sh up && ./run.sh install && ./run.sh test && ./run.sh demo`
(lásd fent, Quick start); meglévő adatbázisba kézzel: `docs/TELEPITES.md`.

## Az 1.0-s kiadás (2026-10-26) óta készült bővítések

Az 1.0-s kiadás után, folyamatos üzem közben készült új funkciók
(csak a funkciók – a karbantartás és hibajavítások külön commit-okban):

### Kétnyelvű felhasználói felület
- **Teljes app-fordítás (HU/EN)** – minden megjelenített szöveg (270+ üzenet)
  APEX text message-be került, magyarul és angolul; a nyelv a látogató
  böngészője szerint automatikusan vált
- **Nyelvváltó a fejlécbe** – zászlós legördülő menü (HU/EN), az aktív nyelv
  jelzésével, perzisztens választással
- **Márkanév-fordítás** – angol UI-n „Delay Monitor"
- **Kód nélkül szerkeszthető szövegek** – App Builder → Text Messages

### AI-asszisztens fejlesztések
- **Minden oldalon elérhető** – a buborék a globális oldalról jön
- **Nyelvkövetés** – a felhasználó kérdésének nyelvén válaszol
- **Egységes válaszstruktúra** – válasz → kulcsszámok megfigyelésszámmal →
  rövid értelmezés, minden nyelven azonosan
- **Adatbizos válaszok** – kizárólag eszközadatokból dolgozik, dátumot és
  számot sem fabrikál, hiányt kimondja
- **Az app pontszám-definíciója szerint rangsorol** – a „legpontosabb vonal"
  kérdésekre ugyanazt mondja, mint a kezdőlap kártyái
- **Bővített adateszközök** – napi bontás, reliability pontszám,
  megfigyelésszám, P90

### Megjelenítés és mérés
- **„Gyűjtés összesen" kártya** – a folyamatossági számláló mellett a teljes
  gyűjtési idő a kezdeti dátummal, megszakadásokkal együtt
- **Egységes pontszám-definíció** – a „Legjobb/Legrosszabb vonal ma" kártyák,
  az AI és a pontszám-diagram ugyanazzal a reliability-mutatóval dolgozik
  (inline képlet ↔ csomagfüggvény egyezését teszt őrzi)

## Ami szándékosan kimaradt (és hogyan tovább)

A FEJLESZTÉSI-IRANYOK.md-ben vezetem: natív Web Push (VAPID) és OCI e-mail –
mindkettőhöz működő helyettesítőm van (ntfy-s kulcsnélküli push), ezek a
továbbfejlesztés lehetőségei. További ötletek ugyanott.

---

*Készítette: Bozsik Armand Viktor · Adatforrás: BKK OpenData (CC BY 4.0) ·
A rendszer folyamatosan, élő adatot gyűjt.*
