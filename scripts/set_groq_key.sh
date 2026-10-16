#!/usr/bin/env bash
# Groq API kulcs titkon beallitasa a kfg-groq-key workspace credentialbe (APEX).
# A .env-ben: GROQ_API_KEY=gsk_...  A kulcs sosem jelenik meg a kimenetben.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || { echo "Hiba: .env hianyzik"; exit 1; }
set -a; . ./.env; set +a
[ -n "${GROQ_API_KEY:-}" ] || { echo "Hiba: GROQ_API_KEY nincs beallitva a .env-ben"; exit 1; }
CONN="${1:-local-26ai-kfg}"
sql -name "${CONN}" <<SQL
set serveroutput on
begin
  apex_session.create_session(p_app_id => 103, p_page_id => 1, p_username => 'KFG');
  apex_260200.wwv_flow_credential_api.set_persistent_credentials(
    p_credential_static_id => 'kfg-groq-key',
    p_client_id            => 'Authorization',
    p_client_secret        => 'Bearer ${GROQ_API_KEY}');
  dbms_output.put_line('Groq credential beallitva (kfg-groq-key).');
end;
/
SQL
