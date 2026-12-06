#!/usr/bin/env bash
# Downloads SQLcl into the shared "sqlcl" volume. The SQLcl bundled in the
# ORDS image (26.1) cannot import APEXlang exports made with APEX 26.2;
# 26.3 can. Runs once (as root) in the ORDS image; reruns are a no-op.
set -euo pipefail
DIR=/opt/sqlcl-new
URL="${SQLCL_ZIP_URL:-https://download.oracle.com/otn_software/java/sqldeveloper/sqlcl-26.3.0.260.1620.zip}"
MARKER="${DIR}/.unpacked-from"
if [[ -f "${MARKER}" && "$(cat "${MARKER}")" == "${URL}" && -x "${DIR}/sqlcl/bin/sql" ]]; then
  echo "SQLcl already present ($(cat "${MARKER}"))."
  exit 0
fi
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
echo "Downloading ${URL} ..."
curl -fsSL --retry 3 -o "${work}/sqlcl.zip" "${URL}"
cd "${work}"
jar xf sqlcl.zip
[[ -f sqlcl/bin/sql ]] || { echo "ERROR: sqlcl/bin/sql not found in the zip" >&2; exit 1; }
find "${DIR}" -mindepth 1 -delete 2>/dev/null || true
cp -a sqlcl "${DIR}/"
chmod +x "${DIR}/sqlcl/bin/sql"
echo "${URL}" > "${MARKER}"
chown -R 54321:54321 "${DIR}"
echo "SQLcl ready: $("${DIR}/sqlcl/bin/sql" -V 2>/dev/null | head -1)"
