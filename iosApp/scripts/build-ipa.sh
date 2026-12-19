#!/usr/bin/env bash
# Zhihu++ Swift — Build unsigned iOS 27.3 SDK Release IPA (SideStore / AltStore / TrollStore compatible)
# SPDX-License-Identifier: AGPL-3.0-only

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
IOS_DIR="$ROOT_DIR/iosApp"
BUILD_DIR="${1:-$ROOT_DIR/build/ios}"
BUNDLE_ID="${BUNDLE_ID:-com.github.zly2006.zhihu.ios.swift}"
VERSION_NAME="${VERSION_NAME:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Toolchain info"
xcode-select -p
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version

if command -v xcodegen >/dev/null 2>&1 && [ -f "$IOS_DIR/project.yml" ]; then
  echo "==> Regenerating ZhihuPlusPlus.xcodeproj via XcodeGen"
  (cd "$IOS_DIR" && xcodegen generate)
fi

DERIVED_DATA="$BUILD_DIR/DerivedData"
echo "==> Compiling ZhihuPlusPlus (arm64 Release, iOS 27.3 SDK, Liquid Glass)"
xcodebuild \
  -project "$IOS_DIR/ZhihuPlusPlus.xcodeproj" \
  -scheme ZhihuPlusPlus \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS=arm64 \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  MARKETING_VERSION="$VERSION_NAME" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$DERIVED_DATA/Build/Products/Release-iphoneos/ZhihuPlusPlus.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: Built ZhihuPlusPlus.app not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Verifying arm64 Mach-O binary & Info.plist"
/usr/bin/lipo -archs "$APP_PATH/ZhihuPlusPlus"
/usr/bin/plutil -p "$APP_PATH/Info.plist" | grep -E "CFBundleIdentifier|DTPlatformVersion|DTSDKName|MinimumOSVersion" || true

echo "==> Packaging Payload into unsigned IPA"
PAYLOAD_DIR="$BUILD_DIR/Payload"
mkdir -p "$PAYLOAD_DIR"
/usr/bin/ditto --norsrc "$APP_PATH" "$PAYLOAD_DIR/ZhihuPlusPlus.app"

IPA_NAME="ZhihuPlusPlus-Swift-iOS27.3-LiquidGlass-arm64-unsigned.ipa"
IPA_PATH="$BUILD_DIR/$IPA_NAME"
(cd "$BUILD_DIR" && /usr/bin/ditto -c -k --norsrc --keepParent Payload "$IPA_PATH")
rm -rf "$PAYLOAD_DIR"

shasum -a 256 "$IPA_PATH" > "$BUILD_DIR/SHA256SUMS.txt"
cat "$BUILD_DIR/SHA256SUMS.txt"
ls -lh "$IPA_PATH"
echo "==> Done: $IPA_PATH"
