#!/usr/bin/env bash
# Run all checks. Set PROMTOOL to use a specific promtool binary.
set -euo pipefail

readonly PROMTOOL_VERSION="3.16.0"
promtool=${PROMTOOL:-promtool}
# A relative path must still resolve after the cd below.
if [[ $promtool == */* && $promtool != /* ]]; then
  promtool=$PWD/$promtool
fi

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if ! version_output=$("$promtool" --version 2>&1); then
  echo "error: cannot run '$promtool --version': $version_output" >&2
  exit 1
fi
expected="promtool, version ${PROMTOOL_VERSION//./\\.}([[:space:]]|$)"
if [[ ! $version_output =~ $expected ]]; then
  echo "error: promtool $PROMTOOL_VERSION required, got: ${version_output%%$'\n'*}" >&2
  exit 1
fi

"$promtool" check rules rules/*.yml
"$promtool" test rules tests/*.test.yml
