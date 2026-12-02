# 签名相关的公共函数，由 build-app.sh、release.sh、test-update.sh 引用（source）。

# 输出要使用的签名身份：SIGN_IDENTITY 优先（可填 Developer ID，或填 - 强制临时签名）；
# 否则使用 create-signing-cert.sh 创建的自签名证书；都没有时输出 -（临时签名）。
# 设置 REQUIRE_STABLE_SIGNING=1 时，临时签名视为错误（对外发布必须用固定身份）。
resolve_sign_identity() {
    local cert_name="${SIGN_CERT_NAME:-SJStats Signing}" identity hashes
    if [ -n "${SIGN_IDENTITY:-}" ]; then
        identity="$SIGN_IDENTITY"
    else
        hashes="$(security find-identity -p codesigning | grep -F "\"$cert_name\"" | awk '{print $2}' | sort -u || true)"
        if [ "$(printf '%s\n' "$hashes" | grep -c . || true)" -gt 1 ]; then
            echo "错误：钥匙串中有多个名为“$cert_name”的证书，签名身份不唯一，请删除多余的那个：" >&2
            printf '%s\n' "$hashes" >&2
            return 1
        fi
        identity="${hashes:--}"
    fi
    if [ "$identity" = "-" ]; then
        if [ "${REQUIRE_STABLE_SIGNING:-0}" = 1 ]; then
            echo "错误：没有固定的签名身份。请先运行 ./scripts/create-signing-cert.sh，或设置 SIGN_IDENTITY。" >&2
            return 1
        fi
        echo "警告：使用临时签名。每次构建的签名身份都不同，自动升级不可用，系统授权在每次更新后都要重新允许。" >&2
        echo "      运行 ./scripts/create-signing-cert.sh 创建固定的签名证书。" >&2
    fi
    printf '%s\n' "$identity"
}

# 从内到外签名应用包：先签 Sparkle 框架内的可执行部件，再签框架，最后签应用。
# 用法：sign_app_bundle <应用路径> <签名身份> <授权文件>
sign_app_bundle() {
    local app="$1" identity="$2" entitlements="$3"
    local sparkle="$app/Contents/Frameworks/Sparkle.framework"
    local args=(--force --options runtime --sign "$identity")
    if [ -d "$sparkle" ]; then
        codesign "${args[@]}" "$sparkle/Versions/B/Autoupdate"
        codesign "${args[@]}" "$sparkle/Versions/B/Updater.app"
        codesign "${args[@]}" "$sparkle"
    fi
    codesign "${args[@]}" --entitlements "$entitlements" "$app"
    codesign --verify --deep --strict "$app"
}

# 输出应用的签名身份（designated requirement）。
designated_requirement() {
    codesign -d -r- "$1" 2>&1 | sed -n 's/^#* *designated => //p'
}
