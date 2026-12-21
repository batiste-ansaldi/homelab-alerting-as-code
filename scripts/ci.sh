#!/usr/bin/env bash
# Run all checks, routing table included. Set PROMTOOL or AMTOOL to use a specific binary.
set -euo pipefail

promtool=${PROMTOOL:-promtool}
amtool=${AMTOOL:-amtool}
# A relative path must still resolve after the cd below.
if [[ $promtool == */* && $promtool != /* ]]; then
  promtool=$PWD/$promtool
fi
if [[ $amtool == */* && $amtool != /* ]]; then
  amtool=$PWD/$amtool
fi

script_dir=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$script_dir/.."

fail() {
  echo "error: $*" >&2
  exit 1
}

lib=$script_dir/lib-versions.sh
[[ -f $lib ]] || fail "$lib not found"
. "$lib"
load_versions PROMTOOL_VERSION PROMTOOL_ARCHIVE_SHA256 AMTOOL_VERSION AMTOOL_ARCHIVE_SHA256

# require_version <name> <binary> <version>
require_version() {
  local name=$1 binary=$2 version=$3 version_output expected
  if ! version_output=$("$binary" --version 2>&1); then
    echo "error: cannot run '$binary --version': $version_output" >&2
    exit 1
  fi
  expected="$name, version ${version//./\\.}([[:space:]]|$)"
  if [[ ! $version_output =~ $expected ]]; then
    echo "error: $name $version required, got: ${version_output%%$'\n'*}" >&2
    exit 1
  fi
}

require_version promtool "$promtool" "$PROMTOOL_VERSION"
require_version amtool "$amtool" "$AMTOOL_VERSION"

"$promtool" check rules rules/*.yml
"$promtool" test rules tests/*.test.yml
"$amtool" check-config alertmanager/alertmanager.example.yml
AMTOOL="$amtool" scripts/test-routing.sh
