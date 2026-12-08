#!/usr/bin/env bash
set -euo pipefail

OPENWRT_VERSION="${OPENWRT_VERSION:-24.10.0}"
TARGET="${TARGET:-ramips}"
SUBTARGET="${SUBTARGET:-mt7621}"
PROFILE="${PROFILE:-xiaomi_mi-router-ac2100}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/build}"
SDK_BASENAME="${SDK_BASENAME:-openwrt-sdk-${OPENWRT_VERSION}-${TARGET}-${SUBTARGET}_gcc-13.3.0_musl.Linux-x86_64}"
SDK_ARCHIVE="${SDK_BASENAME}.tar.zst"
SDK_URL="https://downloads.openwrt.org/releases/${OPENWRT_VERSION}/targets/${TARGET}/${SUBTARGET}/${SDK_ARCHIVE}"
SDK_DIR="$WORK_DIR/$SDK_BASENAME"

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

SDK_PARTIAL="$SDK_ARCHIVE.part"

download_sdk() {
  local curl_options=(
    -fL
    --continue-at -
    --retry 5
    --retry-delay 5
    --retry-all-errors
    --retry-max-time 300
    -o "$SDK_PARTIAL"
    "$SDK_URL"
  )
  curl "${curl_options[@]}"
}

if [ ! -f "$SDK_ARCHIVE" ]; then
  echo "Downloading SDK: $SDK_URL"
  if ! download_sdk; then
    echo "Primary SDK download failed; retrying over HTTP/1.1"
    curl --http1.1 \
      -fL \
      --continue-at - \
      --retry 5 \
      --retry-delay 5 \
      --retry-all-errors \
      --retry-max-time 300 \
      -o "$SDK_PARTIAL" "$SDK_URL"
  fi
  mv "$SDK_PARTIAL" "$SDK_ARCHIVE"
fi

if [ ! -d "$SDK_DIR" ]; then
  echo "Extracting SDK: $SDK_ARCHIVE"
  tar --use-compress-program=unzstd -xf "$SDK_ARCHIVE"
fi

cd "$SDK_DIR"
mkdir -p package
rm -rf package/netbird
cp -a "$ROOT_DIR/package/netbird" package/netbird

# Ensure the target profile exists in the release metadata. The SDK builds packages by arch,
# but this check prevents using the wrong OpenWrt target for the requested router.
curl -fsSL "https://downloads.openwrt.org/releases/${OPENWRT_VERSION}/targets/${TARGET}/${SUBTARGET}/profiles.json" \
  | jq -e --arg profile "$PROFILE" '.profiles[$profile] != null' >/dev/null

make defconfig
make package/netbird/{clean,compile} V=s

printf '\nBuilt packages:\n'
find bin/packages bin/targets -name 'netbird_*.ipk' -print
