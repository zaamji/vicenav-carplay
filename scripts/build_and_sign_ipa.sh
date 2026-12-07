#!/usr/bin/env bash
set -euo pipefail

APP_NAME="ViceNav"
BUILD_DIR="./build"
ARCHIVE_PATH="${BUILD_DIR}/${APP_NAME}.xcarchive"
IPA_DIR="${BUILD_DIR}/ipa"

echo "1. Checking XcodeGen..."
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "Install XcodeGen first: brew install xcodegen"
  exit 1
fi

echo "2. Generating ${APP_NAME}.xcodeproj..."
xcodegen generate

echo "3. Archiving iOS binary..."
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

xcodebuild archive \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "${ARCHIVE_PATH}" \
  -allowProvisioningUpdates

echo "4. Exporting & signing .ipa..."
xcodebuild -exportArchive \
  -archivePath "${ARCHIVE_PATH}" \
  -exportOptionsPlist "./ExportOptions.plist" \
  -exportPath "${IPA_DIR}" \
  -allowProvisioningUpdates

echo "Signed IPA ready at: ${IPA_DIR}/${APP_NAME}.ipa"
echo "Install to connected iPhone via: xcrun devicectl device install app --device <UDID> ${IPA_DIR}/${APP_NAME}.ipa"
