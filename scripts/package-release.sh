#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TrayBox"
BUNDLE_ID="com.local.traybox"
VERSION="${1:-0.2.0}"
BUILD_NUM="${2:-2}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
NETWORK_SERVICE="${RELEASE_NETWORK_SERVICE:-Wi-Fi}"

RELEASE_DIR="${ROOT_DIR}/dist/release-${VERSION}"
APP_BUNDLE="${RELEASE_DIR}/${APP_NAME}.app"
DMG_STAGING="${RELEASE_DIR}/dmg-staging"
DMG_PATH="${RELEASE_DIR}/${APP_NAME}-v${VERSION}-universal.dmg"
ZIP_PATH="${RELEASE_DIR}/${APP_NAME}-v${VERSION}-universal.zip"

cd "${ROOT_DIR}"

echo "==> Building ${APP_NAME} Universal Binary (arm64 + x86_64) v${VERSION}..."
swift build -c release --triple arm64-apple-macosx14.0
ARM64_BIN="$(swift build -c release --triple arm64-apple-macosx14.0 --show-bin-path)/${APP_NAME}"

swift build -c release --triple x86_64-apple-macosx14.0
X64_BIN="$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)/${APP_NAME}"

if [[ ! -f "${ARM64_BIN}" || ! -f "${X64_BIN}" ]]; then
  echo "ERROR: missing release binary for arm64 or x86_64" >&2
  exit 1
fi

rm -rf "${RELEASE_DIR}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

lipo -create "${ARM64_BIN}" "${X64_BIN}" -output "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
lipo -info "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Generate AppIcon.icns
ICONSET_DIR="${RELEASE_DIR}/AppIcon.iconset"
mkdir -p "${ICONSET_DIR}"
swift - "${ICONSET_DIR}" <<'SWIFT'
import Cocoa

let outDir = CommandLine.arguments[1]
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.20, yRadius: s * 0.20)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.20, blue: 0.28, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.16, alpha: 1.0)
    )!
    gradient.draw(in: path, angle: -90)

    if let sym = NSImage(systemSymbolName: "chevron.up.circle.fill", accessibilityDescription: nil) {
        let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.44, weight: .semibold)
        let tinted = sym.withSymbolConfiguration(cfg)!
        let target = NSRect(x: s * 0.22, y: s * 0.22, width: s * 0.56, height: s * 0.56)
        tinted.lockFocus()
        NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.18, alpha: 1.0).set()
        NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        tinted.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    NSGraphicsContext.restoreGraphicsState()
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
SWIFT
iconutil -c icns "${ICONSET_DIR}" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
rm -rf "${ICONSET_DIR}"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Temporarily disable system HTTP/HTTPS/SOCKS proxies when contacting Apple timestamp/notary servers (CFNetwork)
WEB_WAS_ON="$(networksetup -getwebproxy "$NETWORK_SERVICE" 2>/dev/null | awk '{if ($1=="Enabled:") print $2}')"
SECURE_WAS_ON="$(networksetup -getsecurewebproxy "$NETWORK_SERVICE" 2>/dev/null | awk '{if ($1=="Enabled:") print $2}')"
SOCKS_WAS_ON="$(networksetup -getsocksfirewallproxy "$NETWORK_SERVICE" 2>/dev/null | awk '{if ($1=="Enabled:") print $2}')"

restore_system_proxy() {
  [ "${WEB_WAS_ON:-}" = "Yes" ] && networksetup -setwebproxystate "$NETWORK_SERVICE" on 2>/dev/null || true
  [ "${SECURE_WAS_ON:-}" = "Yes" ] && networksetup -setsecurewebproxystate "$NETWORK_SERVICE" on 2>/dev/null || true
  [ "${SOCKS_WAS_ON:-}" = "Yes" ] && networksetup -setsocksfirewallproxystate "$NETWORK_SERVICE" on 2>/dev/null || true
}
trap restore_system_proxy EXIT

SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application:/ {print $2; exit}')"

if [[ -n "${NOTARY_PROFILE}" ]]; then
  echo "==> Temporarily bypassing system proxy on ${NETWORK_SERVICE} for Apple timestamp/notarytool/stapler..."
  networksetup -setwebproxystate "$NETWORK_SERVICE" off 2>/dev/null || true
  networksetup -setsecurewebproxystate "$NETWORK_SERVICE" off 2>/dev/null || true
  networksetup -setsocksfirewallproxystate "$NETWORK_SERVICE" off 2>/dev/null || true
  sleep 2
