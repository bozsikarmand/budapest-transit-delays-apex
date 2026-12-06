#!/usr/bin/env bash
# Downloads and unpacks Oracle APEX into the shared "apex" volume, so that the
# ORDS container can install it into the database on its first start.
# Runs once (as root) in the ORDS image; a marker file makes reruns a no-op.
set -euo pipefail
APEX_DIR=/opt/oracle/apex
URL="${APEX_ZIP_URL:-https://download.oracle.com/otn_software/apex/apex_26.2_en.zip}"
MARKER="${APEX_DIR}/.unpacked-from"

if [[ -f "${MARKER}" && -f "${APEX_DIR}/apxsilentins.sql" ]]; then
  echo "APEX files already present ($(cat "${MARKER}"))."
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
echo "Downloading ${URL} ..."
curl -fL --retry 3 --progress-bar -o "${work}/apex.zip" "${URL}"
echo "Unpacking ..."
cd "${work}"
jar xf apex.zip            # the image has no unzip; jar reads zip files
[[ -f apex/apxsilentins.sql ]] || { echo "ERROR: apex/apxsilentins.sql not found in the zip" >&2; exit 1; }
find "${APEX_DIR}" -mindepth 1 -delete 2>/dev/null || true
cp -a apex/. "${APEX_DIR}/"
echo "${URL}" > "${MARKER}"
chown -R 54321:54321 "${APEX_DIR}"
echo "APEX files ready: $(grep -o "APEX_[0-9]*" "${APEX_DIR}/core/scripts/set_appun.sql" | head -1)"
