*Internal working note, Hungarian only.*

# Fejlesztési irányok (TODO)

Amit **még nem valósítottam meg**, azt itt gyűjtöttem össze a továbbfejlesztéshez. Ahol „helyettesítő" megoldás van, az most is működik; a lista a
továbbfejlesztés lehetőségeit mutatja.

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

## Rövid táv
- [x] **Diagram-paletta sötét módhoz**: kész - a Chart.js a téma CSS-változóit
  veszi át automatikusan, a térkép sötétben halványul (CSS-szűrő), a téma
  betöltéskor azonnal áll (nincs világos felvillanás).
- [ ] **Angol nyelv**: elvetve (a felhasználói döntés alapján) - mind a JS-szótáras,
  mind a natív text-message kísérlet visszavonva. Ha később kellene: az APEX 26.1+
  Text Message-Based translation + apexlang messages.apx a helyes út
  (lásd: blog.cloudnueva.com translating-an-apex-26-1-app-with-an-ai-coding-agent).
- [ ] **Teljes in-app Web Push** (VAPID): a feliratkozás az appból egy gombbal,
  saját service worker + kulcsgenerálás + aláírt küldés az ADB-ből. A böngésző
  engedély-promptja így is kell, de nem kell másik oldalra menni. ~fél nap+;
  addig az ntfy-s megoldás + egykattintásos link a főoldalon.
- [ ] **OCI e-mail/push-értesítés** az OCI Notifications topicra (`kesesfigyelo-alerts`):
  Always Free keret: 1M HTTPS-kézbesítés + 1000 e-mail/hó. A publish-hoz OCI-aláírt
  REST-hívás kell az ADB-ből (API-kulcs a kfg_config-ban, request-signing PL/SQL-ben).
  ~fél napos munka, az ntfy-s megoldás eddig is működik.
- [ ] **Naptár- és trend-oldal kiteljesítése**, ahogy a többnapos adat gyűlik
  (jelenleg 1–2 nap látszik).

## Közép táv
- [ ] **Headway-előrejelzés**: az elkövetkező 1–2 óra várható követési
  szabálytalansága egyszerű idősor-modellből (pl. az utolsó 2 óra CV-trendjéből).
- [ ] **Megállószintű előrejelzés**: a FUTÁR becslés pontosságának (kfg_agg_forecast)
  felhasználásával konfidencia-intervallum a közeljövő késésére.
- [ ] **Alerts-összevetés**: a BKK Alerts feed (forgalmi zavarok) kapcsolása a
  késés-riasztásokhoz – ok-elemzés („zavarg okozta-e?").
- [ ] **Vonal-összehasonlító oldal**: két tetszőleges vonal időbeli pontosságának
  közvetlen összevetése (irányonként, napszak szerint).

## Megfontolt döntések
- **A hitelesítés ELTÁVOLÍTVA** (No Authentication): az adatok nyilvánosak
  (BKK OpenData, CC BY 4.0), az app csak olvas, így a bejelentkezés csak
  súrlódás lett volna, és a demózást is bonyolította volna. (Az email-2FA
  ötlet innen válik értelmessé: nincs mit kétfaktorozni.)
- Az AI-asszisztens nyilvános használata a Groq ingyenes keretébe és a
  szolgáltatás token-korlátjába védett.

## Megfontolt, de elutasított ötletek
- [ ] **Email-2FA** (a Sample Email Authentication mintájára): NEM valósítjuk meg -
  egy nyilvános, csak olvasó demóban nincs mit védeni vele, SMTP-infrastruktúrát
  igényelne, és a demóban lockout-kockázat. A biztonsági tudatosságot a
  titok-kezelési gyakorlat (maszkolt credential-ek, kulcsrotáció, ACL-ek) képviseli.
- [ ] **Push Notifications natív Web Push-szal (VAPID)**: ntfy-s integráció
  egyszerűbb és kulcsmentes; a natív VAPID-hoz kulcsgenerálás + küldő-végpont
  kellene, az ntfy ugyanazt tudja konfiguráció nélkül.

## Infrastruktúra
- [x] **TBS_KFG datafile autoextend plafon** 32 GB-ra (helyi konténer; ORA-01654-gyel
  ütköztünk a 2 GB-os gyári plafonnál) – README gyors kezdésben rögzítve.
- [x] **Theme refresh 26.2** az app-forrásban (`baseTheme: ut-26.2`): a felhasználói
  Theme Refresh eddig minden importnál visszaállt 26.1-re; round-trip importtal
  ellenőrizve, hogy mostantól megmarad.
- [x] **Promóvideó** (`scripts/build_promo_v3.py` + `narration.py`):
  Playwright-képernyőképek + Replicate P-Video háttérfelvételek + edge-tts narráció.
- [ ] **OCI Always Free ADB-re telepítés + 3 napos felügyelet nélküli futás**
  (az 1.0-s kiadás része), utána: naponta rotáló export a nyers adatból (DataPump)
  archiválásnak.
- [ ] **ntfy self-hosting** a helyi podman környezetben (saját push-szerver,
  privát téma).
