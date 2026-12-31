#!/bin/bash
# Signs the app you give it with Islo's own certificate, and makes that certificate the first time.
# macOS ties permissions to the signature. Without a certificate, every new version would have to be allowed again.
# The certificate lives in its own keychain. That keychain's password is in the login keychain, under "Islo signing".
set -euo pipefail
app=$1
keychain=$HOME/Library/Keychains/islo-signing.keychain-db
service="Islo signing"

if [ ! -e "$keychain" ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  password=$(/usr/bin/openssl rand -hex 24)
  cat > "$work/request" <<'REQUEST'
[req]
distinguished_name = name
x509_extensions = extensions
prompt = no
[name]
CN = Islo
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
REQUEST
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$work/request" -keyout "$work/key" -out "$work/certificate" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -name Islo -inkey "$work/key" -in "$work/certificate" -out "$work/both.p12" -passout "pass:$password"
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings "$keychain"
  security import "$work/both.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign > /dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
  security add-generic-password -U -a islo -s "$service" -w "$password"
  rm -rf "$work"
fi

security unlock-keychain -p "$(security find-generic-password -a islo -s "$service" -w)" "$keychain"
certificate=$(security find-certificate -c Islo -Z "$keychain" | awk '/SHA-1 hash/ {print $3}')

# codesign only looks in keychains on the user's list, so this one is on it just while signing.
list=()
while IFS= read -r line; do line=${line#*\"}; list+=("${line%\"*}"); done < <(security list-keychains -d user | grep -v islo-signing)
trap 'security list-keychains -d user -s "${list[@]}"' EXIT
security list-keychains -d user -s "${list[@]}" "$keychain"
codesign --force --timestamp=none --sign "$certificate" "$app"
