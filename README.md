# Késésfigyelő

Budapesti közösségi közlekedés (BKK) valós idejű adataiból épülő elemző rendszer:
**melyik vonalon, mikor és hol romlik el a menetrend – és mennyi plusz várakozást
jelent ez az utasnak?**

A rendszer teljes egészében az **Oracle adatbázison belül** fut: a gyűjtő is
(DBMS_SCHEDULER + UTL_HTTP), a feldolgozás is (tiszta PL/SQL protobuf-decoder),
az adattárolás is (Oracle 26ai), a webes felület is (Oracle APEX). Nincs külön
alkalmazásszerver, amely kieshet.

## Architektúra

```
                +------------------- ORACLE 26ai / ADB -------------------+
                |                                                        |
 BKK GTFS-RT    |  KFG_FETCH_RT (perc)  ->  kfg_rt_raw (NYERS BLOB)      |
 feedek  ------> |  KFG_PARSE_RT  (perc)  ->  kfg_rt_* (feldolgozott)    |
 (TripUpdates,   |  KFG_FETCH_STATIC (nap)-> kfg_st_* (statikus GTFS)     |
  VehiclePos,    |  KFG_BUILD_METRICS (óra)-> kfg_agg_* (mutatók)          |
  Alerts)        |                                                        |
                |  APEX webalkalmazás (áttekintő / vonal / térkép / elemzés /  |
 BKK GTFS zip ->|  naptár / adatminőség / funkciók oldalak + AI-asszisztens) |
                +--------------------------------------------------------+
```

- **Nyers és feldolgozott adat szigorúan külön** (`kfg_rt_raw` vs `kfg_rt_*`):
  egy hibás feldolgozás után a nyers adatból minden újraépíthető.
- **Deduplikáció** feed-szinten (`feed_type` + feed saját `timestamp` unique
  index + fetch-előtti ellenőrzés) és parse-szinten (unique kulcsok
  `(raw_id, entitás)` szinten).
- **Hibatűrés**: egy kiesett lekérdezés / hibás válasz sosem állítja le a
  gyűjtőt – minden kísérlet naplózva, az adatminőség-nézet mutatja a lyukakat.

## Hozzáférés

**Éles (OCI Always Free ADB, eu-frankfurt-1):** https://g2a70dee9aecf2c-kesfigyel.adb.eu-frankfurt-1.oraclecloudapps.com/ords/r/kfg/kesfig/
(Cloudflare-aldomain a kesesfigyelo.armands.devhez később köthető.)


Az app **nyilvános, bejelentkezés nélkül** használható - a megjelenített adatok
mind nyilvánosak (BKK OpenData, CC BY 4.0), és az app írni semmit sem enged.
(Döntés + indok: docs/FEJLESZTESI-IRANYOK.md.)

## Gyors kezdés (fejlesztői környezet)

