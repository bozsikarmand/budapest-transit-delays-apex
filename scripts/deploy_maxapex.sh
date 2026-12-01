#!/usr/bin/env bash
# ============================================================================
# deploy_maxapex.sh - teljes deploy a MaxAPEX peldanyra (OCI/APEX 26.1)
# Futtatas: scripts/deploy_maxapex.sh
# Előfeltétel: a .env-ben GROQ_API_KEY (es BKK_API_KEY) beallitva
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

# KFG: elmentett SQLcl-kapcsolat (conn -save maxapex-kfg -savepwd ...); jelszó nem kerülhet a repóba
CONN_NAME="${MAXAPEX_CONN:-maxapex-kfg}"

echo "== 1/6 App-epites (oci varians, APEX 26.1) =="
./scripts/build_app_variant.sh oci build/apex-oci

echo "== 2/6 App import =="
sql -L -s -name "${CONN_NAME}" <<'EOF'
set define off
begin apex_application_install.set_application_id(103); end;
/
apex import -input "build/apex-oci" -id 103 -alias KESFIG
exit
EOF

echo "== 3/6 Groq credential (az import torli) =="
set -a; . ./.env; set +a
sql -L -s -name "${CONN_NAME}" <<EOF
set define off
begin
  apex_util.set_workspace(p_workspace => 'KFG');
  apex_credential.set_persistent_credentials(
    p_credential_static_id => 'kfg-groq-key',
    p_key => 'Authorization', p_value => 'Bearer ' || q'[$GROQ_API_KEY]');
end;
/
EOF

echo "== 4/6 Nyelvvalto alkalmazas-item (az import nem tartalmazza) =="
# SYS: kötelező környezeti változó (pl. a Bitwardenből), alapérték nincs
: "${SYS_CONN:?Állítsd be a SYS_CONN változót, pl. SYS_CONN='sys/<jelszó>@hermes.maxapex.net:1521/XEPDB1 as sysdba'}"
sql -L -s ${SYS_CONN} @scripts/create_lang_item.sql

echo "== 5/6 BKK kulcs ellenorzese =="
sql -L -s -name "${CONN_NAME}" <<'EOF'
select case when kfg_conf.api_key_configured then 'OK' else 'HIANYZIK - futtasd: scripts/set_api_key.sh' end as bkk_kulcs from dual;
EOF

echo "== 6/6 Kesz. Ellenorzes: https://hermes.maxapex.net/ords/r/kfg/kesfig/ =="
