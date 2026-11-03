#!/usr/bin/env bash
# ============================================================================
# build_app_variant.sh - APEX-import valtozat generalasa az apex/ forrasbol.
#
# Hasznalat: scripts/build_app_variant.sh <oci|local> [celkonyvtar]
#
#   oci    - OCI Always Free ADB (APEX 26.1.x): mmd 26.1, tema ut-26.1,
#            shared-components osszevonas 26.1 layoutba, providerApi-torles
#   local  - helyi 26.2 dev kornyezet: a forras valtozatlanul (26.2)
#
# KOZOS: a workspace-components (GenAI szolgaltatas + Groq credential)
# mindig KIMARAD - kulonben az app-import VISSZAALLITANa a credentialt es
# torolne a beallitott kulcsot (az agent emiatt hal meg "unexpected error"-ral).
# Friss telepitesen a workspace-komponenseket egyszer kell letrehozni
# (install utmutato), kulcsokat utana a feluleten vagy
# apex_credential.set_persistent_credentials-szal beallitani.
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
TARGET="${1:?hasznalat: build_app_variant.sh <oci|local> [cel]}"
BUILD_DIR="${2:-build/apex-${TARGET}}"

mkdir -p "$(dirname "${BUILD_DIR}")"
rm -rf "${BUILD_DIR}"
cp -r apex "${BUILD_DIR}"
# Megjegyzes: az import a credential shellt is ujrahozza es TORLI a tarolt
# Groq-kulcsot - ezert MINDEN import utan futtasd:
#   ./scripts/set_groq_credential.sh [kapcsolat]

if [ "${TARGET}" = "oci" ]; then
  printf '{\n  "mmdVersion" : "26.1.0+3102"\n}\n' > "${BUILD_DIR}/.apex/apexlang.json"
  cd "${BUILD_DIR}/shared-components"
  cat lists/navigation-bar.apx lists/navigation-menu.apx > lists.apx
  cat lovs/*.apx > lovs.apx
  mv breadcrumbs/breadcrumbs.apx . 2>/dev/null || true
  rm -rf breadcrumbs lists lovs
  cd - > /dev/null
  sed -i 's/baseTheme: ut-26.2/baseTheme: ut-26.1/; s#themes/theme_42/26.2/#themes/theme_42/26.1/#' \
    "${BUILD_DIR}/shared-components/themes/universal-theme/theme.apx"
  sed -i '/providerApi: chatCompletions/d' \
    "${BUILD_DIR}/workspace-components/generative-ai-services/kfg-ai.apx"
fi

echo "KESZ: ${BUILD_DIR} (workspace-components nelkul)"
echo "Import: sql -name <kapcsolat> -> apex import -input ${BUILD_DIR} -id 103 -alias KESFIG"
