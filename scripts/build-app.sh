#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Floqy"
BUNDLE_ID="com.budimansusanto777.floqy"
BUILD_CONFIG="${1:-debug}"
APP_DIR="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Building ${APP_NAME} (${BUILD_CONFIG})..."
cd "${ROOT_DIR}"

if [[ "${BUILD_CONFIG}" == "release" ]]; then
  swift build -c release --arch arm64
  swift build -c release --arch x86_64
  ARM_BIN="$(swift build -c release --arch arm64 --show-bin-path)/${APP_NAME}"
  X86_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/${APP_NAME}"
  if [[ ! -f "${ARM_BIN}" || ! -f "${X86_BIN}" ]]; then
    echo "Error: Built release binaries not found (${ARM_BIN}, ${X86_BIN})" >&2
    exit 1
  fi
else
  swift build
  BIN_PATH="$(swift build --show-bin-path)/${APP_NAME}"
  if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: Built binary not found at ${BIN_PATH}" >&2
    exit 1
  fi
fi

echo "==> Packaging ${APP_NAME}.app..."
rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

if [[ "${BUILD_CONFIG}" == "release" ]]; then
  lipo -create "${ARM_BIN}" "${X86_BIN}" -output "${MACOS_DIR}/${APP_NAME}"
else
  cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
fi
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [[ "${BUILD_CONFIG}" == "release" ]] && command -v strip >/dev/null 2>&1; then
  strip -x "${MACOS_DIR}/${APP_NAME}" || true
fi

if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
  cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>1.6.0</string>
    <key>CFBundleVersion</key>
    <string>15</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 budimansusanto777. Licensed under GPL-3.0-only.</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>${BUNDLE_ID}</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>floqy</string>
            </array>
        </dict>
    </array>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Floqy reads your upcoming calendar events and meeting links to display them inside the Home tab.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Floqy reads your upcoming calendar events and meeting links to display them inside the Home tab.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Floqy controls playback and reads track metadata from Spotify and Apple Music.</string>
    <key>NSCameraUsageDescription</key>
    <string>Floqy uses your Mac camera briefly when you open Quick Camera Mirror before joining a meeting.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Floqy reads paired Bluetooth devices so you can check battery levels and connect or disconnect accessories from the notch.</string>
</dict>
</plist>
EOF

echo "APPL????" > "${CONTENTS_DIR}/PkgInfo"

# Ad-hoc sign so macOS Gatekeeper / local execution behaves cleanly
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "${APP_DIR}" >/dev/null 2>&1 || true
fi

echo "==> Done: ${APP_DIR}"
