#!/usr/bin/env bash
set -euo pipefail

# Packages the built macOS Flutter .app bundle into a drag-and-drop UDZO .dmg installer.
# Usage: bash scripts/build_macos_dmg.sh <output-dmg-path> [app-dir]

OUT_DMG="${1:-Muxis-macOS-Universal.dmg}"
PRODUCTS_DIR="${2:-build/macos/Build/Products/Release}"

APP_PATH=""
if [ -d "${PRODUCTS_DIR}/muxis.app" ]; then
  APP_PATH="${PRODUCTS_DIR}/muxis.app"
elif [ -d "${PRODUCTS_DIR}/MUXIS.app" ]; then
  APP_PATH="${PRODUCTS_DIR}/MUXIS.app"
else
  APP_PATH="$(find "${PRODUCTS_DIR}" -maxdepth 1 -type d -name "*.app" | head -n 1 || true)"
fi

if [ -z "${APP_PATH}" ] || [ ! -d "${APP_PATH}" ]; then
  echo "ERROR: Built macOS .app bundle not found in ${PRODUCTS_DIR}" >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/muxis_dmg_stage.XXXXXX")"
trap 'rm -rf "${STAGE_DIR}"' EXIT

echo "Staging ${APP_PATH} -> ${STAGE_DIR}/MUXIS.app"
ditto "${APP_PATH}" "${STAGE_DIR}/MUXIS.app"
ln -s /Applications "${STAGE_DIR}/Applications"

rm -f "${OUT_DMG}"

attempt=1
max_attempts=3
until hdiutil create \
  -volname "MUXIS" \
  -srcfolder "${STAGE_DIR}" \
  -fs HFS+ \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "${OUT_DMG}"; do
  if [ "${attempt}" -ge "${max_attempts}" ]; then
    echo "ERROR: hdiutil create failed after ${max_attempts} attempts" >&2
    exit 1
  fi
  echo "hdiutil transient error (attempt ${attempt}), retrying in 3s..."
  rm -f "${OUT_DMG}"
  attempt=$((attempt + 1))
  sleep 3
done

hdiutil verify "${OUT_DMG}"
ls -lh "${OUT_DMG}"
