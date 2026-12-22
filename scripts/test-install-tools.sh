#!/usr/bin/env bash
# Offline tests of install-tools.sh: fake archives, throwaway HTTPS and HTTP servers.
set -euo pipefail

scripts=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
server=
trap '[[ -z $server ]] || kill "$server"; rm -rf "$work"' EXIT
mkdir "$work/repo" "$work/bin" "$work/www"
cp -r "$scripts" "$work/repo/scripts"
env_file=$work/repo/scripts/versions.env
. "$env_file"

# archive <project> <version> <binary> <printed version> <sha256 key>
archive() {
  local directory=$1-$2.linux-amd64 path
  path=$work/www/good/prometheus/$1/releases/download/v$2
  mkdir -p "$work/$directory" "$path"
  printf '#!/bin/sh\necho "%s, version %s (fake)"\n' "$3" "$4" >"$work/$directory/$3"
  chmod +x "$work/$directory/$3"
  tar -czf "$path/$directory.tar.gz" -C "$work" "$directory"
  sed -i "s/^$5=.*/$5=$(sha256sum "$path/$directory.tar.gz" | cut -d' ' -f1)/" "$env_file"
}
archive prometheus "$PROMTOOL_VERSION" promtool "$PROMTOOL_VERSION" PROMTOOL_ARCHIVE_SHA256
archive alertmanager "$AMTOOL_VERSION" amtool "$AMTOOL_VERSION" AMTOOL_ARCHIVE_SHA256
cp "$env_file" "$work/good.env"
cp -r "$work/www/good" "$work/www/corrupt"
find "$work/www/corrupt" -name 'alertmanager-*' -exec sh -c 'echo junk >>"$1"' _ {} \;

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=127.0.0.1 \
  -addext subjectAltName=IP:127.0.0.1 -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
python3 -I "$work/repo/scripts/test-install-server.py" "$work" >"$work/ports" 2>"$work/server.log" &
server=$!
for _ in {1..50}; do [[ -s $work/ports ]] && break; sleep 0.1; done
read -r https_port <"$work/ports"
base=https://127.0.0.1:$https_port
export CURL_CA_BUNDLE=$work/cert.pem no_proxy=127.0.0.1

# A tar that records its calls: nothing may be extracted before the checksums pass.
printf '#!/bin/sh\ntouch "%s/tar-called"\nexec %s "$@"\n' "$work" "$(command -v tar)" >"$work/bin/tar"
chmod +x "$work/bin/tar"

failures=0
# check <name> <expected rc: 0|fail> <expected output> <URL_BASE> [arguments...]
check() {
  local name=$1 want=$2 message=$3 url=$4 rc=0 output left
  shift 4
  rm -rf "$work/dest" "$work/tar-called" && mkdir "$work/dest"
  output=$(cd "$work" && PATH=$work/bin:$PATH URL_BASE=$url repo/scripts/install-tools.sh "$@" 2>&1) || rc=fail
  left=$(ls -A "$work/dest" | tr '\n' ' ')
  if [[ $rc == "$want" && $output == *"$message"* ]] &&
    [[ $want == 0 && $left == "amtool promtool " || $want == fail && -z $left ]]; then
    echo "ok: $name"
  else
    echo "FAIL: $name (rc=$rc, left: $left)"$'\n'"$output"
    failures=$((failures + 1))
  fi
}
check success 0 "installed promtool" "$base/good" dest
check "missing argument" fail "usage:" "$base/good"
check "missing directory" fail "destination directory not found" "$base/good" nowhere
check "corrupted archive" fail "SHA-256 mismatch" "$base/corrupt" dest
[[ ! -e $work/tar-called ]] || { echo "FAIL: extraction before verification"; failures=$((failures + 1)); }
sed -i 's/^AMTOOL_ARCHIVE_SHA256=.*/AMTOOL_ARCHIVE_SHA256='"$(printf '0%.0s' {1..64})/" "$env_file"
check "wrong checksum" fail "SHA-256 mismatch" "$base/good" dest
[[ ! -e $work/tar-called ]] || { echo "FAIL: extraction before verification"; failures=$((failures + 1)); }
cp "$work/good.env" "$env_file"
check "redirect to http" fail 'Protocol "http"' "$base/redirect" dest
# Trailing dot: no DNS search domain can make the name resolve.
check "unreachable URL_BASE" fail "download failed" https://unreachable.invalid. dest
archive alertmanager "$AMTOOL_VERSION" amtool 9.9.9 AMTOOL_ARCHIVE_SHA256
check "wrong version" fail "amtool $AMTOOL_VERSION required" "$base/good" dest
exit $((failures > 0))
