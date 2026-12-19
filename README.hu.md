[English](README.md) · **Magyar**

# Késésfigyelő (Oracle APEX)

A Késésfigyelő percenként gyűjti a budapesti közösségi közlekedés (BKK) valós
idejű adatait, és megmutatja: mely vonalakon, mikor és hol késnek a járatok, és ez mennyi többletvárakozást okoz az utasoknak.

**Minden az Oracle adatbázison belül fut:** a gyűjtő (DBMS_SCHEDULER +
UTL_HTTP), a feldolgozás (saját PL/SQL protobuf-dekóder), az adattárolás
(Oracle AI Database 26ai) és a webes felület (Oracle APEX) is. Indok: nincs
külön alkalmazásszerver, amely kieshet. A többnapos, felügyelet nélküli futást az adatbázis folyamatos futása biztosítja, és az app a
megszakítás nélküli futás idejét ezredmásodperc-pontosan mutatja.

Ez a három változat közül az első. Ugyanezt a rendszert később Laravelre
([budapest-transit-delays-laravel](https://github.com/bozsikarmand/budapest-transit-delays-laravel))
és Cloudflare-re ([budapest-transit-delays-v3](https://github.com/bozsikarmand/budapest-transit-delays-v3))
is átírtam.

Készült egy ASP.NET Core-port is C#-ban (Blazor, PostgreSQL):
[budapest-transit-delays-aspnet](https://github.com/bozsikarmand/budapest-transit-delays-aspnet).
Egyelőre helyben, Dockerben fut, nyilvános példánya nincs.

## Állapot

Aktív, 2026. Az 1.0-s kiadás 2026-10-26-án készült el; az azóta készült
bővítések [lent](#az-10-s-kiadás-2026-10-26-óta-készült-bővítések) olvashatók.

## Gyors indítás (helyi konténerek)

A teljes rendszer helyben, konténerekben fut: Oracle AI Database 26ai Free,
ORDS és APEX 26.2.

**Követelmények:** Docker és Compose v2 (vagy Podman és `podman compose`),
bash, kb. 20 GB szabad lemez, 4 GB RAM és internetkapcsolat az első
indításhoz. A gépen nem kell Oracle-fiók, SQLcl vagy Java.

```bash
git clone https://github.com/bozsikarmand/budapest-transit-delays-apex.git
cd budapest-transit-delays-apex
./run.sh up        # első futás: képek letöltése, APEX 26.2 letöltése és telepítése (kb. 15-25 perc)
./run.sh install   # KFG séma, APEX workspace, 103-as app (kb. 1 perc)
./run.sh test      # PL/SQL tesztcsomag (65 teszt, szintetikus adat, hálózat nélkül)
./run.sh demo      # szintetikus demóadat az utolsó 14 napra (BKK-kulcs nem kell)
```

A `make up install test demo` ugyanezt teszi. Utána:
http://localhost:8191/ords/r/kfg/kesfig/ (az app nyilvános, nincs
bejelentkezés). További parancsok: `./run.sh status`, `./run.sh sql`
(SQLcl-munkamenet KFG-ként), `./run.sh logs`, `./run.sh down` (leállítja a
konténereket, az adat megmarad), `./run.sh clean` (a köteteket is törli).

- **A demóadat** szintetikus, és így is van jelölve (`docker/demo_data.sql`).
  Az ütemezett jobok tiltva maradnak, így semmi nem hív külső API-t. A `test`
  a `demo` előtt fusson: a tesztek újraépítik a mai aggregátumokat és törlik a
  mai demósorokat (a `./run.sh demo` újra betölti őket).
- **App Builder:** http://localhost:8191/ords/apex, workspace `KFG`,
  felhasználó `KFG_ADMIN`, jelszó a `.env` `APEX_ADMIN_PASSWORD` értéke.
- **Élő gyűjtéshez** BKK-kulcs kell; a jobok indítása a `./run.sh sql`-ben:
  `@scripts/enable_jobs.sql`.
- **Verziók:** az APEXlang exporthoz APEX 26.2 kell. Az ORDS-kép nem
  tartalmaz APEX-et, ezért a compose fájl letölti az `apex_26.2_en.zip`-et az
  oracle.com-ról, és az ORDS-konténer az első indításkor telepíti. Az
  ORDS-képben lévő SQLcl (26.1) nem tud 26.2-es APEXlangot importálni, ezért
  az SQLcl 26.3 is letöltődik.

Kézi telepítés meglévő adatbázisba (Java 21 + SQLcl):
[docs/installation.hu.md](docs/installation.hu.md).

## Beállítások

A `./run.sh` az első futáskor a [.env.example](.env.example) alapján
létrehozza a `.env` fájlt, és legenerálja az üres jelszavakat. A `.env`-et a
git figyelmen kívül hagyja.

| Változó | Szerep |
|---|---|
| `ORACLE_PWD`, `KFG_PASSWORD`, `APEX_ADMIN_PASSWORD` | A konténer SYS-jelszava, a KFG séma jelszava, az App Builder jelszava (generált) |
| `DB_PORT`, `ORDS_PORT` | Gépoldali portok, csak 127.0.0.1-en (alapértelmezés: 1531 és 8191) |
| `BKK_API_KEY` | BKK FUTÁR-kulcs; az élő gyűjtéshez kötelező |
| `GROQ_API_KEY` | Bekapcsolja az AI-asszisztenst; az app többi része nélküle is működik |
| `NTFY_TOPIC` | ntfy.sh-téma a push-értesítésekhez; alapból üres, ekkor a csengő link rejtve marad |
| `REPLICATE_API_TOKEN` | Opcionális; csak a promóvideó generálásához kell |
| `APEX_ZIP_URL`, `DB_IMAGE`, `ORDS_IMAGE`, `SQLCL_ZIP_URL` | Opcionális felülírások a konténerekhez |

A kulcsokat a `./run.sh install` írja be az adatbázisba. A konténeres
környezeten kívül ugyanezt a `scripts/set_api_key.sh`, a
`scripts/set_groq_key.sh` és a `scripts/set_groq_credential.sh` végzi. A
kulcsok az adatbázisban vannak, sosem a kódban.

## Architektúra

```
                +------------------ ORACLE 26ai / ADB ------------------+
 BKK GTFS-RT    |  KFG_FETCH_RT      -> kfg_rt_raw (nyers BLOB)          |
 feedek ------> |  KFG_PARSE_RT      -> kfg_rt_* (feldolgozott)          |
 (TripUpdates,  |  KFG_FETCH_STATIC  -> kfg_st_* (statikus GTFS)         |
  VehiclePos,   |  KFG_BUILD_METRICS -> kfg_agg_* (mutatók)              |
  Alerts)       |  KFG_PROBE_APIS    -> kfg_api_status (API-egészség)    |
                |  KFG_DIGEST        -> kfg_daily_digest + ntfy push     |
 BKK GTFS zip ->|                                                       |
                |  103-as APEX app: 9 oldal + AI-asszisztens            |
                +-------------------------------------------------------+
```

Ütemezett jobok ([db/scheduler/jobs.sql](db/scheduler/jobs.sql)); tiltva
jönnek létre, a `scripts/enable_jobs.sql` kapcsolja be őket:

| Job | Ütemezés | Feladat |
|---|---|---|
| `KFG_FETCH_RT` | percenként | A GTFS-RT feedek letöltése a `kfg_rt_raw`-ba |
| `KFG_PARSE_RT` | percenként (:30 mp-kor) | A protobuf-adatok dekódolása a `kfg_rt_*` táblákba |
| `KFG_FETCH_STATIC` | naponta 03:40 | A statikus GTFS zip betöltése |
| `KFG_BUILD_METRICS` | óránként | Az utolsó 2 óra aggregátumainak inkrementális újraépítése |
| `KFG_BUILD_FULL` | naponta 03:30 | Teljes napi újraépítés biztosítéknak |
| `KFG_WATCHDOG` | 3 percenként | Újraindítja a gyűjtést, ha leállt |
| `KFG_FETCH_WEATHER` | 6 óránként | Időjárás az open-meteo-ról (kulcs nélkül) |
| `KFG_PROBE_APIS` | 15 percenként | A külső API-k állapotellenőrzése |
| `KFG_DIGEST` | naponta 04:45 | Reggeli összefoglaló és push-értesítés |

A legfontosabb döntések:

- **A nyers és a feldolgozott adat szigorúan külön van** (`kfg_rt_raw` vs
  `kfg_rt_*`). Ha a feldolgozás hibázik, a nyers adatból minden
  újraépíthető.
- **Deduplikáció** feed-szinten (egyedi kulcs és letöltés előtti ellenőrzés)
  és parse-szinten. Ugyanazt az adatot kétszer betölteni nem lehet; ezt teszt
  ellenőrzi.
- **Hibatűrés:** egy kiesett lekérdezés sosem állítja le a gyűjtőt. Minden
  hívás naplózva van, így a lyukak kimutathatók. A felügyeleti folyamat szükség esetén
  újraindítja a gyűjtést.
- **Retenció** a 20 GB-os Always Free keret betartásához: nyers payload 3 óra,
  STU 26 óra (2026-10-19-én 4 óráról emelve, mert a 4 órás ablakkal a napi
  újraépítés elveszítette a kora reggeli órákat), TU/VP 48 óra. Az
  aggregátumok véglegesen megmaradnak.
- **A késést számolom, nem kiolvasom:** a BKK nem tölti ki a `delay`
  mezőket, ezért a késés a menetrendi időkből adódik.

Az adatbázis-csomagok a [db/packages](db/packages) könyvtárban vannak:
`kfg_fetch` (gyűjtés), `kfg_gtfs_rt` (protobuf-dekóder), `kfg_parse`,
`kfg_gtfs_static`, `kfg_zip`, `kfg_metrics`, `kfg_notify` (ntfy), `kfg_conf`,
valamint a teszt-segédcsomagok, `kfg_test` és `kfg_test_enc`. A séma
leírása: [docs/database-schema.hu.md](docs/database-schema.hu.md).

## Választott vonalak (12+1)

| Vonal | Típus | Megjegyzés |
|---|---|---|
| 1, 2, 47 | villamos | több szakaszon, eltérő forgalommal |
| 4, 6 | villamos (betét) | a közös pálya betétjáratai – a különülésük is mérhető |
| 4-6 | villamos | a közös pályás sűrű vonal (csúcsidőben 2–3 percenként): a követésiidő-vizsgálathoz |
| 7, 8E, 105 | busz | 7: legforgalmasabb; 8E: csúcsidőben sűrű; 105: helyi gyűjtő |
| 70, 72, 79 | trolibusz | harmadik közlekedési mód, kisebb forgalommal |

A minta szándékosan kevert: csúcsidőben sűrű és ritka, kötöttpályás és buszos
vonalak együtt – így a mutatók eltérő viselkedése is látszik. A sűrű vonal a
4-6, ezért teljesül az „5 percnél gyakoribb" kritérium.

## Funkciók

Az APEX app (103-as alkalmazás) 9 oldalból és egy AI-asszisztensből áll:

1. **Áttekintő** – KPI-kártyák (átlagos medián késés, legjobb és legrosszabb
   vonal, a folyamatos rögzítés ideje ezredmásodperc-pontosan), riasztások,
   hálózati pontszám, napi alakulás, vonalankénti összesítés és az
   automatikus reggeli összefoglaló.
2. **Vonal részletesen** – óránkénti késés, megállónkénti halmozódás,
   headway-CV és többnapos nézet (napi alakulás, ma vs. tegnap).
3. **Térkép** – élő járművek (utolsó 3 perc) és megállónkénti késés
   rétegekkel.
4. **Elemzés** – Top 3 / Bottom 3, teljes rangsor, hiányzó járatok, a
   FUTÁR-becslés pontossága, eső vs. késés, zavarok vs. késés, előrejelzés.
5. **Összehasonlítás** – két tetszőleges vonal egymás mellett (grafikon és
   mutatók).
6. **Naptár** – vonalankénti napi pontszám, színkódolva.
7. **Adatminőség** – a folyamatosság bizonyítéka, óránkénti sikeresség, a
   lyukak és a külső API-k állapota.
8. **3 nap egyben** – minden riport a teljes gyűjtési időszakra,
   megfigyelésszámokkal.
9. **Funkciók** – az alapfunkciók és az extrák készültsége egy helyen.

Továbbá: **AI-asszisztens** (Select AI és Groq), **riasztások ntfy
push-sal**, **PWA** (telepíthető), **világos és sötét téma**,
**CSV-export** minden táblázathoz, valamint magyar/angol felület (lásd lent).

## Bizonyítékok és tesztek

- **Folyamatosság:** az Adatminőség oldalon ezredmásodperc-pontos számláló
  mutatja a megszakítás nélküli futást, a lyukak táblája üres marad.
  Definíció és mérési mód: [METHODOLOGY.hu.md](METHODOLOGY.hu.md).
- **Adatmennyiség:** minden számhoz megfigyelésszám tartozik. A
  `scripts/export_samples.sql` az aggregált adatot CSV-be menti; a
  [samples/](samples/README.md) csomag az élő rendszerből készült
  2026-10-18-án.
- **Hibakezelés:** a fejlesztés közben ténylegesen előfordult hibák
  (tárhelytelítődés, zárverseny a free tier CPU-ján) naplózva lettek és
  javítottam őket; a javítások a commit-előzményekben vannak.
- **Tesztek:** a [tests/](tests) 65 automatikus ellenőrzése lefedi a
  protobuf-dekódolást, a késésszámítást, a duplikátumszűrést és az
  aggregálást. Egy teszt azt ellenőrzi, hogy az inline megbízhatósági képlet
  és a `kfg_metrics.reliability_score` ugyanazt adja. Futtatás:
  `./run.sh test` vagy `scripts/run_tests.sh [kapcsolat]`.
- **Promóvideó:** AI-generált háttérfelvételekkel és magyar narrációval
  készült; a szkriptek: `scripts/build_promo_v3.py` és `scripts/narration.py`.
  Bemutató: [presentation/](presentation/kesesfigyelo.hu.html).

## Módszertan

A mutató nem „hány perc a késés", hanem **megbízhatósági pontszám** (medián +
P90 + az 5 percnél nagyobb késések aránya), mert egy elakadt jármű nem
torzíthatja el egy egész vonal képét. Sűrű vonalon a menetrendi késés helyett
a **követési szabálytalanságot** mérem (a CV-t plusz várakozási percre
váltva), mert az utas úgyis az elsőre száll fel. A teljes indoklás, a feed
csapdái (becslés vs. tényleges idő, eltűnő járatok, betétjáratok) és az
ismert korlátok: [METHODOLOGY.hu.md](METHODOLOGY.hu.md).

## Üzemeltetés

Az app nyilvános, és két független példányban fut, mindkettő saját
adatbázissal és üzemidő-számlálóval – ha az egyik lassul vagy karbantartás
alatt áll, a másik kint marad:

- **Elsődleges:** OCI Always Free Autonomous Database (Transaction
  Processing, eu-frankfurt-1), APEX 26.1 –
  https://g2a70dee9aecf2c-kesfigyel.adb.eu-frankfurt-1.oraclecloudapps.com/ords/r/kfg/kesfig/
- **Másodlagos:** MaxAPEX, Oracle AI Database 26ai Free, APEX 26.2 –
  https://kesesfigyelo-apex.armands.dev/ords/r/kfg/kesfig/

Bejelentkezés nem kell: az adatok nyilvánosak (BKK OpenData, CC BY 4.0), az
app csak olvas. Telepítési eszközök:

- A `scripts/build_app_variant.sh` és a `scripts/build_oci_variant.sh` a
  `build/apex-local` és `build/apex-oci` könyvtárba állítja elő az APEX
  változatokat (az OCI-példányon APEX 26.1 fut).
- A `scripts/deploy_maxapex.sh` egy futással telepít a MaxAPEX-példányra:
  felismeri az APEX-verziót, import előtt mentést készít, majd importálja az
  appot és beállítja a hitelesítő adatokat.
- A [deploy/root-redirect](deploy/root-redirect) egy Cloudflare Worker, amely
  a csupasz domaint az appra irányítja (`npx wrangler deploy --config
  deploy/root-redirect/wrangler.toml`).
- A `kfg-theme.js` statikus fájlt import után kézzel kell feltölteni, mert az
  APEXlang import a JS statikus fájlokat nem kezeli (lásd
  [docs/installation.hu.md](docs/installation.hu.md)).

## A repó felépítése

| Útvonal | Tartalom |
|---|---|
| `apex/` | A 103-as APEX app több fájlra bontott APEXlang exportként, plusz SQL-pillanatkép |
| `db/` | DDL, PL/SQL csomagok, ütemezett jobok, alapadatok, karbantartó szkriptek; `db/install.sql` |
| `docker/`, `docker-compose.yml`, `run.sh`, `Makefile` | Helyi konténeres környezet |
| `scripts/` | Telepítő, teszt-, build-, deploy-, kulcsbeállító és export-szkriptek |
| `tests/` | PL/SQL tesztcsomagok és a `run_tests.sql` |
| `samples/` | CSV-export az élő rendszerből |
| `deploy/` | Cloudflare Worker a domain-átirányításhoz |
| `docs/` | Telepítés, séma, fejlesztési irányok, tervek |
| `presentation/` | HTML-bemutató |

## Az 1.0-s kiadás (2026-10-26) óta készült bővítések

Az 1.0 után, folyamatos üzem közben készült új funkciók (a karbantartás és a
hibajavítások külön commitokban vannak):

**Kétnyelvű felület**
- Teljes app-fordítás (HU/EN): minden megjelenített szöveg (270+ üzenet)
  APEX text message magyarul és angolul; a nyelv a látogató böngészőjét
  követi.
- Nyelvváltó a fejlécben: zászlós legördülő menü (HU/EN), az aktív nyelv
  jelzésével, megjegyzett választással.
- Márkanév az angol felületen: „Delay Monitor".
- A szövegek kód nélkül szerkeszthetők: App Builder → Text Messages.

**AI-asszisztens**
- Minden oldalon elérhető (a buborék a globális oldalról jön).
- A kérdés nyelvén válaszol.
- Minden nyelven azonos válaszszerkezet: válasz → kulcsszámok
  megfigyelésszámmal → rövid értelmezés.
- Kizárólag eszközadatokból dolgozik; dátumot és számot nem talál ki, a
  hiányt kimondja.
- Az app pontszám-definíciója szerint rangsorol, így a „legpontosabb vonal"
  kérdésekre ugyanazt mondja, mint a kezdőlap kártyái.
- Bővített adateszközök: napi bontás, megbízhatósági pontszám,
  megfigyelésszám, P90.

**Megjelenítés és mérés**
- „Gyűjtés összesen" kártya: a folyamatossági számláló mellett a teljes
  gyűjtési idő a kezdő dátummal, a megszakításokkal együtt.
- Egységes pontszám-definíció: a legjobb/legrosszabb vonal kártyái, az
  AI-asszisztens és a pontszám-diagram ugyanazt a megbízhatósági mutatót
  használja; az inline képlet és a csomagfüggvény egyezését teszt őrzi.

## Ami szándékosan kimaradt

A natív Web Push (VAPID) és az OCI e-mail nincs megvalósítva; mindkettőt a
kulcs nélküli ntfy push helyettesíti. Ezeket és a további ötleteket a
[docs/roadmap.hu.md](docs/roadmap.hu.md) tartja nyilván.

## Licenc

A repóban nincs licencfájl. A közlekedési adatok forrása a BKK OpenData
(CC BY 4.0).

## Szerző

Bozsik Armand Viktor
