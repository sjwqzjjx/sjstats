#!/usr/bin/env bash
# 在登录钥匙串中创建 SJStats 的自签名代码签名证书。
#
# 为什么需要：临时签名（ad-hoc）的签名身份是二进制的哈希值，每次构建都不同，导致
#   - Sparkle 自动升级无法通过新旧版本的签名一致性检查；
#   - 系统授权（“下载”文件夹、控制“访达”等）在每次升级后失效。
# 自签名证书让签名身份固定为“bundle id + 证书”，与具体构建无关。
#
# 证书只需创建一次，之后 build-app.sh 会自动使用。务必备份（见脚本结尾的提示）：
# 换了证书，已安装的旧版就无法自动升级到用新证书签名的版本。
set -euo pipefail

NAME="${SIGN_CERT_NAME:-SJStats Signing}"
DAYS="${SIGN_CERT_DAYS:-7300}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning "$KEYCHAIN" | grep -qF "\"$NAME\""; then
    echo "登录钥匙串中已有名为“$NAME”的签名身份，不再重复创建。" >&2
    security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" >&2
    exit 1
fi

WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days "$DAYS" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null

# 钥匙串只认旧式的 PKCS#12 加密算法；口令只在导入时临时使用。
PASS="$(openssl rand -hex 24)"
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 \
    -out "$WORK/cert.p12" -passout "pass:$PASS"

security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null

HASH="$(security find-identity -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" | head -1 | awk '{print $2}')"
echo "已创建签名证书“$NAME”（SHA-1：$HASH，有效期 $DAYS 天）。"
cat <<EOF

接下来：
1. 运行 ./scripts/build-app.sh。首次签名时系统会询问“codesign 想要使用钥匙串中的密钥”，
   输入登录密码并点“始终允许”。
2. 备份证书：打开“钥匙串访问” › 登录 › 我的证书，右键“$NAME” › 导出，存为 .p12 并设置口令，
   放到安全的离线位置。换一台 Mac 构建时导入这个文件即可。
EOF
