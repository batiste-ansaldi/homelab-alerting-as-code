# 003. Test strategy

## Problem
How do we know that the alert rules and the routing work, and that the tests themselves can fail?

## Options
- Check the syntax only.
- Unit-test every rule.
- Unit-test every rule and measure how many deliberate breaks the tests catch.

## Decision
- One `promtool` test file per theme (probes, Proxmox, host and certificate and switch): a case that fires, a
  case that does not, the `for` duration just before, at and just after its end, and each numeric threshold at
  its boundary.
- A routing table linking every alert to its receiver, checked with `amtool` and against the rules.
- A coverage check: every rule has a firing case and an empty case.
- A documentation check: thresholds and labels in `docs/` match the rules.
- Targeted mutation checks (`scripts/mutation-check.sh`): a copy of the repository is broken on purpose, one
  change at a time, and the checks must fail with the expected message.

## Reasons
A test that cannot fail proves nothing. Mutations show that the boundaries are covered. Mutants that change
nothing (a selector removed on one side of a division, or the inhibition rule, which amtool cannot test) are
listed and left out of the score.

## Consequences
The mutation checks are written by hand for these rules and depend on the layout of the rule file. They take
a few minutes and run separately from `scripts/ci.sh`. Inhibition is not tested.
