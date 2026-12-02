#!/usr/bin/env bash
# 构建 SJStats.app 并打包为 dmg：内含应用与“应用程序”文件夹的快捷方式，拖入即可安装。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/SJStats.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
DMG="$ROOT/build/SJStats-$VERSION.dmg"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

"$ROOT/scripts/build-app.sh"

cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create \
    -volname "SJStats $VERSION" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    "$DMG" >/dev/null

# 校验镜像完整性
hdiutil verify "$DMG" >/dev/null

echo "已生成：$DMG（$(du -h "$DMG" | cut -f1)）"
