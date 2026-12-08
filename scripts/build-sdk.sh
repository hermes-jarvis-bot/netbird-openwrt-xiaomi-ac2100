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
SDK_PATH="releases/${OPENWRT_VERSION}/targets/${TARGET}/${SUBTARGET}"
SDK_HOSTS=(
  "https://downloads.openwrt.org"
  "https://openwrt.tetaneutral.net"
)
SDK_DIR="$WORK_DIR/$SDK_BASENAME"

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

curl_retry() {
  curl -fL \
    --retry 5 \
    --retry-delay 5 \
    --retry-all-errors \
    --retry-max-time 300 \
    "$@"
}

download_sdk() {
  local url="$1"
  local partial="$2"
  if curl_retry --continue-at - -o "$partial" "$url"; then
    return 0
  fi
  echo "Primary SDK download failed; retrying over HTTP/1.1" >&2
  curl_retry --http1.1 --continue-at - -o "$partial" "$url"
}

verify_sdk() {
  local host="$1"
  local archive="$2"
  local sums_url="${host}/${SDK_PATH}/sha256sums"
  local expected

  expected="$(curl_retry -sS "$sums_url" | awk -v name="$SDK_ARCHIVE" \
    '{ file = $2; sub(/^\*/, "", file); sub(/^\.\//, "", file); if (file == name) { print $1; exit } }')"
  [ -n "$expected" ] || {
    echo "SDK checksum entry not found: $sums_url" >&2
    return 1
  }

  printf '%s  %s\n' "$expected" "$archive" | sha256sum -c -
}

if [ ! -f "$SDK_ARCHIVE" ]; then
  downloaded=0
  SDK_SOURCE_HOST=""
  for host in "${SDK_HOSTS[@]}"; do
    SDK_URL="${host}/${SDK_PATH}/${SDK_ARCHIVE}"
    host_key="$(printf '%s' "$host" | tr -c '[:alnum:]' '_')"
    host_partial="${SDK_ARCHIVE}.${host_key}.part"
    echo "Downloading SDK: $SDK_URL"
    if download_sdk "$SDK_URL" "$host_partial" && verify_sdk "$host" "$host_partial"; then
      SDK_SOURCE_HOST="$host"
      mv "$host_partial" "$SDK_ARCHIVE"
      rm -f "${SDK_ARCHIVE}."*.part 2>/dev/null || true
      downloaded=1
      break
    fi
    echo "SDK download or checksum failed on $host; trying next official mirror" >&2
  done
  [ "$downloaded" = "1" ] || {
    echo "Unable to download and verify SDK from any official mirror" >&2
    exit 1
  }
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
