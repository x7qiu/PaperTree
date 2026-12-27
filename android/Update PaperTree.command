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

valid_endpoint() {
  local address="$1" octet
  [[ "$address" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3}):([0-9]{1,5})$ ]] || return 1
  for octet in "${BASH_REMATCH[@]:1:4}"; do
    (( 10#$octet <= 255 )) || return 1
  done
  (( 10#${BASH_REMATCH[5]} > 0 && 10#${BASH_REMATCH[5]} <= 65535 ))
}

# Wireless debugging can display Clash Meta's VPN interface on Android.
# Keep the tablet's port, but never guess its Wi-Fi address from nearby devices.
wifi_endpoint() {
  local endpoint="$1" host="${1%:*}" port="${1##*:}" paired_host="${2:-}"
  if [[ "$host" == "172.19.0.1" ]]; then
    echo "172.19.0.1 is commonly Clash Meta's VPN address." >&2
    if [[ -n "$paired_host" ]]; then
      host="$paired_host"
      echo "Using the tablet's pairing IP with connection port $port." >&2
    else
      echo "Use the tablet's Wi-Fi IP from Settings > Connections > Wi-Fi > gear next to your network." >&2
      echo "I'll keep port $port. To use 172.19.0.1 only if it is your actual Wi-Fi IP, enter it again." >&2
      read -r -p "Tablet Wi-Fi IPv4 address only (Return to cancel): " host || return 1
      [[ -n "$host" ]] || return 1
    fi
    endpoint="$host:$port"
  fi
  valid_endpoint "$endpoint" || { echo "Expected a valid IPv4 address and port." >&2; return 1; }
  printf '%s\n' "$endpoint"
}

pairing=""
pair_with_code() {
  echo "On the tablet, go to Developer options > Wireless debugging > Pair device with pairing code."
  echo "Keep the popup open. Enter its IP address and port first, then the six-digit code when ADB asks."
  read -r -p "Pairing IP:port (example 192.168.1.20:37123): " pairing
  [[ -n "$pairing" ]] || exit 0
  valid_endpoint "$pairing" || fail "Expected the IPv4 address and port from the pairing popup."
  pairing=$(wifi_endpoint "$pairing") || exit 1
  "$adb" pair "$pairing" || fail "Pairing failed. Check local network access and try a fresh pairing code on the same trusted Wi-Fi."
}

# Only time out the local QR client. Do not restart the ADB server or disconnect other devices.
qr_available=false
if [[ -x /usr/bin/perl ]] && "$adb" help | grep -F 'pair [--qr' >/dev/null; then
  qr_available=true
fi
echo "1  Install over USB or paired Wi-Fi"
echo "2  Pair over Wi-Fi using a six-digit code, then install"
echo "3  Copy the APK to My Drive / PaperTree Updates"
if $qr_available; then echo "4  Pair by QR code (45 seconds, then use a pairing code)"; fi
read -r -p "Choose a method, or press Return to cancel: " method
case "$method" in
  1) ;;
  2) pair_with_code; sleep 2 ;;
  3) publish_copy; exit 0 ;;
  4)
    $qr_available || fail "QR pairing is unavailable. Choose option 2."
    echo "Use the same trusted Wi-Fi. On Android, open Developer options > Wireless debugging > Pair device with QR code."
    if ! /usr/bin/perl -e 'alarm 45; exec @ARGV or die $!' "$adb" pair --qr; then
      echo "QR pairing did not finish. Close the scanner on the tablet."
      pair_with_code
    fi
    sleep 2 ;;
  *) exit 0 ;;
esac

list_devices() { "$adb" devices -l | awk '$2=="device" {print $0}'; }
devices=$(list_devices)
if [[ -z "$devices" ]]; then
  echo "No device was discovered automatically. For USB, accept the tablet prompt and press Return."
  echo "For Wi-Fi, use IP address & port on the MAIN Wireless debugging screen."
  echo "The connection port is different from the pairing port."
  if [[ -n "$pairing" ]]; then
    echo "You can enter just the connection port for ${pairing%:*}."
  fi
  read -r -p "Connection IP:port: " address
  if [[ -n "$address" ]]; then
    if [[ -n "$pairing" && "$address" =~ ^[0-9]+$ ]]; then
      address="${pairing%:*}:$address"
    fi
    valid_endpoint "$address" || fail "Expected the IPv4 address and port from the main Wireless debugging screen."
    address=$(wifi_endpoint "$address" "${pairing%:*}") || exit 1
    [[ "$address" != "$pairing" ]] || fail "That was the pairing address. Run option 1 with the main Wireless debugging address."
    "$adb" connect "$address" || fail "Connection failed. Try option 1 with the current connection port or use USB."
  fi
  devices=$(list_devices)
fi
[[ -n "$devices" ]] || fail "No device connected. Check the Wi-Fi network and Terminal's Local Network access, or use USB."
echo "$devices" | cat -n
read -r -p "Device number to update (Return to cancel): " choice
[[ "$choice" =~ ^[1-9][0-9]*$ ]] || exit 0
serial=$(echo "$devices" | awk -v n="$choice" 'NR==n {print $1}')
[[ -n "$serial" ]] || fail "Unknown device."
"$adb" -s "$serial" install -r "$apk"
echo "Installed PaperTree $version. You can disable debugging when finished."
