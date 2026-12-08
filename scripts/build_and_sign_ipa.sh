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

echo "2. Generating ${APP_NAME} AppIcon & Xcode project..."
cat << 'EOF' > /tmp/gen_vice_icon.swift
import AppKit
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: size, height: size)).fill()
let ring = NSBezierPath(ovalIn: NSRect(x: 212, y: 212, width: 600, height: 600))
NSColor(calibratedRed: 0.93, green: 0.28, blue: 0.60, alpha: 1.0).setStroke()
ring.lineWidth = 42
ring.stroke()
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 512, y: 740))
arrow.line(to: NSPoint(x: 682, y: 310))
arrow.line(to: NSPoint(x: 512, y: 396))
arrow.line(to: NSPoint(x: 342, y: 310))
arrow.close()
NSColor.white.setFill()
arrow.fill()
NSGraphicsContext.restoreGraphicsState()
if let data = rep.representation(using: .png, properties: [:]) {
    try? data.write(to: URL(fileURLWithPath: "${APP_NAME}/Assets.xcassets/AppIcon.appiconset/AppIcon.png"))
}
EOF
swift /tmp/gen_vice_icon.swift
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
