#!/usr/bin/env bash
# 自动升级的端到端测试（本机进行，不联网）：
#   1. 以当前 build/SJStats.app 为模板，做出“旧版”和“新版”两个包（独立的 bundle id，不影响正在使用的 SJStats）；
#   2. 用与发布相同的流程（make_appcast）为新版生成 dmg 与 appcast，签名用临时生成的测试密钥；
#   3. 在 127.0.0.1 上提供更新源，以测试模式启动旧版，检查它能否自动升级到新版并重启。
# 用法：先运行 ./scripts/build-app.sh，再运行本脚本。成功时退出码为 0。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/lib/signing.sh"
source "$ROOT/scripts/lib/appcast.sh"

TEMPLATE="$ROOT/build/SJStats.app"
WORK="$ROOT/build/update-test"
BUNDLE_ID="com.sjstats.updatetest"
PORT="${UPDATE_TEST_PORT:-8765}"
OLD_BUILD=9000
NEW_BUILD=9001

[ -d "$TEMPLATE" ] || { echo "请先运行 ./scripts/build-app.sh" >&2; exit 1; }
IDENTITY="$(REQUIRE_STABLE_SIGNING=1 resolve_sign_identity)"

rm -rf "$WORK"
mkdir -p "$WORK/old" "$WORK/new" "$WORK/feed" "$WORK/install"

# 临时测试密钥（不写入钥匙串）：私钥为 32 字节种子的 base64，与 generate_keys -x 导出的格式相同。
cat > "$WORK/keygen.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
PUBLIC_KEY="$(swift "$WORK/keygen.swift" "$WORK/ed_private.txt")"

make_version() {
    local dir="$1" short="$2" build="$3" plist="$1/SJStats.app/Contents/Info.plist"
    ditto "$TEMPLATE" "$dir/SJStats.app"
    /usr/libexec/PlistBuddy \
        -c "Set :CFBundleIdentifier $BUNDLE_ID" \
        -c "Set :CFBundleShortVersionString $short" \
        -c "Set :CFBundleVersion $build" \
        -c "Set :SUPublicEDKey $PUBLIC_KEY" "$plist"
    sign_app_bundle "$dir/SJStats.app" "$IDENTITY" "$ROOT/Resources/SJStats.entitlements" 2>/dev/null
}

make_version "$WORK/old" 99.0.0 "$OLD_BUILD"
make_version "$WORK/new" 99.0.1 "$NEW_BUILD"
echo "旧版签名：$(designated_requirement "$WORK/old/SJStats.app")"
echo "新版签名：$(designated_requirement "$WORK/new/SJStats.app")"

hdiutil create -volname "SJStats 99.0.1" -srcfolder "$WORK/new/SJStats.app" -format UDZO -ov \
    "$WORK/SJStats-99.0.1.dmg" >/dev/null 2>&1
printf '%s\n' "- 端到端测试版本。" > "$WORK/notes.md"
make_appcast "$WORK/SJStats-99.0.1.dmg" "http://127.0.0.1:$PORT/" "$WORK/feed" "$WORK/notes.md" \
    --ed-key-file "$WORK/ed_private.txt"

ditto "$WORK/old/SJStats.app" "$WORK/install/SJStats.app"
INSTALLED="$WORK/install/SJStats.app"
(cd "$WORK/feed" && exec python3 -m http.server "$PORT" --bind 127.0.0.1 >"$WORK/http.log" 2>&1) &
SERVER=$!
disown "$SERVER"
cleanup() {
    kill "$SERVER" 2>/dev/null || true
    pkill -f "$INSTALLED/Contents/MacOS/SJStats" 2>/dev/null || true
    defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
}
trap cleanup EXIT
sleep 1

STARTED="$(date +%s)"
open -n --env SJSTATS_UPDATE_TEST_DIR="$WORK" --env SJSTATS_FEED_URL="http://127.0.0.1:$PORT/appcast.xml" "$INSTALLED"

version_of() { /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INSTALLED/Contents/Info.plist" 2>/dev/null; }
for _ in $(seq 1 90); do
    sleep 1
    [ "$(version_of)" = "$NEW_BUILD" ] && break
done
sleep 5

echo "--- update-test.log"
cat "$WORK/update-test.log" 2>/dev/null || true
FAILED=0
if [ "$(version_of)" = "$NEW_BUILD" ]; then echo "✔ 已替换为新版（构建号 $NEW_BUILD）"; else echo "✘ 安装位置仍是构建号 $(version_of)"; FAILED=1; fi
if codesign --verify --deep --strict "$INSTALLED" 2>/dev/null; then echo "✔ 安装后签名校验通过"; else echo "✘ 安装后签名校验失败"; FAILED=1; fi
RELAUNCHED=0
for pid in $(pgrep -f "$INSTALLED/Contents/MacOS/SJStats" || true); do
    START="$(date -j -f '%a %b %d %T %Y' "$(ps -p "$pid" -o lstart= | xargs)" +%s 2>/dev/null || echo 0)"
    [ "$START" -gt "$STARTED" ] && RELAUNCHED=1
done
if [ "$RELAUNCHED" = 1 ]; then echo "✔ 新版已自动重启"; else echo "✘ 没有检测到重启后的新版进程"; FAILED=1; fi
exit "$FAILED"
