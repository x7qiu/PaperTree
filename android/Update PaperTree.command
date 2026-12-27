#!/bin/bash
# Run on the Mac. Only the signed APK ever leaves the private build directory.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if [[ -z "${JAVA_HOME:-}" && -d /opt/homebrew/opt/openjdk@17 ]]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
fi
export PATH="${JAVA_HOME:?Set JAVA_HOME to JDK 17}/bin:$PATH"
adb="$ANDROID_HOME/platform-tools/adb"
tools="$ANDROID_HOME/build-tools/35.0.0"
private="${PAPERTREE_SIGNING_DIR:-$HOME/Library/Application Support/PaperTree Android}"
apk="$private/builds/PaperTree.apk"
fail() { echo "$*" >&2; exit 1; }
[[ -f "$apk" ]] || fail "Run android/private-build.sh first."
expected=$(./private-build.sh --fingerprint | awk '/SHA1:/ {print $2}' | tr -d : | tr A-F a-f)
cert=$("$tools/apksigner" verify --print-certs "$apk")
actual=$(echo "$cert" | awk '/certificate SHA-1 digest:/ {print $NF}')
[[ -n "$expected" && "$actual" == "$expected" ]] || fail "Unexpected signing certificate. Stopping."
info=$("$tools/aapt" dump badging "$apk" | sed -n '/^package: /p')
[[ "$info" == "package: name='io.github.x7qiu.papertree' "* ]] || fail "Unexpected app ID."
version=$(echo "$info" | sed -n "s/.*versionName='\([0-9.]*\)'.*/\1/p")
[[ -n "$version" ]] || fail "Cannot read version."
echo "PaperTree $version · verified private build"
if [[ "${1:-}" == "--check" ]]; then "$adb" devices -l; exit 0; fi

publish_copy() {
  local drives=("$HOME"/Library/CloudStorage/GoogleDrive-*/"My Drive")
  [[ ${#drives[@]} -eq 1 && -d "${drives[0]}" ]] || fail "Expected one Google Drive for desktop account."
  local folder="${drives[0]}/PaperTree Updates"
  local target="$folder/PaperTree-$version.apk"
  echo "Copy the signed APK to $folder? The library stays separate."
  read -r -p "Type yes to copy: " answer
  [[ "$answer" == yes ]] || exit 0
  [[ ! -L "$folder" ]] || fail "Refusing a linked destination."
  mkdir -p "$folder"
  if [[ ! -e "$target" && ! -L "$target" ]]; then
    ( set -C; cat "$apk" > "$target" )
  fi
  [[ -f "$target" && ! -L "$target" ]] && cmp -s "$apk" "$target" ||
    fail "The destination differs from this build. No existing file was replaced."
  echo "Verified $target. Open PaperTree Updates in Drive on your tablet after sync."
}

echo "1  Install over USB or paired Wi-Fi"
echo "2  Pair a tablet over Wi-Fi, then install"
echo "3  Copy the APK to My Drive / PaperTree Updates"
read -r -p "Choose a method, or press Return to cancel: " method
case "$method" in
  1) ;;
  2)
    echo "Use the same trusted Wi-Fi on both devices. On Android, open Developer options > Wireless debugging."
    if "$adb" help | grep -q 'pair \[--qr'; then
      echo "Tap Pair device with QR code, then scan the code shown here."
      "$adb" pair --qr
    else
      echo "Tap Pair device with pairing code."
      read -r -p "Pairing IP:port from the popup: " pairing
      [[ "$pairing" =~ ^[0-9.]+:[0-9]+$ ]] || fail "Expected IP:port."
      "$adb" pair "$pairing"
    fi
    sleep 2 ;;
  3) publish_copy; exit 0 ;;
  *) exit 0 ;;
esac

list_devices() { "$adb" devices -l | awk '$2=="device" {print $0}'; }
devices=$(list_devices)
if [[ -z "$devices" ]]; then
  echo "No authorized devices found. Check the USB prompt or enable Wireless debugging on a paired tablet."
  read -r -p "Wi-Fi IP:port on the main Wireless debugging screen (Return to retry USB): " address
  if [[ -n "$address" ]]; then
    [[ "$address" =~ ^[0-9.]+:[0-9]+$ ]] || fail "Expected IP:port."
    "$adb" connect "$address"
  fi
  devices=$(list_devices)
fi
[[ -n "$devices" ]] || fail "No device connected. No changes made."
echo "$devices" | cat -n
read -r -p "Device number to update (Return to cancel): " choice
[[ "$choice" =~ ^[1-9][0-9]*$ ]] || exit 0
serial=$(echo "$devices" | awk -v n="$choice" 'NR==n {print $1}')
[[ -n "$serial" ]] || fail "Unknown device."
"$adb" -s "$serial" install -r "$apk"
echo "Installed PaperTree $version. You can disable debugging when finished."
