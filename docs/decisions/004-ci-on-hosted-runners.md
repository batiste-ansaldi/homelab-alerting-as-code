# 004. CI on hosted runners

## Problem
Where should the checks run, and how much should the workflow contain?

## Options
- A self-hosted runner.
- A hosted runner, with the logic in the workflow.
- A hosted runner that only calls the scripts of the repository.

## Decision
The checks run on a GitHub-hosted runner with a fixed image label (`ubuntu-24.04`). The workflow
(`.github/workflows/ci.yml`) only installs the pinned tools and calls the scripts. It has read-only permissions
and no secret, and its action is pinned by commit hash. It runs on `pull_request`, never on
`pull_request_target`. The mutation check, which takes a few minutes, runs on pushes to `main` only.

## Reasons
A self-hosted runner executes the code of whoever can open a pull request, and needs isolation. The scripts run
the same way on a laptop, so the workflow stays thin and the checks can be tested before publishing. The
`latest` image label moves between Ubuntu releases, a fixed label does not. `pull_request_target` runs in the
context of the base branch, with a write token and access to secrets: GitHub's documentation advises against
using it to run the code of a pull request, and recommends `pull_request` when no secret is needed.

## Consequences
The workflow itself can only be fully tested on GitHub. Keeping it minimal limits what can go wrong there.
References: GitHub documentation, "Events that trigger workflows" and "Securely using pull_request_target".
