# shellcheck shell=bash
# Sourced with ".", never executed. The caller defines fail() and runs from the
# repository root.

# load_versions <KEY>...: set the variables of versions.env and require each <KEY>.
# versions.env is data: every line is checked before "." reads it.
load_versions() {
  local LC_ALL=C file="scripts/versions.env" line number=0 key format
  local -a known=(PROMTOOL_VERSION PROMTOOL_ARCHIVE_SHA256 AMTOOL_VERSION AMTOOL_ARCHIVE_SHA256)
  [[ -f $file ]] || fail "$file not found"
  while IFS= read -r line || [[ -n $line ]]; do
    number=$((number + 1))
    [[ -z $line || $line == '#'* ]] && continue
    [[ $line =~ ^[A-Z0-9_]+=[A-Za-z0-9._-]+$ ]] ||
      fail "$file line $number: expected KEY=value, got: $line"
    key=${line%%=*}
    [[ " ${known[*]} " == *" $key "* ]] || fail "$file line $number: unknown key: $key"
  done <"$file"
  # A variable of the environment must not stand in for a missing key.
  unset "${known[@]}"
  . "./$file"
  for key in "$@"; do
    [[ -n ${!key-} ]] || fail "$key missing from $file"
    format='^[0-9]+\.[0-9]+\.[0-9]+$'
    [[ $key != *_SHA256 ]] || format='^[0-9a-f]{64}$'
    [[ ${!key} =~ $format ]] || fail "$key in $file has an invalid format: ${!key}"
  done
}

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
