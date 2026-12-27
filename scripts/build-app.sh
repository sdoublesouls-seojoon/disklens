#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DiskLens"
BUNDLE_ID="${BUNDLE_ID:-org.disklens.app}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
OUT_DIR="${ROOT_DIR}/.build/app.noindex"
APP_DIR="${OUT_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    SELECTED_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [[ -z "${SELECTED_DEV_DIR}" || ! -d "${SELECTED_DEV_DIR}" || "${SELECTED_DEV_DIR}" == "/Library/Developer/CommandLineTools" ]]; then
        if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
            export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
        fi
    fi
fi

echo "Building ${APP_NAME} (release)..."
swift build --package-path "${ROOT_DIR}" -c release

BIN_DIR="$(swift build --package-path "${ROOT_DIR}" -c release --show-bin-path)"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_DIR}/DiskLensApp" "${MACOS_DIR}/${APP_NAME}"
cp "${BIN_DIR}/disklens-cli" "${MACOS_DIR}/disklens-cli"
chmod +x "${MACOS_DIR}/${APP_NAME}" "${MACOS_DIR}/disklens-cli"

if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi
if [[ -f "${ROOT_DIR}/Resources/AppIcon.png" ]]; then
    cp "${ROOT_DIR}/Resources/AppIcon.png" "${RESOURCES_DIR}/AppIcon.png"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

if [[ "${CODESIGN_IDENTITY}" == "-" ]]; then
    echo "Signing ad-hoc..."
else
    echo "Signing with ${CODESIGN_IDENTITY}..."
fi
codesign --force --deep --sign "${CODESIGN_IDENTITY}" "${APP_DIR}"

echo "Built: ${APP_DIR}"
