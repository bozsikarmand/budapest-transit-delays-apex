#!/usr/bin/env bash
# ============================================================================
# deploy_maxapex.sh - app (es opcionalisan DB-objektum) deploy a MaxAPEX peldanyra
#
# Hasznalat:
#   scripts/deploy_maxapex.sh                    # csak az app (103) importja
#   scripts/deploy_maxapex.sh db/packages/kfg_metrics.pkb db/ddl/05_views_quality.sql
#                                                # elobb a felsorolt DB-fajlok, utana az app
#
# - Az APEX-verziot a celpeldanyrol olvassa: 26.1 -> oci varians, kulonben a
#   natív forras (apex/, snapshot nelkul). 2026-12 ota a MaxAPEX 26.2-t futtat.
# - Import elott a futo app exportja ide kerul: build/backup-<idobelyeg>/f103.sql
# - SOHA ne futtasd a teljes db/install.sql-t elo peldanyon: csak a valtozott
#   objektumokat add at argumentumkent (tablakat, seedet, jobokat ne).
# - Az import torli a Groq credentialt -> utana set_groq_credential.sh fut.
# - SYS_CONN csak akkor kell, ha az import utan hianyzik az FSP_LANGUAGE_PREFERENCE
#   alkalmazas-item (APEX 26.1); 26.2-n az import hozza.
#
# Mas peldanyra: MAXAPEX_CONN="Kesfigy OCI FREE" scripts/deploy_maxapex.sh
#   (opcionalisan APP_URL=... a zaro uzenethez)
#
# Elofeltetel: .env-ben GROQ_API_KEY; elmentett SQLcl-kapcsolat
#   (conn -save maxapex-kfg -savepwd ...) - jelszo nem kerulhet a repoba.
#
# SSH-alagut: a MaxAPEX 1521-es portja csak engedelyezett IP-rol erheto el, ezert
#   a maxapex-kfg kapcsolat a localhost:1521/XEPDB1 cimre mutat. A script az
#   MAXAPEX_SSH gepen at (SSH-alias, kornyezetbol vagy .env-bol) megnyitja az
#   alagutat, es kilepeskor (hiba eseten is) bezarja. Mas kapcsolatnal kimarad.
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

CONN_NAME="${MAXAPEX_CONN:-maxapex-kfg}"
q() { sql -L -S -name "${CONN_NAME}" <<<"set feedback off heading off pagesize 0
$1
exit" | grep -vE '^\s*$' | tail -1 | xargs; }

for f in "$@"; do [ -f "$f" ] || { echo "Nincs ilyen fajl: $f" >&2; exit 1; }; done

if [ "${CONN_NAME}" = maxapex-kfg ]; then
  echo "== SSH-alagut =="
  if [ -z "${MAXAPEX_SSH:-}" ] && [ -f .env ]; then
    MAXAPEX_SSH=$(sed -n 's/^MAXAPEX_SSH=//p' .env | tail -1 | tr -d '"\r')
  fi
  : "${MAXAPEX_SSH:?Hianyzik a MAXAPEX_SSH (az engedelyezett IP-ju gep SSH-aliasa, pl. a .env-ben)}"
  # Foglalt portnal leall: nem tudni, hogy a 1521 mogott melyik adatbazis van
  if (exec 3<>/dev/tcp/127.0.0.1/1521) 2>/dev/null; then
    echo "A helyi 1521-es port foglalt (nyitott alagut vagy helyi adatbazis) - zard be, es inditsd ujra." >&2
    exit 1
  fi
  TUNNEL_DIR=$(mktemp -d)
  close_tunnel() {
    ssh -S "${TUNNEL_DIR}/ctl" -O exit "${MAXAPEX_SSH}" 2>/dev/null || true
    rm -rf "${TUNNEL_DIR}"
  }
  trap close_tunnel EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  ssh -f -N -M -S "${TUNNEL_DIR}/ctl" -o ExitOnForwardFailure=yes -o ConnectTimeout=10 \
    -o ServerAliveInterval=30 -L 127.0.0.1:1521:hermes.maxapex.net:1521 \
    "${MAXAPEX_SSH}" </dev/null >/dev/null
  echo "nyitva"
fi

echo "== 1/7 Celpeldany =="
APEX_VER=$(q "select version_no from apex_release;")
echo "APEX ${APEX_VER} (kapcsolat: ${CONN_NAME})"
case "${APEX_VER}" in
  26.1*) VARIANT=oci ;;
  26.*|27.*) VARIANT=local ;;
  *) echo "Nem tamogatott APEX-verzio: ${APEX_VER}" >&2; exit 1 ;;
