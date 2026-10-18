#!/usr/bin/env bash
# ============================================================================
# build_oci_variant.sh - 26.1-kompatibilis APEX-varians generalasa az apex/
# forrasbol (OCI Always Free ADB-n APEX 26.1.x fut).
#
# Amit csinal:
#   - .apex/apexlang.json -> mmdVersion 26.1 (a compiler celja a 26.1)
#   - shared-components: lists/ lovs/ breadcrumbs/ alkonyvtarak osszevonasa
#     az 26.1-es aggregalt fajlstrukturaba (lists.apx, lovs.apx, breadcrumbs.apx)
#   - tema: baseTheme ut-26.1, filePrefix 26.1
#   - a GenAI-szolgaltatasbol kitorli a 26.2-only providerApi tulajdonsagot
#
# Kimenet: BUILD_DIR (alapertelmezett: build/apex-oci)
# Importalas:  sql -name <adb-kapcsolat>
#               apex import -input build/apex-oci -id 103 -alias KESFIG
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD_DIR="${1:-build/apex-oci}"

rm -rf "${BUILD_DIR}"
cp -r apex "${BUILD_DIR}"

# 1) APEXlang compiler-cel: 26.1
printf '{\n  "mmdVersion" : "26.1.0+3102"\n}\n' > "${BUILD_DIR}/.apex/apexlang.json"

# 2) shared-components osszevonas 26.1-es layoutba
cd "${BUILD_DIR}/shared-components"
cat lists/navigation-bar.apx lists/navigation-menu.apx > lists.apx
cat lovs/*.apx > lovs.apx
mv breadcrumbs/breadcrumbs.apx . 2>/dev/null || true
rmdir breadcrumbs lists lovs 2>/dev/null || true
cd - > /dev/null

# 3) tema 26.1-re
sed -i 's/baseTheme: ut-26.2/baseTheme: ut-26.1/; s#themes/theme_42/26.2/#themes/theme_42/26.1/#' \
  "${BUILD_DIR}/shared-components/themes/universal-theme/theme.apx"

# 4) 26.2-only tulajdonsag torlese a GenAI-szolgaltatasbol
sed -i '/providerApi: chatCompletions/d' \
  "${BUILD_DIR}/workspace-components/generative-ai-services/kfg-ai.apx"

echo "KESZ: ${BUILD_DIR}"
echo "Import: sql -name <adb>  ->  apex import -input ${BUILD_DIR} -id 103 -alias KESFIG"
