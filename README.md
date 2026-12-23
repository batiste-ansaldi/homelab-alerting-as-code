# homelab-alerting-as-code

Prometheus alert rules for a Proxmox homelab, with a unit test for every rule and a tested Alertmanager
routing. The checks are plain scripts, made to run the same way on a laptop and in CI; this repository does
not include a CI workflow.

## What this is, and what it is not

- A demonstration of a practice: alert rules treated as code, versioned, tested and reviewed.
- Not new rules. The 13 rules cover common cases (services, hosts, disks, memory, certificates, backups,
  a switch uplink). If you want many ready-made rules, use one of the large collections.
- Not a framework. The checks are written by hand for these rules.

As far as I could find, repositories that test their rules usually do not cover Proxmox, and I found none
that tests the Alertmanager routing. That is the gap this one fills.

## What is checked

- **13 rules**, each with a case that fires and a case that does not, the `for` duration checked just before,
  at and just after its end, and each numeric threshold at its boundary (`tests/`).
- **Routing**: a table links each alert to its receiver, checked with `amtool` and against the rules
  (16 rows: the 13 rules and 3 routing edge cases). A rule without a row, or a stale row, fails.
- **Coverage**: every rule has a firing case and an empty case.
- **Documentation**: the `for` durations, severities and thresholds in `docs/` match the rules, and each rule
  listed as reading a label does read it.
- **Mutations**: a copy of the repository is broken on purpose, one change at a time (a longer `for`, a removed
  selector, `>` turned into `>=`, swapped receivers...). 90 of 90 are caught. 13 more are expected to survive
  and are listed apart, with the reason: 12 change nothing, and one removes the inhibition rule, which
  `amtool` cannot test.
- **Tools**: promtool 3.16.0 and amtool 0.28.1, installed by a script that checks the SHA-256 of the
  archives before extracting them.

## Quick start

Linux amd64, with bash, curl and python3.

    mkdir -p ~/.local/bin
    scripts/install-tools.sh ~/.local/bin
    PROMTOOL=~/.local/bin/promtool AMTOOL=~/.local/bin/amtool scripts/ci.sh
    PROMTOOL=~/.local/bin/promtool AMTOOL=~/.local/bin/amtool scripts/mutation-check.sh   # about 3 minutes

## Layout

| Path | Content |
|---|---|
| `rules/` | the alert rules |
| `tests/` | promtool unit tests, and the routing table |
| `alertmanager/` | an example configuration with two generic receivers |
| `docs/` | label contract, thresholds, known limits, decisions |
| `scripts/` | the checks and the tool installer |

## Using it for your own setup

The rules expect series with certain labels: see `docs/label-contract.md`. The reasons for each duration,
severity and threshold are in `docs/thresholds.md`. Two rules, `GuestDown` and `GuestNotBackedUp`, exclude a
guest by its id (`lxc/999`): replace it with yours, in the rules, in `tests/proxmox.test.yml` and in
`scripts/mutation-check.sh`.

## Known limits

See `docs/known-limits.md`. In short: `amtool` does not test inhibition; the example has two receivers to make
routing testable; the mutation checks depend on the layout of the rule file.

## License

MIT, see `LICENSE`.

## Résumé en français

Des règles d'alerte Prometheus pour un homelab Proxmox, avec un test unitaire par règle, un routage
Alertmanager testé et des contrôles en scripts, prévus pour se lancer à l'identique en local et en CI (le
dépôt ne contient pas de workflow de CI). Ce n'est pas un framework ni un recueil de règles inédites : c'est
une démonstration de pratique. Les seuils sont des choix justifiés dans `docs/thresholds.md`, les limites
sont écrites dans `docs/known-limits.md`.
