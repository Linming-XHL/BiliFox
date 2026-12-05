#!/usr/bin/env bash
set -euo pipefail
umask 077

repo=Linming-XHL/BiliFox
alias=bilifox-release
keystore=${1:?"Usage: bash tool/setup_android_signing.sh /private/path/bilifox-release.p12"}

gh secret list --repo "$repo" >/dev/null
pinned=$(gh variable list --repo "$repo" --json name,value \
  --jq '.[] | select(.name == "BILIFOX_SIGNING_CERT_SHA256") | .value')

if [[ ! -f "$keystore" && -n "$pinned" ]]; then
    echo "A release certificate is already pinned. Use its original keystore." >&2
    exit 1
fi

read -rsp 'Keystore password (at least six characters): ' BILIFOX_SETUP_PASSWORD
printf '\n'
if (( ${#BILIFOX_SETUP_PASSWORD} < 6 )); then
    echo "Password must be at least six characters." >&2
    exit 1
fi
export BILIFOX_SETUP_PASSWORD

if [[ ! -f "$keystore" ]]; then
    read -rsp 'Confirm keystore password: ' confirmation
    printf '\n'
    if [[ "$confirmation" != "$BILIFOX_SETUP_PASSWORD" ]]; then
        echo "Passwords differ." >&2
        exit 1
    fi
    keytool -genkeypair -storetype PKCS12 -keystore "$keystore" \
      -storepass:env BILIFOX_SETUP_PASSWORD -alias "$alias" \
      -keyalg RSA -keysize 3072 -validity 10950 -dname 'CN=BiliFox Release'
fi

fingerprint=$(keytool -exportcert -keystore "$keystore" \
  -storepass:env BILIFOX_SETUP_PASSWORD -alias "$alias" | sha256sum | cut -d ' ' -f 1)
if [[ -n "$pinned" && "${pinned,,}" != "$fingerprint" ]]; then
    echo "This keystore does not match the pinned release certificate." >&2
    exit 1
fi

# Pin first so a failed upload can only be retried with the same certificate.
gh variable set BILIFOX_SIGNING_CERT_SHA256 --repo "$repo" --body "$fingerprint"
base64 < "$keystore" | tr -d '\n' | gh secret set BILIFOX_SIGNING_KEYSTORE --repo "$repo"
printf '%s' "$BILIFOX_SETUP_PASSWORD" | gh secret set BILIFOX_SIGNING_PASSWORD --repo "$repo"
unset BILIFOX_SETUP_PASSWORD
printf 'Android release certificate SHA-256: %s\n' "$fingerprint"
