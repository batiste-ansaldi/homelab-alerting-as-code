#!/usr/bin/env bash
# Check docs/ against the rules of rules/.
# - docs/thresholds.md: exactly one row per rule; "for" and "Severity" identical
#   to the rule; a "Threshold" other than "-" appears in the rule expression.
# - docs/label-contract.md, first table: each rule listed in "Read by" exists and
#   reads the label, either in its expression (outside quoted strings) or as
#   $labels.<name>. The words of an annotation do not count.
# Only these layouts are understood, anything else is an error: tables with one
# row per line and leading and trailing "|", and in the rules "for:" and "expr:"
# each on one line.
# Limits: a rule that reads a label without being listed is not detected. A "-"
# threshold is not checked against the expression, and a token is accepted
# wherever it stands in it. The "Series" table is not checked.
set -euo pipefail

script_dir=${BASH_SOURCE[0]%/*}
[[ $script_dir != "${BASH_SOURCE[0]}" ]] || script_dir=.
script_dir=$(CDPATH= cd "$script_dir" && pwd)
cd "$script_dir/.."

fail() {
  echo "error: $*" >&2
  exit 1
}

lib=$script_dir/lib-rules.sh
[[ -f $lib ]] || fail "$lib not found"
. "$lib"
extract_rules

# One "name<US>for<US>expr<US>labels" line per rule. Quoted strings are removed
# from expr, so that a label value is not taken for a label name or a threshold.
facts=$(awk '
  function error(message) {
    print "error: " file ": rule " name ": " message > "/dev/stderr"
    bad = 1
    exit 1
  }
  function flush() {
    if (name == "") return
    if (duration == "") error("no \"for:\" line understood")
    if (expr == "") error("no one-line \"expr:\" understood")
    print name "\034" duration "\034" expr "\034" labels
    name = ""
  }
  FNR == 1 { flush() }
  /^[[:space:]]*#/ { next }
  /^[[:space:]]*-[[:space:]]+(alert|record):/ { flush() }
  /^[[:space:]]*-[[:space:]]+alert:/ {
    file = FILENAME
    name = $0
    sub(/^[[:space:]]*-[[:space:]]+alert:[[:space:]]*/, "", name)
    sub(/[[:space:]]+$/, "", name)
    duration = expr = ""
    labels = " "
    next
  }
  name == "" { next }
  /^[[:space:]]*for:[[:space:]]*[0-9a-z]+[[:space:]]*$/ { duration = $2 }
  /^[[:space:]]*expr:/ {
    expr = $0
    sub(/^[[:space:]]*expr:[[:space:]]*/, "", expr)
    if (expr ~ /^[|>]/) expr = ""
    gsub(/"[^"]*"/, "\"\"", expr)
    rest = expr
    while (match(rest, /[A-Za-z_][A-Za-z0-9_]*/)) {
      labels = labels substr(rest, RSTART, RLENGTH) " "
      rest = substr(rest, RSTART + RLENGTH)
    }
  }
  {
    rest = $0
    while (match(rest, /[$]labels[.][A-Za-z_][A-Za-z0-9_]*/)) {
      labels = labels substr(rest, RSTART + 8, RLENGTH - 8) " "
      rest = substr(rest, RSTART + RLENGTH)
    }
  }
  END { if (!bad) flush() }
' rules/*.yml) || fail "cannot read the rules from rules/*.yml"

declare -A rule_for=() rule_expr=() rule_labels=()
while IFS=$'\034' read -r name duration expr labels; do
  rule_for[$name]=$duration
  rule_expr[$name]=$expr
  rule_labels[$name]=$labels
