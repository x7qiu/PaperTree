#!/bin/bash
# Private distribution only. Never run in the public CI job.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
if [[ -z "${JAVA_HOME:-}" && -d /opt/homebrew/opt/openjdk@17 ]]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
fi
export PATH="${JAVA_HOME:?Set JAVA_HOME to a JDK 17 installation}/bin:$PATH"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
private="${PAPERTREE_SIGNING_DIR:-$HOME/Library/Application Support/PaperTree Android}"
key="$private/reader.p12"
pass="$private/password"
if [[ "${1:-}" == "--create-key" ]]; then
  if [[ -e "$key" || -e "$pass" ]]; then
    echo "Signing material already exists. Keep it for updates." >&2
    exit 1
  fi
  mkdir -p "$private"
  openssl rand -base64 32 > "$pass"
  keytool -genkeypair -keystore "$key" -alias reader -storetype PKCS12 \
    -storepass:file "$pass" -dname "CN=PaperTree Personal" -keyalg RSA -keysize 3072 -validity 12000
  echo "Back up the private directory securely before distributing any build."
fi
keytool -list -v -keystore "$key" -alias reader -storepass:file "$pass" | grep 'SHA1:'
if [[ "${1:-}" == "--create-key" || "${1:-}" == "--fingerprint" ]]; then exit 0; fi
tools="$ANDROID_HOME/build-tools/35.0.0"
./gradlew testDebugUnitTest lintDebug assembleRelease
mkdir -p "$private/builds"
out="$private/builds/PaperTree.apk"
"$tools/zipalign" -f -P 16 4 app/build/outputs/apk/release/app-release-unsigned.apk "$private/builds/aligned.apk"
"$tools/apksigner" sign --ks "$key" --ks-pass "file:$pass" --ks-key-alias reader \
  --out "$out" "$private/builds/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs "$out"
shasum -a 256 "$out" > "$out.sha256"
echo "$out"
