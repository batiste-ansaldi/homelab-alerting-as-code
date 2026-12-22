# shellcheck shell=bash
# Sourced with ".", never executed. The caller defines fail() and runs from the
# repository root.

# extract_rules: set rules to one "alertname<TAB>severity" line per rule, and
# rule_severity[alertname] to its severity. Only this layout is understood:
#   - alert: Name
#     labels: { severity: value }
# A rule written otherwise is an error, never silently skipped.
extract_rules() {
  local declared extracted name severity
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

  declare -gA rule_severity=()
  while IFS=$'\t' read -r name severity; do
    [[ -z ${rule_severity[$name]+set} ]] || fail "alert $name is defined twice in rules/"
    rule_severity[$name]=$severity
  done <<<"$rules"
}