done <<<"$facts"
[[ ${#rule_for[@]} -eq ${#rule_severity[@]} ]] ||
  fail "rules/*.yml: ${#rule_severity[@]} alerts but ${#rule_for[@]} read by check-docs.sh"

# table_rows <file> <header>: print "line<US>cell<US>cell..." for each row of the
# first table of the file, which must have that header.
table_rows() {
  [[ -f $1 ]] || fail "$1 not found"
  awk -v header="$2" '
    function error(message) {
      print "error: " FILENAME " line " NR ": " message > "/dev/stderr"
      bad = 1
      exit 1
    }
    BEGIN { columns = split(header, unused, "|") - 2 }
    /^[[:space:]]+[|]/ { error("indented table line") }
    /^[|]/ {
      position++
      if (position == 1) {
        tables++
        if (tables == 1 && $0 != header) error("expected the table header: " header)
      } else if (position == 2) {
        if ($0 !~ /^([|]---)+[|]$/) error("expected the table separator")
      }
      if (tables != 1) next
      line = $0
      if (line !~ /[|]$/ || split(line, cell, "|") - 2 != columns)
        error("expected " columns " columns between \"|\"")
      if (position <= 2) next
      out = NR
      for (i = 2; i <= columns + 1; i++) {
        value = cell[i]
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
        if (value == "") error("empty cell")
        out = out "\034" value
      }
      print out
      rows++
      next
    }
    {
      if (position == 1) error("expected the table separator")
      if (position && $0 != "") error("expected an empty line after the table")
      position = 0
    }
    END {
      if (!bad && !rows) {
        print "error: " FILENAME ": no row in a table with the header: " header > "/dev/stderr"
        exit 1
      }
    }
  ' "$1"
}

errors=0
report() {
  echo "error: $*" >&2
  errors=$((errors + 1))
}

doc=docs/thresholds.md
rows=$(table_rows "$doc" '| Rule | for | Severity | Threshold | Why |') || fail "cannot read $doc"
declare -A documented=()
while IFS=$'\034' read -r line name duration severity threshold _; do
  if [[ -z ${rule_severity[$name]+set} ]]; then
    report "$doc line $line: no rule named $name in rules/"
    continue
  fi
  [[ -z ${documented[$name]+set} ]] ||
    report "$doc line $line: duplicate row for $name, first one line ${documented[$name]}"
  documented[$name]=$line
  [[ $duration == "${rule_for[$name]}" ]] ||
    report "$doc line $line: $name: for is '$duration', expected '${rule_for[$name]}'"
  [[ $severity == "${rule_severity[$name]}" ]] ||
    report "$doc line $line: $name: severity is '$severity', expected '${rule_severity[$name]}'"
  if [[ $threshold != - ]]; then
    # The token must be a whole number of the expression: 0.8 is not in 0.85.
    if [[ ! $threshold =~ ^[0-9]+([.][0-9]+)?$ ]] ||
      [[ ! " ${rule_expr[$name]} " =~ [^A-Za-z0-9_.]"${threshold}"[^A-Za-z0-9_.] ]]; then
      report "$doc line $line: $name: threshold '$threshold' is not in its expression: ${rule_expr[$name]}"
    fi
  fi
done <<<"$rows"

# In the order of the rules.
while IFS=$'\t' read -r name severity; do
  [[ -n ${documented[$name]+set} ]] ||
    report "$doc: no row for rule $name, expected for '${rule_for[$name]}' and severity '$severity'"
done <<<"$rules"

doc=docs/label-contract.md
rows=$(table_rows "$doc" '| Label | Meaning | Read by |') || fail "cannot read $doc"
declare -A listed=()
while IFS=$'\034' read -r line label _ readers; do
  if [[ ! $label =~ ^\`([A-Za-z_][A-Za-z0-9_]*)\`$ ]]; then
    report "$doc line $line: expected a label name between backquotes, got: $label"
    continue
  fi
  label=${BASH_REMATCH[1]}
  [[ -z ${listed[$label]+set} ]] || report "$doc line $line: duplicate row for label $label"
  listed[$label]=1
  if [[ ! $readers =~ ^[A-Za-z0-9_]+(,\ [A-Za-z0-9_]+)*$ ]]; then
    report "$doc line $line: expected rule names separated by \", \", got: $readers"
    continue
  fi
  for name in ${readers//,/ }; do
    if [[ -z ${rule_severity[$name]+set} ]]; then
      report "$doc line $line: label $label: no rule named $name in rules/"
    elif [[ ${rule_labels[$name]} != *" $label "* ]]; then
      report "$doc line $line: rule $name does not read the label $label"
    fi
  done
done <<<"$rows"

[[ $errors -eq 0 ]] || fail "docs: $errors differences with rules/"
echo "docs: ${#documented[@]} rules and ${#listed[@]} labels OK"
