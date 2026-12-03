#!/usr/bin/env bash
# 发布新版本：检查 → 测试 → 打包 → 生成签名的 appcast →（可选）上传到 GitHub Release。
#
# 用法：
#   ./scripts/release.sh            只生成发布文件到 build/release/<版本号>/，不上传
#   ./scripts/release.sh --publish  生成后用 gh 创建 GitHub Release 并上传 dmg 与 appcast.xml
#
# 前提：
#   - 已修改 Resources/Info.plist 的版本号与构建号，并在 CHANGE.md 与 CHANGE.en.md 最上方写好这一版的记录；
#   - 登录钥匙串中有签名证书（create-signing-cert.sh）与 Sparkle 私钥（generate_keys --account sjstats）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/scripts/lib/signing.sh"
source "$ROOT/scripts/lib/appcast.sh"

REPO="sjwqzjjx/sjstats"
KEY_ACCOUNT="${SPARKLE_KEY_ACCOUNT:-sjstats}"
PUBLISH=0
[ "${1:-}" = "--publish" ] && PUBLISH=1

PLIST="$ROOT/Resources/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
TAG="v$VERSION"
OUT="$ROOT/build/release/$VERSION"
fail() { echo "错误：$*" >&2; exit 1; }

echo "== 发布 SJStats $VERSION（构建号 $BUILD）"

# 1. 更新说明：CHANGE.md 中必须有这一版的记录，且构建号一致。
grep -qF "## $VERSION（构建号 $BUILD）" CHANGE.md || fail "CHANGE.md 中没有“## $VERSION（构建号 $BUILD）”的记录。"
NOTES="$(extract_release_notes "$VERSION" CHANGE.md)"
[ -n "$NOTES" ] || fail "CHANGE.md 中 $VERSION 的记录是空的。"
grep -qF "## $VERSION (build $BUILD)" CHANGE.en.md || fail "CHANGE.en.md 中没有“## $VERSION (build $BUILD)”的英文记录。"

# 2. 构建号必须大于线上最新版本，否则已安装的用户收不到这次更新。
ONLINE="$(curl -fsL --max-time 20 "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$PLIST")" 2>/dev/null \
    | sed -n 's:.*<sparkle\:version>\([0-9]*\)</sparkle\:version>.*:\1:p' | sort -n | tail -1 || true)"
if [ -n "$ONLINE" ]; then
    [ "$BUILD" -gt "$ONLINE" ] || fail "构建号 $BUILD 不大于线上最新版本的构建号 $ONLINE。"
    echo "线上最新构建号：$ONLINE"
else
    echo "线上还没有 appcast（首次发布自动更新版本）。"
fi

# 3. 签名身份与私钥。
REQUIRE_STABLE_SIGNING=1 resolve_sign_identity >/dev/null
"$SPARKLE_BIN/generate_keys" --account "$KEY_ACCOUNT" -p >/dev/null 2>&1 \
    || fail "登录钥匙串中没有 Sparkle 私钥（账户 $KEY_ACCOUNT）。"
PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" --account "$KEY_ACCOUNT" -p)"
[ "$PUBLIC_KEY" = "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$PLIST")" ] \
    || fail "钥匙串中的 Sparkle 公钥与 Info.plist 的 SUPublicEDKey 不一致。"

# 4. 测试与打包（REQUIRE_STABLE_SIGNING 让 build-app.sh 拒绝临时签名）。
swift test
REQUIRE_STABLE_SIGNING=1 ./scripts/build-dmg.sh
DMG="$ROOT/build/SJStats-$VERSION.dmg"

# 5. 生成 appcast（下载地址指向这一版的 Release 附件）。
rm -rf "$OUT"
mkdir -p "$OUT"
printf '%s\n' "$NOTES" > "$OUT/release-notes.md"
make_appcast "$DMG" "https://github.com/$REPO/releases/download/$TAG/" "$OUT" "$OUT/release-notes.md" \
    --account "$KEY_ACCOUNT"
grep -q "sparkle:edSignature=" "$OUT/appcast.xml" || fail "appcast 中没有 EdDSA 签名。"
echo "已生成：$OUT/SJStats-$VERSION.dmg、$OUT/appcast.xml、$OUT/release-notes.md"

if [ "$PUBLISH" = 0 ]; then
    cat <<EOF

未上传。检查无误后发布：
  ./scripts/release.sh --publish
或在 https://github.com/$REPO/releases/new 手动创建：
  - 标签 $TAG，标题“SJStats $VERSION”，说明粘贴 release-notes.md；
  - 上传 SJStats-$VERSION.dmg 与 appcast.xml 两个附件（appcast.xml 文件名不能改）；
  - 不要勾选 pre-release，否则 latest 地址不会指向它。
EOF
    exit 0
fi

# 6. 上传：需要 gh 已登录，且当前提交已推送（Release 的标签打在这个提交上）。
command -v gh >/dev/null || fail "没有安装 gh（brew install gh），或改为手动上传。"
[ -z "$(git status --porcelain)" ] || fail "工作区有未提交的修改，请先提交并推送。"
HEAD_SHA="$(git rev-parse HEAD)"
git fetch --quiet origin
git branch -r --contains "$HEAD_SHA" | grep -q . || fail "当前提交尚未推送到 GitHub。"
gh release create "$TAG" "$OUT/SJStats-$VERSION.dmg" "$OUT/appcast.xml" \
    --repo "$REPO" --target "$HEAD_SHA" --title "SJStats $VERSION" --notes-file "$OUT/release-notes.md"
echo "已发布：https://github.com/$REPO/releases/tag/$TAG"
