# Fejlesztési irányok (TODO)

Rögzített, de még meg nem valósított ötletek – a továbbfejlesztéshez.

## Rövid táv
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

## Infrastruktúra
- [ ] **OCI Always Free ADB-re telepítés + 3 napos felügyelet nélküli futás**
  (az 1.0-s kiadás része), utána: naponta rotáló export a nyers adatból (DataPump)
  archiválásnak.
- [ ] **ntfy self-hosting** a helyi podman környezetben (saját push-szerver,
  privát téma).
