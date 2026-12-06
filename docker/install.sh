#!/usr/bin/env bash
# ============================================================================
# docker/install.sh - full local install, run inside the sqlcl tool container
# by ./run.sh install. Idempotent: rerunning reinstalls code and the app,
# data in the KFG tables is kept (DDL errors for existing tables are expected
# and reported as "already exists").
# ============================================================================
set -euo pipefail
cd /work
S=docker/sqlcl.sh
: "${KFG_PASSWORD:?}" "${APEX_ADMIN_PASSWORD:?}"
t0=$SECONDS
step() { echo; echo "== $* ($(( SECONDS - t0 ))s)"; }

step "1/5 SYS: KFG schema, grants, network ACL, APEX workspace"
$S sys @docker/sys_setup.sql "\"${KFG_PASSWORD}\"" "\"${APEX_ADMIN_PASSWORD}\""

step "2/5 KFG schema objects (db/install.sql)"
$S kfg @docker/install_schema.sql "\"${NTFY_TOPIC:-}\"" | grep -vE '^\s*$' | tail -25

step "3/5 APEX app 103 import (APEXlang, SQLcl apex import)"
rm -rf /tmp/app && cp -r apex /tmp/app
rm -rf /tmp/app/snapshot
$S kfg "apex import -input /tmp/app -id 103 -alias KESFIG" | tee /tmp/import.log
if grep -qiE 'Compile Errors|^ORA-|Error:' /tmp/import.log; then
  echo "ERROR: app import failed (see above)." >&2; exit 1
fi

step "4/5 Optional keys (Groq credential, BKK key) from .env"
$S kfg @docker/set_keys.sql "\"${GROQ_API_KEY:-}\"" "\"${BKK_API_KEY:-}\""

step "5/5 Check"
$S kfg @docker/check.sql
echo "Install finished in $(( SECONDS - t0 ))s."
