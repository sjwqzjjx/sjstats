#!/usr/bin/env bash
# 构建 release 版并组装成 build/SJStats.app（含 Sparkle.framework），按 scripts/lib/signing.sh 的规则签名。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/SJStats.app"
CONFIG="${CONFIG:-release}"

cd "$ROOT"
source "$ROOT/scripts/lib/signing.sh"
swift build -c "$CONFIG" --arch arm64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"
BIN="$BIN_DIR/SJStats"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/SJStats"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT/Resources/Glyphs" "$APP/Contents/Resources/Glyphs"

# Sparkle 框架（自动更新）。应用未沙盒化，不需要框架里的 XPC 服务，删掉以减少需要签名的部件。
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/XPCServices"

IDENTITY="$(resolve_sign_identity)"
sign_app_bundle "$APP" "$IDENTITY" "$ROOT/Resources/SJStats.entitlements" 2>&1 | grep -v "replacing existing signature" || true
codesign --verify --deep --strict "$APP"

echo "签名身份：$(designated_requirement "$APP")"
echo "已生成：$APP"
