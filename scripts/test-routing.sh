#!/usr/bin/env bash
# Check that every alert of rules/ is routed to the receiver listed in tests/routing.tsv.
# Set AMTOOL to use a specific binary.
# Limit: amtool does not test inhibition, so inhibit_rules are not covered here.
set -euo pipefail

readonly CONFIG="alertmanager/alertmanager.example.yml"
readonly TABLE="tests/routing.tsv"
amtool=${AMTOOL:-amtool}
# A relative path must still resolve after the cd below.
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
load_versions AMTOOL_VERSION

version_output=$("$amtool" --version 2>&1) || fail "cannot run '$amtool --version': $version_output"
expected="amtool, version ${AMTOOL_VERSION//./\\.}([[:space:]]|$)"
[[ $version_output =~ $expected ]] ||
  fail "amtool $AMTOOL_VERSION required, got: ${version_output%%$'\n'*}"

# Print "alertname<TAB>severity" for each rule. Only this layout is understood:
#   - alert: Name
#     labels: { severity: value }
# A rule written otherwise is an error, never silently skipped.
rules=$(awk '
  function flush() {
    if (name == "") return
    if (severity == "") {
      print "error: no severity extracted for rule " name > "/dev/stderr"
      bad = 1
      exit 1
    }
    print name "\t" severity
    name = ""
  }
  FNR == 1 { flush() }
  /^[[:space:]]*-[[:space:]]+(alert|record):/ { flush() }
  /^[[:space:]]*-[[:space:]]+alert:/ {
    name = $0
    sub(/^[[:space:]]*-[[:space:]]+alert:[[:space:]]*/, "", name)
    sub(/[[:space:]]+$/, "", name)
    severity = ""
  }
  /^[[:space:]]*labels:[[:space:]]*[{].*severity:/ {
    severity = $0
    sub(/.*[{,][[:space:]]*severity:[[:space:]]*/, "", severity)
    sub(/[[:space:]]*[,}].*/, "", severity)
  }
  END { if (!bad) flush() }
' rules/*.yml) || fail "cannot extract the rules from rules/*.yml"
[[ -n $rules ]] || fail "no alerting rule found in rules/*.yml"

# Every alert must be seen by the extraction above, whatever its layout.
declared=$(cat rules/*.yml | grep -cE '(^|[{,-])[[:space:]]*alert[[:space:]]*:') || true
extracted=$(grep -c . <<<"$rules")
[[ $declared -eq $extracted ]] ||
  fail "rules/*.yml declares $declared alerts but $extracted were extracted"

declare -A rule_severity=()
while IFS=$'\t' read -r name severity; do
  [[ -z ${rule_severity[$name]+set} ]] || fail "alert $name is defined twice in rules/"
  rule_severity[$name]=$severity
done <<<"$rules"

# The table is split by awk: "read" with a tab IFS would merge the two tabs
# around an empty severity and shift the columns. \034 is not IFS whitespace.
[[ -f $TABLE ]] || fail "$TABLE not found"
rows=$(awk -F'\t' '
  NF != 3 || $1 == "" || $3 == "" {
    print "error: " FILENAME " line " NR ": expected alertname<TAB>severity<TAB>receiver" > "/dev/stderr"
    exit 1
  }
  { print NR "\034" $1 "\034" $2 "\034" $3 }
' "$TABLE") || fail "invalid table $TABLE"
[[ -n $rows ]] || fail "$TABLE is empty"

declare -A in_table=()
while IFS=$'\034' read -r line name severity receiver; do
  [[ -z ${in_table[$name]+set} ]] || fail "$TABLE line $line: duplicate alertname $name"
  in_table[$name]=1
  [[ $name == Edge* ]] && continue
  [[ -n ${rule_severity[$name]+set} ]] ||
    fail "$TABLE line $line: stale row, no rule named $name in rules/"
  [[ $severity == "${rule_severity[$name]}" ]] ||
    fail "$TABLE line $line: $name has severity '$severity', its rule says '${rule_severity[$name]}'"
done <<<"$rows"

for name in "${!rule_severity[@]}"; do
  [[ -n ${in_table[$name]+set} ]] || fail "alert $name of rules/ has no row in $TABLE"
done

count=0
while IFS=$'\034' read -r line name severity receiver; do
  labels=("alertname=$name")
  # No severity label at all: amtool warns about "severity=".
  [[ -z $severity ]] || labels+=("severity=$severity")
  if ! output=$("$amtool" config routes test --config.file="$CONFIG" \
    --verify.receivers="$receiver" "${labels[@]}" 2>&1); then
    fail "$TABLE line $line: ${labels[*]}: expected receiver '$receiver', amtool said:
$output"
  fi
  count=$((count + 1))
done <<<"$rows"

echo "routing: $count rows OK"