esac

echo "== 2/7 Mentes: a futo app exportja =="
BACKUP="build/backup-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "${BACKUP}"
(cd "${BACKUP}" && sql -L -S -name "${CONN_NAME}" <<<"apex export -applicationid 103
exit" >/dev/null)
[ -s "${BACKUP}/f103.sql" ] || { echo "A mentes nem keszult el - leallok." >&2; exit 1; }
echo "OK: ${BACKUP}/f103.sql"

echo "== 3/7 DB-objektumok (${#}) =="
if [ $# -gt 0 ]; then
  {
    echo "whenever sqlerror exit sql.sqlcode"
    echo "set define off"
    for f in "$@"; do echo "prompt -- $f"; echo "@$f"; done
    echo "exit"
  } | sql -L -S -name "${CONN_NAME}"
else
  echo "nincs megadva - kihagyva"
fi

echo "== 4/7 App-epites (${VARIANT}) es import =="
APP_DIR="build/apex-maxapex"
if [ "${VARIANT}" = oci ]; then
  ./scripts/build_app_variant.sh oci "${APP_DIR}"
else
  rm -rf "${APP_DIR}" && mkdir -p build && cp -r apex "${APP_DIR}"
fi
rm -rf "${APP_DIR}/snapshot"
IMPORT_LOG="${BACKUP}/import.log"
sql -L -S -name "${CONN_NAME}" <<EOF | tee "${IMPORT_LOG}" | grep -E 'Import successful|^Error|ORA-' || true
set define off
begin apex_application_install.set_application_id(103); end;
/
apex import -input "${APP_DIR}" -id 103 -alias KESFIG
exit
EOF
grep -q 'Import successful' "${IMPORT_LOG}" || { echo "Az import sikertelen (${IMPORT_LOG}). Visszaallitas: @${BACKUP}/f103.sql" >&2; exit 1; }

echo "== 5/7 Groq credential (az import torli) =="
./scripts/set_groq_credential.sh "${CONN_NAME}" | grep -iE 'kesz|hiba' || true

echo "== 6/7 Nyelvvalto alkalmazas-item =="
if [ "$(q "select count(*) from apex_application_items where application_id = 103 and item_name = 'FSP_LANGUAGE_PREFERENCE';")" = 1 ]; then
  echo "megvan (az import hozta)"
else
  : "${SYS_CONN:?Hianyzik az FSP_LANGUAGE_PREFERENCE item - allitsd be a SYS_CONN valtozot (pl. a Bitwardenbol)}"
  sql -L -S ${SYS_CONN} @scripts/create_lang_item.sql
fi

echo "== 7/7 Ellenorzes =="
echo "ervenytelen objektumok: $(q "select count(*) from user_objects where status <> 'VALID';")"
echo "kikapcsolt/hibas jobok: $(q "select count(*) from user_scheduler_jobs where enabled = 'FALSE' or state in ('BROKEN','FAILED');")"
echo "BKK kulcs: $(q "select case when kfg_conf.api_key_configured then 'OK' else 'HIANYZIK - scripts/set_api_key.sh' end from dual;")"
rm -rf "${APP_DIR}"
# APP_URL felulirhato; alapertelmezes csak a MaxAPEX-kapcsolathoz van
if [ -z "${APP_URL:-}" ] && [ "${CONN_NAME}" = maxapex-kfg ]; then
  APP_URL=https://hermes.maxapex.net/ords/r/kfg/kesfig/
fi
echo "Kesz (kapcsolat: ${CONN_NAME}${APP_URL:+, app: ${APP_URL}}, mentes: ${BACKUP})"
