#!/usr/bin/env bash
# 构建 release 版并打包成 build/SJStats.app（本地临时签名）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/SJStats.app"
CONFIG="${CONFIG:-release}"

cd "$ROOT"
swift build -c "$CONFIG" --arch arm64
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/SJStats"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SJStats"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$ROOT/Resources/Glyphs" "$APP/Contents/Resources/Glyphs"

# 没有 Developer ID 证书时使用临时签名，仅供本机运行。
IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "已生成：$APP"
