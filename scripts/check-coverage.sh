#!/usr/bin/env bash
# Check that every alert of rules/ has, in tests/*.test.yml, at least one case
# expecting an alert and at least one case expecting none (exp_alerts: []).
# Only these layouts of a case are understood, anything else is an error:
#   - { alertname: Name, eval_time: T, exp_alerts: [] }      (or *anchor)
#   - alertname: Name
#     eval_time: T
#     exp_alerts:                                            (or &anchor)
#       - exp_labels: ...
# Limit: this reads the text of the tests. It does not judge whether an empty
# case is a meaningful one.
set -euo pipefail

script_dir=$(CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$script_dir/.."

fail() {
  echo "error: $*" >&2
  exit 1
}

lib=$script_dir/lib-rules.sh
[[ -f $lib ]] || fail "$lib not found"
. "$lib"
extract_rules

# Print "alertname<TAB>firing|empty" for each case of the tests.
cases=$(awk '
  function error(message) {
    print "error: " file " line " line ": " message > "/dev/stderr"
    bad = 1
    exit 1
  }
  function unfinished() {
    if (stage != "") error("incomplete or unknown layout for the case of " name)
  }
  FNR == 1 {
    unfinished()
    split("", filled)
  }
  { file = FILENAME; line = FNR }
  /^[[:space:]]*(#|$)/ { next }
  { match($0, /^ */); indent = RLENGTH }
  stage == "eval_time" {
    if (indent != key || $0 !~ /^ *eval_time: [0-9hms]+$/) unfinished()
    stage = "exp_alerts"
    next
  }
  stage == "exp_alerts" {
    if (indent != key || $0 !~ /^ *exp_alerts:( &[A-Za-z0-9_]+)?$/) unfinished()
    anchor = $2
    sub(/^&/, "", anchor)
    stage = "item"
    next
  }
  stage == "item" {
    if (indent <= key || $0 !~ /^ *- exp_labels:/) unfinished()
    print name "\tfiring"
    if (anchor != "") filled[anchor] = 1
    stage = ""
    next
  }
  /^ *- [{] alertname: [A-Za-z0-9_]+, eval_time: [0-9hms]+, exp_alerts: (\[\]|[*][A-Za-z0-9_]+) [}]$/ {
    name = $4
    sub(/,$/, "", name)
    value = $(NF - 1)
    if (value == "[]") {
      print name "\tempty"
    } else {
      if (!(substr(value, 2) in filled)) error("alias " value " has no non-empty anchor above")
      print name "\tfiring"
    }
    next
  }
  /^ *- alertname: [A-Za-z0-9_]+$/ {
    name = $3
    key = indent + 2
    stage = "eval_time"
  }
  END { if (!bad) unfinished() }
' tests/*.test.yml) || fail "cannot extract the cases from tests/*.test.yml"
[[ -n $cases ]] || fail "no test case found in tests/*.test.yml"

# Every case must be seen by the extraction above, whatever its layout.
extracted=$(grep -c . <<<"$cases")
for key in alertname exp_alerts; do
  declared=$(cat tests/*.test.yml | grep -v '^[[:space:]]*#' |
    grep -oE "$key[\"']?[[:space:]]*:" | grep -c .) || true
  [[ $declared -eq $extracted ]] ||
    fail "tests/*.test.yml declares $declared $key but $extracted cases were extracted"
done

declare -A firing=() empty=()
while IFS=$'\t' read -r name kind; do
  [[ -n ${rule_severity[$name]+set} ]] || fail "test alertname $name has no rule in rules/"
  if [[ $kind == firing ]]; then firing[$name]=1; else empty[$name]=1; fi
done <<<"$cases"

# In the order of the rules.
missing=
count=0
while IFS=$'\t' read -r name _; do
  [[ -n ${firing[$name]+set} ]] || missing+=$'\n'"  $name: no firing case"
  [[ -n ${empty[$name]+set} ]] || missing+=$'\n'"  $name: no empty case"
  count=$((count + 1))
done <<<"$rules"
[[ -z $missing ]] || fail "coverage: rules missing tests:$missing"

echo "coverage: $count rules OK"
