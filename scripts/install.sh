#!/usr/bin/env bash
# Telepites a KFG semaba (alapertelmezett: helyi UC 26ai dev kornyezet)
set -euo pipefail
cd "$(dirname "$0")/.."
CONN="${1:-local-26ai-kfg}"
echo "Telepites: ${CONN}"
sql -name "${CONN}" @db/install.sql
