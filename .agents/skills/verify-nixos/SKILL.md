---
name: verify-nixos
description: Verify host configuration or agent behavior in nixos-config before committing.
---

Run from the flake root. Check `git status --short` and stage new inputs individually so Nix sees them. Choose the affected host from the changed aspect and its consumers.

- Host configuration: run `just verify <host>` as described in AGENTS.md. For Nika use `just verify nika`. Require exit zero through the build dry run. Inspect any formatter changes with `git diff HEAD`. A planned derivation proves neither activation nor runtime behavior.
- Agent behavior: from `evals/` run `python3 -B run.py focused-fix runs-live-check --runs 1 --stack master --stack worktree` for verification changes. Select other affected cases from the README. Check both stacks in the printed report and inspect transcripts and generated files under the reported results directory. A failed baseline can demonstrate the regression. A failed worktree needs investigation.
- Before committing run `git diff HEAD --check`. Report target, checked revision or uncommitted changes, failures and remaining gaps. Keep evaluation artifacts out of Git. These checks start no persistent services and require no deployment.
