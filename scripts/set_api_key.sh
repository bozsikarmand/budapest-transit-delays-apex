#!/usr/bin/env bash
# A .env-ben levo BKK_API_KEY titkon beallitasa az adatbazisban.
# A kulcs SOHA nem jelenik meg a kimenetben.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || { echo "Hiba: .env hianyzik (masold le .env.example-rol)"; exit 1; }
set -a; . ./.env; set +a
[ -n "${BKK_API_KEY:-}" ] && [ "${BKK_API_KEY}" != "ide_jon_a_kulcs" ] || {
  echo "Hiba: BKK_API_KEY nincs (ervenyesen) beallitva a .env-ben"; exit 1; }
CONN="${1:-local-26ai-kfg}"
sql -name "${CONN}" <<SQL
set serveroutput on
exec kfg_conf.set_api_key(q'[${BKK_API_KEY}]');
select key, case when is_secret = 1 then '<titok>' end as value
from kfg_config where key = 'BKK_API_KEY';
SQL
