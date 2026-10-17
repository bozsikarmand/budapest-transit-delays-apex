-- ============================================================================
-- kfg_notify.pks - Push-ertesitesek ntfy.sh-on keresztul (ingyenes, kulcs nelkul)
--
-- A ntfy.sh egy nyilt, ingyenes push-szolgaltatas: egy sima HTTP POST, es
-- minden feliratkozott eszkozon megjelenik az ertesites (bongeszo v. ntfy app).
-- A tema (topic) neve allithato (kfg_config NTFY_TOPIC); aki ismeri, az olvashatja -
-- demohoz tokeletes, erzekes adatra ne hasznaljuk. Sajat gepre is hosztolhato
-- (kfg_config NTFY_BASE_URL, pl. https://ntfy.sajat.hu).
-- ============================================================================
create or replace package kfg_notify as

  -- Ertesites kuldese. Hiba eseten kivetelt dob - a hivo donti el, hogy kezeli.
  procedure send(p_title in varchar2, p_message in varchar2);

  -- Konfiguralt tema olvasasa (alapertelmezett: kesesfigyelo)
  function topic return varchar2;

end kfg_notify;
/
