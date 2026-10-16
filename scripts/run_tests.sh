#!/usr/bin/env bash
# Minden teszt futtatasa (hibas teszt eseten nem-nulla exit kod)
set -euo pipefail
cd "$(dirname "$0")/.."
CONN="${1:-local-26ai-kfg}"
sql -name "${CONN}" @tests/run_tests.sql