1. Oracle 26ai + APEX (pl. [UC Local APEX Dev](https://github.com/United-Codes/uc-local-apex-dev))
   vagy OCI Always Free Autonomous Database.
2. `KFG` séma létrehozása (APEX workspace-kel együtt).
3. Telepítés:
   ```bash
   ./scripts/install.sh <sqlcl-kapcsolatnév>
   ```
4. Hálózati ACL (SYS/DBA joggal, egyszer):
   ```bash
   podman exec <db-konténer> sqlplus -s / as sysdba @/tmp/grant_network.sql KFG
   ```
5. API kulcs beállítása (`.env`-ből, a kulcs sosem kerül a repóba):
   ```bash
   cp .env.example .env   # BKK_API_KEY kitöltése
   ./scripts/set_api_key.sh
   ```
6. Jobok engedélyezése:
   ```sql
   @scripts/enable_jobs.sql
   ```
7. Tesztek:
   ```bash
   ./scripts/run_tests.sh
   ```

> **Tárhely**: a `TBS_KFG` tablespace datafile-jának autoextend plafonja legyen
> nagyobb a nyers adatnál (helyi konténerben 32 GB-ra állítva) – a payload-retenció
> (3 óra) mellett a rendszer állandó igénye jóval 2 GB alatt marad, de a churn
> ideiglenesen kitöltheti a korlátozott fájlt (ORA-01654 esetén lásd MODSZERTAN.md 4.).

## Környezeti változók

Lásd [.env.example](.env.example). A BKK kulcs az `opendata.bkk.hu`-n
regisztráció után igényelhető; a rendszer a `?key=...` paramétert használja.

## Választott vonalak (12)

| short | típus | megjegyzés |
|---|---|---|
| 1, 2, 4, 6, 47, 51 | villamos | 4 és 6: közös pálya = sűrű vonal a követési-idő vizsgálathoz |
| 7, 8E, 105 | busz | 7: legforgalmasabb; 8E: csúcsidőben sűrű |
| 70, 72, 79 | trolibusz | |

A sűrű (5 percnél gyakoribb) vonal: **4–6** (csúcsidőben 2–3 percenként).

## Push-értesítés (ingyenes)

A riasztásokhoz **ntfy.sh**-integráció tartozik (kulcs és regisztráció nélküli,
nyílt push-szolgáltatás; saját gépren is hosztolható): feliratkozás az
`ntfy.sh/kesesfigyelo` témára → új riasztáskor azonnali push. A téma és a
szolgáltatás URL-e a `kfg_config`-ban állítható (`NTFY_TOPIC`, `NTFY_BASE_URL`).

## Külső API-k állapota (egészségügyi kijelző)

Az Adatminőség oldalon kártyák mutatják az összes használt külső szolgáltatás
működőképességét: **BKK GTFS-RT gyűjtő** és **statikus GTFS** (az élő
gyűjtő naplójából), valamint **Groq** (AI-asszisztens), **ntfy.sh** (push) és
**open-meteo** (időjárás) – utóbbiakat a 15 percenként futó `KFG_PROBE_APIS`
scheduler job méri (`kfg_fetch.probe_apis`, eredmény: `kfg_api_status`).
A kártyákon: státusz (✓/⚠/✗), az elmúlt 24 óra sikeres/sikertelen aránya,
az utolsó sikeres próba ideje és a késleltetés ms-ban. (A Groq kulcsa az APEX
credentialben él, ezért a probe a 401-es választ is „elérhető"-nek veszi.)

## Folyamatossági bizonyíték

A rendszer azt is **bizonyítja**, hogy a rögzítés megszakítás nélkül fut: a
`kfg_vw_uptime` nézet a jelenlegi futási szakasz kezdetét és hosszát adja
**ezredmásodperc-pontosan** (nap/óra/perc/mp/ms). Megszakításnak a
TRIP_UPDATES és VEHICLE_POSITIONS feedek sikeres lekérdezései közt 5 percnél
hosszabb szünet minősül. Látható:
- a kezdőlapon a KPI-k között („Folyamatos rögzítés” kártya),
- az Adatminőség oldalon részletes táblázattal és magyarázattal,
- a „Lyukak” tábla pedig az óránkénti sikeres-lekérdezésszámot veti össze a
  várható ~60-cal (üres = hibátlan működés). Definíció: MODSZERTAN.md, 4. szakasz.

## Világos / sötét téma

A fejléc jobb szélén kapcsoló vált a **Vita - Dark** beépített sötét stílus és
az alapértelmezett világos **Iris** között. Nyilvános appban a szerveroldali
stíluspreferencia a közös `apex_public_user`-hez kötődne (egy látogató váltása
mindenkire kihatna), ezért a választás **kliensoldalon**, a böngésző
`localStorage`-ában él (látogatónként, újratöltés után is megmarad): a
`kfg-theme.js` statikus fájl cseréli le a téma-stílus CSS-t
(`Iris.min.css` ↔ `Vita-Dark.min.css`). Ismert korlát: a diagramok rögzített
(világos) palettája sötét módban egyelőre nem vált.

## Promóvideó

A repó tartalmazza a promóvideó reprodukálható pipeline-ját is:
- `scripts/screenshots.py` – képernyőképek az appoldalakról (Playwright)
- `scripts/build_promo_v3.py` – összeállítás: képernyőképek + AI b-roll
  (Replicate `P-Video`) + narráció, xfade-vágás, feliratok, libx264
- `scripts/narration.py` – narrációs szöveg (magyar, edge-tts Noemi-hang)
- `scripts/build_promo.sh` – korai ffmpeg-only változat (történeti)
- a generált médiafájlok (`media/`) gitignore-olva; a videó a Replicate-es
  verzióval ~60 mp, 1080p, kb. 1 USD AI-költség mellett készült

## AI asszisztens (Select AI)

Az app tartalmaz egy AI Agentet ("Késésfigyelő asszisztens", magyar
system prompttal) és egy **Groq** GenAI szolgáltatást
(`openai/gpt-oss-120b`, OpenAI-kompatibilis API). A Groq API kulcs a
repóba NEM kerül be:

```bash
# .env-be: GROQ_API_KEY=gsk_...
./scripts/set_groq_key.sh      # titkon beállítja a workspace credentialt
```

Az asszisztens megnyitásához az app 1. oldalán a gombra egy dinamikus akciót
kell kapcsolni (Page Designer: gomb → Create Dynamic Action → Action:
**Show AI Assistant** → AI Agent: Késésfigyelő asszisztens). Az APEXlang
jelenlegi változata ezt az akciókapcsolást még nem exportálja.

## További fejlesztési irányok

Lásd [docs/FEJLESZTESI-IRANYOK.md](docs/FEJLESZTESI-IRANYOK.md) – rögzített
TODO-k (OCI e-mail-értesítés, headway-előrejelzés, Alerts-összevetés, stb.).

## Repó-szerkezet

```
db/
  ddl/          típusok, táblák (nyers/feldolgozott/statikus/aggregált), nézetek
  packages/     PL/SQL csomagok (decoder, fetch, parse, zip, static, metrics)
  scheduler/    DBMS_SCHEDULER job-definíciók
  seed/         konfiguráció + választott vonalak
  install.sql   master telepítő
tests/          egységtesztek (futtatás: scripts/run_tests.sh)
scripts/        telepítő, ACL, job-kezelő, teszt-futtató shell/sql scriptek
apex/           APEX alkalmazás export (később)
docs/           adatbázis-séma dokumentáció
MODSZERTAN.md   mutató-definíciók, döntések, ismert korlátok
```

## Licenc

A BKK adatok **CC BY 4.0** licensz alatt érhetők el; forrásmegjelölés:
„Data source: BKK Zrt., CC BY 4.0" (lásd az opendata.bkk.hu/data-sources
oldalt). A kód: MIT.
