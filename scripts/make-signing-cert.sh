#!/bin/bash
# 로컬 빌드용 자체 서명 코드 서명 인증서를 로그인 키체인에 만든다.
# ad-hoc 서명은 빌드할 때마다 서명이 바뀌어 macOS 가 다른 앱으로 보고, 전체 디스크 접근 권한 같은
# 개인정보 보호 허용이 사라진다. 같은 인증서로 서명하면 허용이 다시 빌드해도 유지된다.
# 이미 있으면 아무것도 하지 않는다. build-app.sh 는 이 인증서가 있으면 저절로 쓴다.
set -euo pipefail

NAME="${1:-Explorer Local Signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "==> 이미 있음: $NAME"
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASS="$(openssl rand -hex 16)"

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/identity.p12" -passout "pass:$PASS"
# codesign 이 키를 쓸 때 묻지 않도록 허용해 둔다.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "==> 만듦: $NAME (로그인 키체인)"
