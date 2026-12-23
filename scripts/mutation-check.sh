#!/usr/bin/env bash
# Mutation check of the promtool unit tests, of the Alertmanager routing tests, of
# the coverage check and of the documentation check.
#
# These are targeted mutations, written by hand for these rules and this routing
# example. This is not a mutation testing framework. It needs python3 (standard
# library only) and relies on the layout of the rule file: each rule starts with
# "- alert: " indented by six spaces.
#
# Each mutant is applied to a temporary copy; the repository is never modified.
# Exit status: 0 if every mutant is killed and every equivalent mutant survives,
# 1 otherwise, 2 if scripts/ci.sh fails without any mutation.
#
# Usage: scripts/mutation-check.sh
# Set PROMTOOL or AMTOOL to use a specific binary.
set -euo pipefail

promtool=${PROMTOOL:-promtool}
amtool=${AMTOOL:-amtool}
# test-routing.sh changes directory: a relative path must still resolve there.
if [[ $promtool == */* && $promtool != /* ]]; then
  promtool=$PWD/$promtool
fi
if [[ $amtool == */* && $amtool != /* ]]; then
  amtool=$PWD/$amtool
fi

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -r "$repo/rules" "$repo/tests" "$repo/scripts" "$repo/alertmanager" "$repo/docs" "$work/"
rules=$work/rules/homelab.yml
config=$work/alertmanager/alertmanager.example.yml
table=$work/tests/routing.tsv
tests=("$work"/tests/*.test.yml)
cp "$rules" "$work/pristine.yml"
cp "$config" "$work/pristine.alertmanager.yml"
cp "$table" "$work/pristine.tsv"

routing_tests() { AMTOOL="$amtool" "$work/scripts/test-routing.sh"; }

# baseline <message>: all checks of scripts/ci.sh, tool versions included, must
# pass on the unmodified copy.
baseline() {
  local out
  if ! out=$(PROMTOOL="$promtool" AMTOOL="$amtool" "$work/scripts/ci.sh" 2>&1); then
    printf '%s\n%s\n' "$1" "$out" >&2
    exit 2
  fi
}
baseline "scripts/ci.sh fails without any mutation: stopping."

run=0 killed=0 errors=0 equivalent=0 unexpected=0

# mutate <alert> <old text> <new text> [occurrences]: replace inside that alert's block only.
mutate() {
  local alert=$1 old=$2 new=$3 count=${4:-1} out
  run=$((run + 1))
  if ! python3 -I - "$rules" "$alert" "$old" "$new" "$count" <<'PY'
import re, sys
path, alert, old, new, count = sys.argv[1:]
parts = re.split(r'(?m)^(?=      - alert: )', open(path).read())
hits = [i for i, p in enumerate(parts) if p.startswith(f'      - alert: {alert}\n')]
if len(hits) != 1 or parts[hits[0]].count(old) != int(count):
    sys.exit(f'mutation not applicable: {alert}: {old!r}')
parts[hits[0]] = parts[hits[0]].replace(old, new)
open(path, 'w').write(''.join(parts))
PY
  then
    errors=$((errors + 1))
  elif ! "$promtool" check rules "$rules" >/dev/null 2>&1; then
    echo "ERROR      $alert: invalid mutated rule ($old -> $new)"
    errors=$((errors + 1))
  elif out=$("$promtool" test rules "${tests[@]}" 2>&1); then
    echo "SURVIVED   $alert: $old -> ${new:-<removed>}"
  elif grep -q "alertname: $alert," <<<"$out"; then
    echo "killed     $alert: $old -> ${new:-<removed>}"
    killed=$((killed + 1))
  else
    echo "ERROR      $alert: failure unrelated to the rule"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  fi
  cp "$work/pristine.yml" "$rules"
}

# ---- rule mutants: probes. `for` is shifted by one 15s step.
# `for` longer (caught by the "at" check) and shorter (caught by the "before" check)
for spec in CoreServiceDown:2m:1m45s:2m15s ServiceDown:3m:2m45s:3m15s HostUnreachable:3m:2m45s:3m15s \
  TcpServiceDown:3m:2m45s:3m15s ExporterDown:5m:4m45s:5m15s; do
  IFS=: read -r alert d shorter longer <<<"$spec"
  mutate "$alert" "for: $d" "for: $longer"
  mutate "$alert" "for: $d" "for: $shorter"
done

# selectors removed
mutate CoreServiceDown '{role="core"}' ''
mutate ServiceDown '{via="proxy"}' ''
mutate HostUnreachable '{job="blackbox_icmp"}' ''
mutate TcpServiceDown ', role!="core"' ''

# ---- rule mutants: guests, storage and backups
for spec in GuestDown:5m:4m45s:5m15s StorageAlmostFull:15m:14m45s:15m15s LxcDiskAlmostFull:15m:14m45s:15m15s \
  GuestNotBackedUp:1h:59m45s:1h0m15s; do
  IFS=: read -r alert d shorter longer <<<"$spec"
  mutate "$alert" "for: $d" "for: $longer"
  mutate "$alert" "for: $d" "for: $shorter"
done

# selectors removed (disk ratios: both sides of the division at once)
mutate GuestDown 'id=~"(lxc|qemu)/.*", ' ''
mutate GuestDown ', id!="lxc/999"' ''
mutate StorageAlmostFull '{id=~"storage/.*"}' '' 2
mutate LxcDiskAlmostFull '{id=~"lxc/.*"}' '' 2
mutate GuestNotBackedUp '{id!="lxc/999"}' ''

for alert in GuestDown StorageAlmostFull LxcDiskAlmostFull GuestNotBackedUp; do
  mutate "$alert" 'severity: warning' 'severity: critical'
done

for alert in StorageAlmostFull LxcDiskAlmostFull; do
  mutate "$alert" '> 0.85' '>= 0.85'
  mutate "$alert" '> 0.85' '> 0.84'
  mutate "$alert" '> 0.85' '> 0.86'
done

mutate GuestDown ' and on(id, instance) (pve_onboot_status == 1)' ''
mutate GuestDown '== 0)' '== 1)'
mutate GuestDown 'pve_onboot_status == 1' 'pve_onboot_status == 0'
mutate GuestNotBackedUp '== 1' '== 0'

# Equivalent mutants: a selector removed on one side of a division changes nothing,
# because series without a match on the other side are dropped. Excluded from the score;
# they are expected to survive.
# equivalent <alert> <label> <python regex> <replacement>
equivalent() {
  local alert=$1 label=$2
  equivalent=$((equivalent + 1))
  if python3 -I - "$rules" "$alert" "$3" "$4" <<'PY' && "$promtool" check rules "$rules" >/dev/null 2>&1 && "$promtool" test rules "${tests[@]}" >/dev/null 2>&1
import re, sys
path, alert, pattern, repl = sys.argv[1:]
parts = re.split(r'(?m)^(?=      - alert: )', open(path).read())
i, = [i for i, p in enumerate(parts) if p.startswith(f'      - alert: {alert}\n')]
parts[i], n = re.subn(pattern, repl, parts[i])
if n != 1:
    sys.exit(f'mutation not applicable: {alert}: {pattern!r}')
open(path, 'w').write(''.join(parts))
PY
  then
    echo "equivalent $alert: $label (survives, as expected)"
  else
    echo "UNEXPECTED $alert: $label"
    unexpected=$((unexpected + 1))
  fi
  cp "$work/pristine.yml" "$rules"
}

for spec in StorageAlmostFull:storage LxcDiskAlmostFull:lxc; do
  alert=${spec%:*} kind=${spec#*:}
  equivalent "$alert" "selector removed from the numerator" "(pve_disk_usage_bytes)\{id=~\"$kind/\.\*\"\}" '\1'
  equivalent "$alert" "selector removed from the denominator" "(pve_disk_size_bytes)\{id=~\"$kind/\.\*\"\}" '\1'
done

# ---- rule mutants: hosts, certificates and switch
for spec in HostDiskAlmostFull:15m:14m45s:15m15s HostMemoryHigh:15m:14m45s:15m15s \
  CertExpiringSoon:1h:59m45s:1h0m15s SwitchUplinkPortDown:2m:1m45s:2m15s; do
  IFS=: read -r alert d shorter longer <<<"$spec"
  mutate "$alert" "for: $d" "for: $longer"
  mutate "$alert" "for: $d" "for: $shorter"
done

fs='tmpfs|ramfs|overlay|squashfs'
for spec in 'tmpfs:ramfs|overlay|squashfs' 'ramfs:tmpfs|overlay|squashfs' \
  'overlay:tmpfs|ramfs|squashfs' 'squashfs:tmpfs|ramfs|overlay'; do
  type=${spec%%:*} rest=${spec#*:}
  mutate HostDiskAlmostFull "$fs" "$rest" 2
  for side in avail size; do
    equivalent HostDiskAlmostFull "$type removed from the $side side only" \
      "(node_filesystem_${side}_bytes\{fstype!~\")[^\"]*" "\\g<1>$rest"
  done
done
mutate SwitchUplinkPortDown 'job="snmp_switch", ' ''
mutate SwitchUplinkPortDown ', ifName=~"Gi1/0/[1-4]"' ''

for alert in HostDiskAlmostFull HostMemoryHigh CertExpiringSoon; do
  mutate "$alert" 'severity: warning' 'severity: critical'
done
mutate SwitchUplinkPortDown 'severity: critical' 'severity: warning'

for spec in HostDiskAlmostFull:0.85:0.84:0.86 HostMemoryHigh:0.90:0.89:0.91; do
  IFS=: read -r alert at low high <<<"$spec"
  mutate "$alert" "> $at" ">= $at"
  mutate "$alert" "> $at" "> $low"
  mutate "$alert" "> $at" "> $high"
done
mutate HostDiskAlmostFull '(1 - ' '('
mutate HostMemoryHigh '(1 - ' '('

mutate CertExpiringSoon '< 21' '<= 21'
mutate CertExpiringSoon '< 21' '< 20'
mutate CertExpiringSoon '< 21' '< 22'
mutate CertExpiringSoon '/ 86400' '/ 3600'

mutate SwitchUplinkPortDown '!= 1' '== 1'
mutate SwitchUplinkPortDown '[1-4]' '[1-5]'
mutate SwitchUplinkPortDown '[1-4]' '[2-4]'

# ---- routing mutants

# edit <file> <old> <new> [<old> <new>...]: each old text must occur exactly once.
edit() {
  python3 -I - "$@" <<'PY'
import sys
path, *pairs = sys.argv[1:]
text = open(path).read()
for old, new in zip(pairs[::2], pairs[1::2]):
    if text.count(old) != 1:
        sys.exit(f'mutation not applicable: {path}: {old!r}')
    text = text.replace(old, new)
open(path, 'w').write(text)
PY
}

restore_routing() {
  cp "$work/pristine.alertmanager.yml" "$config"
  cp "$work/pristine.tsv" "$table"
}

# route_mutant <label> <expected message> <file> <old> <new> [<old> <new>...]
# Killed only if test-routing.sh fails with the expected message.
route_mutant() {
  local label=$1 expected=$2 out
  shift 2
  run=$((run + 1))
  if ! edit "$@"; then
    errors=$((errors + 1))
  elif ! "$amtool" check-config "$config" >/dev/null 2>&1; then
    echo "ERROR      routing: invalid mutated configuration ($label)"
    errors=$((errors + 1))
  elif out=$(routing_tests 2>&1); then
    echo "SURVIVED   routing: $label"
  elif grep -qF -- "$expected" <<<"$out"; then
    echo "killed     routing: $label"
    killed=$((killed + 1))
  else
    echo "ERROR      routing: $label: expected message not found: $expected"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  fi
  restore_routing
}

# misrouted <alert> <severity> <receiver>: message of test-routing.sh for that row.
misrouted() {
  local line
  line=$(awk -F'\t' -v name="$1" '$1 == name { print NR }' "$work/pristine.tsv")
  echo "line $line: alertname=$1 severity=$2: expected receiver '$3', amtool said:"
}

# Added routes go first: after the critical route, a critical alert would never reach them.
add_route() {
  printf '  routes:\n    - matchers:\n        - %s\n      receiver: %s\n' "$1" "$2"
}

route_mutant "receivers swapped" "$(misrouted CoreServiceDown critical oncall)" "$config" \
  $'\n  receiver: digest\n' $'\n  receiver: oncall\n' \
  $'\n      receiver: oncall\n' $'\n      receiver: digest\n'
route_mutant "critical sub-route removed" "$(misrouted CoreServiceDown critical oncall)" "$config" \
  $'  routes:\n    - matchers:\n        - severity="critical"\n      receiver: oncall\n' ''
route_mutant 'matcher severity="critical" replaced by severity="warning"' \
  "$(misrouted CoreServiceDown critical oncall)" "$config" \
  'severity="critical"' 'severity="warning"'
route_mutant "matcher made case-insensitive" "$(misrouted EdgeCapitalCritical Critical digest)" "$config" \
  'severity="critical"' 'severity=~"(?i)critical"'
# These two leave the first rows correct: they must die further down the table.
route_mutant 'route added: severity="warning" to oncall' \
  "$(misrouted TcpServiceDown warning digest)" "$config" \
  $'  routes:\n' "$(add_route 'severity="warning"' oncall)"$'\n'
route_mutant 'route added: alertname="SwitchUplinkPortDown" to digest' \
  "$(misrouted SwitchUplinkPortDown critical oncall)" "$config" \
  $'  routes:\n' "$(add_route 'alertname="SwitchUplinkPortDown"' digest)"$'\n'

route_mutant "table: ServiceDown row removed" \
  "alert ServiceDown of rules/ has no row in tests/routing.tsv" "$table" \
  $'\nServiceDown\tcritical\toncall\n' $'\n'
route_mutant "table: GuestDown severity changed" \
  "GuestDown has severity 'critical', its rule says 'warning'" "$table" \
  $'\nGuestDown\twarning\t' $'\nGuestDown\tcritical\t'

# Equivalent mutant: amtool does not evaluate inhibition, so test-routing.sh cannot see it.
equivalent=$((equivalent + 1))
if python3 -I - "$config" <<'PY' && "$amtool" check-config "$config" >/dev/null 2>&1 && routing_tests >/dev/null 2>&1
import re, sys
path = sys.argv[1]
text, n = re.subn(r'(?ms)^inhibit_rules:\n(?:[ \t-][^\n]*(?:\n|\Z))+', '', open(path).read())
if n != 1:
    sys.exit('mutation not applicable: inhibit_rules')
open(path, 'w').write(text)
PY
then
  echo "equivalent routing: inhibit_rules removed (survives, as expected)"
else
  echo "UNEXPECTED routing: inhibit_rules removed"
  unexpected=$((unexpected + 1))
fi
restore_routing

# ---- coverage mutants

probes=$work/tests/probes.test.yml
cp "$probes" "$work/pristine.probes.yml"
rule_count=$(grep -c '^      - alert: ' "$work/pristine.yml")

# rewrite <file> <python regex> <replacement> <occurrences>
rewrite() {
  python3 -I - "$@" <<'PY'
import re, sys
path, pattern, repl, count = sys.argv[1:]
text, n = re.subn(pattern, repl, open(path).read())
if n != int(count):
    sys.exit(f'mutation not applicable: {path}: {pattern!r}')
open(path, 'w').write(text)
PY
}

# coverage_mutant <label> <expected message> [tests-pass]: the mutant is already
# applied (status of the last command). check-coverage.sh must fail with the
# expected message. With tests-pass, the promtool tests must still pass: only the
# coverage check can see the mutant.
coverage_mutant() {
  local applied=$? label=$1 expected=$2 tests_pass=${3-} out
  run=$((run + 1))
  if [[ $applied -ne 0 ]]; then
    errors=$((errors + 1))
  elif ! out=$("$promtool" check rules "$rules" 2>&1); then
    echo "ERROR      coverage: $label: invalid mutated rules"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  elif [[ -n $tests_pass ]] && ! out=$("$promtool" test rules "${tests[@]}" 2>&1); then
    echo "ERROR      coverage: $label: promtool fails on the mutant"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  elif out=$("$work/scripts/check-coverage.sh" 2>&1); then
    echo "SURVIVED   coverage: $label"
  elif [[ $out == *"$expected"* ]]; then
    echo "killed     coverage: $label"
    killed=$((killed + 1))
  else
    echo "ERROR      coverage: $label: expected message not found: $expected"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  fi
  cp "$work/pristine.yml" "$rules"
  cp "$work/pristine.probes.yml" "$probes"
}

printf '\n      - alert: MutantUntested\n        expr: vector(1)\n        labels: { severity: warning }\n' >>"$rules"
coverage_mutant "rule added without a test" \
  $'rules missing tests:\n  MutantUntested: no firing case\n  MutantUntested: no empty case'

# Both empty cases of ExporterDown: one line, and the whole last test of the file.
rewrite "$probes" '(?m)^      - \{ alertname: ExporterDown, .*exp_alerts: \[\] \}\n' '' 2 &&
  rewrite "$probes" '(?s)\n  - name: ExporterDown stays quiet.*?alert_rule_test:\n' '' 1
coverage_mutant "empty cases of ExporterDown removed" \
  $'rules missing tests:\n  ExporterDown: no empty case' tests-pass

rewrite "$probes" '(?s)      - alertname: ExporterDown\n.*?exp_alerts: \*exporter_firing \}\n' '' 1
coverage_mutant "firing cases of ExporterDown removed" \
  $'rules missing tests:\n  ExporterDown: no firing case' tests-pass

rewrite "$rules" '(?s)(      - alert: ExporterDown\n.*?\n\n)' '\1\1' 1
coverage_mutant "rule ExporterDown duplicated" "alert ExporterDown is defined twice in rules/"

rewrite "$rules" '(?s)      - alert: ExporterDown\n.*?\n\n' \
  '      - { alert: ExporterDown, expr: up == 0, for: 5m, labels: { severity: warning } }\n\n' 1
coverage_mutant "rule ExporterDown written on one line" \
  "declares $rule_count alerts but $((rule_count - 1)) were extracted"

# ---- documentation mutants

thresholds=$work/docs/thresholds.md
contract=$work/docs/label-contract.md
cp "$thresholds" "$work/pristine.thresholds.md"
cp "$contract" "$work/pristine.contract.md"

# doc_mutant <label> <expected message>: the mutant is already applied (status of
# the last command). check-docs.sh must fail with the expected message.
doc_mutant() {
  local applied=$? label=$1 expected=$2 out
  run=$((run + 1))
  if [[ $applied -ne 0 ]]; then
    errors=$((errors + 1))
  elif ! out=$("$promtool" check rules "$rules" 2>&1); then
    echo "ERROR      docs: $label: invalid mutated rules"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  elif out=$("$work/scripts/check-docs.sh" 2>&1); then
    echo "SURVIVED   docs: $label"
  elif [[ $out == *"$expected"* ]]; then
    echo "killed     docs: $label"
    killed=$((killed + 1))
  else
    echo "ERROR      docs: $label: expected message not found: $expected"
    printf '%s\n' "$out"
    errors=$((errors + 1))
  fi
  cp "$work/pristine.yml" "$rules"
  cp "$work/pristine.thresholds.md" "$thresholds"
  cp "$work/pristine.contract.md" "$contract"
}

rewrite "$thresholds" '(?m)^(\| ServiceDown \| )3m ' '\g<1>4m ' 1
doc_mutant "for of ServiceDown changed in thresholds.md" "ServiceDown: for is '4m', expected '3m'"

printf '\n      - alert: MutantUndocumented\n        expr: vector(1)\n        for: 5m\n        labels: { severity: warning }\n' >>"$rules"
doc_mutant "rule added without a row in thresholds.md" \
  "docs/thresholds.md: no row for rule MutantUndocumented"

rewrite "$contract" '(?m)^(\| `role` .*)TcpServiceDown \|$' '\1TcpServiceDown, ServiceDown |' 1
doc_mutant "label role listed for ServiceDown" "rule ServiceDown does not read the label role"

baseline "The restored copy no longer passes scripts/ci.sh."
echo "Restored copy: scripts/ci.sh passes again."
echo "Mutations run: $run / killed: $killed / errors: $errors"
echo "Equivalent (not scored): $equivalent / unexpected: $unexpected"
[ "$killed" -eq "$run" ] && [ "$unexpected" -eq 0 ]