fi

sign_with_timestamp() {
  local target="$1"
  local extra_flags=("${@:2}")
  for attempt in 1 2 3 4 5; do
    if env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy \
      codesign --force ${extra_flags[@]+"${extra_flags[@]}"} --timestamp --sign "${SIGN_ID}" "${target}"; then
      return 0
    fi
    echo "    codesign timestamp attempt ${attempt} failed, retrying..."
    sleep 2
  done
  return 1
}

if [[ -n "${SIGN_ID}" ]]; then
  echo "==> Signing app with: ${SIGN_ID}"
  if ! sign_with_timestamp "${APP_BUNDLE}" --deep --options runtime; then
    if [[ -n "${NOTARY_PROFILE}" ]]; then
      echo "ERROR: Apple timestamp service is required for notarization but remained unreachable." >&2
      exit 1
    fi
    echo "==> Timestamp server unreachable, signing locally with --timestamp=none..."
    codesign --force --deep --options runtime --timestamp=none --sign "${SIGN_ID}" "${APP_BUNDLE}"
  fi
else
  echo "==> Signing ad-hoc (-)"
  codesign --force --deep --sign - "${APP_BUNDLE}"
fi

echo "==> Creating DMG image..."
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
ln -s /Applications "${DMG_STAGING}/Applications"
hdiutil create -volname "${APP_NAME} ${VERSION}" -srcfolder "${DMG_STAGING}" -ov -format UDZO "${DMG_PATH}"
rm -rf "${DMG_STAGING}"

if [[ -n "${SIGN_ID}" ]]; then
  echo "==> Signing DMG..."
  if ! sign_with_timestamp "${DMG_PATH}"; then
    if [[ -n "${NOTARY_PROFILE}" ]]; then
      echo "ERROR: Failed to timestamp-sign DMG for notarization." >&2
      exit 1
    fi
    codesign --force --timestamp=none --sign "${SIGN_ID}" "${DMG_PATH}"
  fi
fi

if [[ -n "${NOTARY_PROFILE}" && -n "${SIGN_ID}" ]]; then
  echo "==> Submitting DMG for Apple Notarization (profile: ${NOTARY_PROFILE})..."
  SUBMIT_OUT="$(xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" 2>&1)"
  echo "${SUBMIT_OUT}" | grep -E "id:|status:" | head -n 5 || true
  JOB_ID="$(echo "${SUBMIT_OUT}" | awk '/^ *id:/{print $2; exit}')"
  if [[ -z "${JOB_ID}" ]]; then
    echo "ERROR: failed to obtain notarization submission id" >&2
    echo "${SUBMIT_OUT}" >&2
    exit 1
  fi

  STATUS=""
  for _ in $(seq 1 60); do
    sleep 10
    STATUS="$(xcrun notarytool info "${JOB_ID}" --keychain-profile "${NOTARY_PROFILE}" 2>/dev/null | awk '/^ *status:/{$1=""; sub(/^ */, ""); print}')"
    [[ -z "${STATUS}" ]] && continue
    echo "    Notary status: ${STATUS}"
    [[ "${STATUS}" != "In Progress" ]] && break
  done

  if [[ "${STATUS}" != "Accepted" ]]; then
    echo "ERROR: Notarization failed with status: ${STATUS}" >&2
    xcrun notarytool log "${JOB_ID}" --keychain-profile "${NOTARY_PROFILE}" 2>&1 | head -n 40
    exit 1
  fi

  echo "==> Stapling notarization ticket to DMG and App..."
  xcrun stapler staple "${DMG_PATH}"
  xcrun stapler staple "${APP_BUNDLE}" || true
  echo "==> Verifying Gatekeeper assessment..."
  spctl -a -vv --type install "${DMG_PATH}" 2>&1 || true
  spctl --assess --verbose=4 "${APP_BUNDLE}" 2>&1 || true
fi

echo "==> Creating ZIP archive (from final signed/stapled app)..."
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

echo "Release artifacts ready:"
ls -lh "${DMG_PATH}" "${ZIP_PATH}"
