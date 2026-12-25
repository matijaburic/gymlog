#!/usr/bin/env bash
# Encrypt a build artifact for an explicitly supplied recipient certificate.
set -euo pipefail
set +x
umask 077
: "${GYMLOG_DELIVERY_CERT_B64:?Missing recipient public certificate}"
[[ $# == 2 ]] || exit 1
[[ -s "$1" && ! -e "$2" ]] || exit 1
tmp=$(mktemp -d "${RUNNER_TEMP:?}/gymlog-delivery.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%s' "$GYMLOG_DELIVERY_CERT_B64" | base64 --decode > "$tmp/recipient.der"
openssl x509 -inform DER -in "$tmp/recipient.der" -out "$tmp/recipient.pem"
openssl x509 -in "$tmp/recipient.pem" -checkend 0 -noout
# RSA key transport, authenticated AES-256-GCM content encryption.
openssl cms -encrypt -binary -aes-256-gcm -outform DER \
  -in "$1" -out "$tmp/encrypted.cms" "$tmp/recipient.pem"
test -s "$tmp/encrypted.cms"
mv -- "$tmp/encrypted.cms" "$2"
