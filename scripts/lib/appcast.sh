# 生成 Sparkle 更新清单（appcast）的公共函数，由 release.sh 与 test-update.sh 引用（source）。

SPARKLE_BIN="${SPARKLE_BIN:-$ROOT/.build/artifacts/sparkle/Sparkle/bin}"

# 从 CHANGE.md 中取出某个版本的记录（标题行之后、下一个“## ”之前），作为更新说明。
# 用法：extract_release_notes <版本号> <CHANGE.md 路径>
extract_release_notes() {
    awk -v head="## $1（" 'index($0, head) == 1 { found = 1; next } found && /^## / { exit } found { print }' "$2" \
        | sed -e '/./,$!d'
}

# 生成 appcast.xml：更新说明嵌入清单，dmg 用 EdDSA 签名。
# 用法：make_appcast <dmg> <下载地址前缀> <输出目录> <更新说明.md> [generate_appcast 的其他参数…]
# 签名私钥默认取登录钥匙串的 sjstats 账户，可通过其他参数改为 --ed-key-file。
make_appcast() {
    local dmg="$1" prefix="$2" out="$3" notes="$4"
    shift 4
    local staging name
    staging="$(mktemp -d)"
    name="$(basename "$dmg" .dmg)"
    cp "$dmg" "$staging/"
    cp "$notes" "$staging/$name.md"
    "$SPARKLE_BIN/generate_appcast" "$@" \
        --embed-release-notes --maximum-deltas 0 \
        --download-url-prefix "$prefix" \
        -o "$out/appcast.xml" "$staging" >/dev/null
    cp "$dmg" "$out/"
    rm -rf "$staging"
}
