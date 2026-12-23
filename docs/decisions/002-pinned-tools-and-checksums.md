# 002. Pinned tool versions and checksums

## Problem
A CI that installs "the latest" promtool or amtool tests something other than what is deployed. A
downloaded binary must also be verifiable.

## Options
- Latest version, no check.
- Pinned version only.
- Pinned version and a SHA-256 recorded in the repository.
- Pinned version and signature verification.

## Decision
Versions and SHA-256 of the two release archives live in `scripts/versions.env`. That file is data: every
line is checked against a strict grammar and a list of known keys before it is read. `scripts/install-tools.sh`
downloads over HTTPS, verifies both checksums before extracting anything, extracts a single binary from each
archive, and checks the reported version before installing.

## Reasons
Recording the checksum in the repository detects a later replacement of an archive. Trust is placed in the
first download (trust on first use). On 2026-12-21 the Alertmanager v0.28.1 release was found to publish no
signature or attestation. The Prometheus v3.16.0 release has a GitHub release attestation, which is not
verified here.

## Consequences
Updating a tool means changing a version and a checksum, and running the checks again. The installer targets
linux-amd64 only. Tests run on Prometheus 3.16.0 and Alertmanager 0.28.1.
