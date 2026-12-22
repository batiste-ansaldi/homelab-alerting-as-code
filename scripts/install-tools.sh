#!/usr/bin/env bash
# Install promtool and amtool, at the versions of scripts/versions.env, into an existing
# directory (linux-amd64). Set URL_BASE to download from another HTTPS server.
# Usage: scripts/install-tools.sh <destination_directory>
set -euo pipefail

fail() {
  echo "error: $*" >&2
  exit 1
}

[[ $# -eq 1 && -n $1 ]] || fail "usage: $0 <destination_directory>"
[[ -d $1 ]] || fail "destination directory not found: $1"
# A relative path must still resolve after the cd below.
destination=$1
[[ $destination == /* ]] || destination=$PWD/$destination
url_base=${URL_BASE:-https://github.com}

script_dir=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$script_dir/.."

lib=$script_dir/lib-versions.sh
[[ -f $lib ]] || fail "$lib not found"
. "$lib"
load_versions PROMTOOL_VERSION PROMTOOL_ARCHIVE_SHA256 AMTOOL_VERSION AMTOOL_ARCHIVE_SHA256

work=$(mktemp -d)
staged=()
trap 'rm -rf "$work" "${staged[@]}"' EXIT

# download <project> <version>
download() {
  local archive=$1-$2.linux-amd64.tar.gz
  local url=$url_base/prometheus/$1/releases/download/v$2/$archive
  curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
    --connect-timeout 30 --silent --show-error --output "$work/$archive" "$url" || fail "download failed: $url"
}

# verify <project> <version> <sha256>
verify() {
  local archive=$1-$2.linux-amd64.tar.gz
  echo "$3  $work/$archive" | sha256sum -c --quiet - ||
    fail "SHA-256 mismatch for $archive, nothing installed"
}

# extract <project> <version> <binary>
extract() {
  local directory=$1-$2.linux-amd64
  tar -xzf "$work/$directory.tar.gz" -C "$work" --strip-components=1 "$directory/$3" ||
    fail "cannot extract $3 from $directory.tar.gz"
  chmod 0755 "$work/$3"
}

download prometheus "$PROMTOOL_VERSION"
download alertmanager "$AMTOOL_VERSION"
# Both archives are verified before anything is extracted.
verify prometheus "$PROMTOOL_VERSION" "$PROMTOOL_ARCHIVE_SHA256"
verify alertmanager "$AMTOOL_VERSION" "$AMTOOL_ARCHIVE_SHA256"
extract prometheus "$PROMTOOL_VERSION" promtool
extract alertmanager "$AMTOOL_VERSION" amtool
require_version promtool "$work/promtool" "$PROMTOOL_VERSION"
require_version amtool "$work/amtool" "$AMTOOL_VERSION"

# Copy both next to their final name, then rename: never a truncated binary.
for binary in promtool amtool; do
  staged+=("$(mktemp "$destination/.$binary.XXXXXX")") || fail "cannot write to $destination"
  install -m 0755 "$work/$binary" "${staged[-1]}" || fail "cannot write to $destination"
done
mv -T "${staged[0]}" "$destination/promtool"
mv -T "${staged[1]}" "$destination/amtool"
echo "installed promtool $PROMTOOL_VERSION and amtool $AMTOOL_VERSION in $destination"
