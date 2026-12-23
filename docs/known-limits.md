# Known limits

- `amtool config routes test` checks the routing tree, not inhibition. The example contains an
  inhibition rule; `amtool check-config` validates its syntax, nothing tests its effect.
- A non-zero usage on a zero size gives a `+Inf%` ratio and fires the Proxmox disk alerts with an
  unhelpful message. Only 0 on 0 is tested.
- The example Alertmanager has two receivers to make routing testable. A real setup may have one.
- Mutation checks are targeted and written by hand for these rules. They are not a framework. They
  depend on the layout of the rule file.
- The routing table exempts rows whose alert name starts with `Edge` (edge cases of the routing, not rules).
- The installer targets linux-amd64 only.
- Checksums prove integrity, not authenticity. This repository verifies no signature or attestation of the archives.
- Tests run on Prometheus 3.16.0 and Alertmanager 0.28.1. Other versions are refused.
