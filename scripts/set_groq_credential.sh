#!/usr/bin/env bash
# A Groq kulcsot az APEX workspace-credentialbe (kfg-groq-key) ALLITJA VISSZA.
# Az app import (a credential shellt ujraimportalja) TORLI a tarolt kulcsot,
# ezert MINDEN app-import utan ujra kell futtatni. A kulcs az .env-bol jon,
# a kimenetbe nem kerul.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || { echo "Hiba: .env hianyzik"; exit 1; }
set -a; . ./.env; set +a
[ -n "${GROQ_API_KEY:-}" ] || { echo "Hiba: GROQ_API_KEY nincs az .env-ben"; exit 1; }
CONN="${1:-local-26ai-kfg}"
sql -name "${CONN}" <<SQL
set define off
set serveroutput on
begin
  apex_util.set_workspace(p_workspace => 'KFG');
  apex_credential.set_persistent_credentials(
    p_credential_static_id => 'kfg-groq-key',
    p_key    => 'Authorization',
    p_value  => 'Bearer ' || q'[${GROQ_API_KEY}]');
  dbms_output.put_line('Groq credential kesz (hossz: ' || length(q'[${GROQ_API_KEY}]') || ')');
end;
/
SQL
