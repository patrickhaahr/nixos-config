---
name: poteto-mode
description: Implement tickets, features, fixes and refactors with pstack. Use for Poteto mode, engineering playbooks, swarm, arena, reflect, architecture, adversarial review or verification.
---

# Poteto mode in T3

Use `~/.agents/pstack` as the plugin root. Read its `skills/poteto-mode/SKILL.md` and the matching playbook. Resolve every pstack skill, including principles, to `~/.agents/pstack/skills/<name>/SKILL.md`. Read the relevant files yourself as needed, even when their upstream slash commands are manual. List that directory for other workflows. For a single named skill, go straight to its file. For setup or routing changes, edit the declarative `agents/models.md` in the Nix configuration instead of running setup-pstack.

## Local conventions

- User scope, host rules, permissions and repository instructions govern every playbook and worker. A playbook step grants no authority to commit, publish, message, merge, deploy or delete. Use T3 tools for PRs, browser and device work, and thread history. For verification, start with the project’s own checks. Reproduce the affected interaction on the actual surface and repeat it after the fix. Report missing capabilities and unverified outcomes.
- Follow `~/.agents/models.md` for every delegation. It replaces setup-pstack, Cursor Task defaults, model names in prompts, and all role and panel settings. Panel lists give one seat per model. Keep reviewers independent of the author.
- The parent runs the playbook. Children complete their brief without restarting the playbook. Start each pstack brief by directing the child to read `~/.agents/pstack/skills/poteto-mode/worker.md` first. Include the paths to this entry point, the upstream mode and the relevant prompt under `~/.agents/pstack/agents/` (`poteto-agent.md` or `comment-sicko.md`). Resolve paths on the child's host.
- Use the shared `writing-pr` skill for PR prose. Keep project-specific verification in the project. Apply durable changes to managed skills through their source repository.

## Working from tickets

Read the spec, ticket, blockers and acceptance criteria. Take unblocked work in dependency order. Keep shared writes with one owner. Use `how` for unfamiliar code, `why` for history, `architect` for design, `blast-radius` for downstream risk and `interrogate` for contested decisions.

Use `swarm` for independent partitions, `arena` for competing implementations against the same criteria, and `reflect` to investigate repeated workflow failures. Use `create-verification-skill` or `maintain-verification-skill` for recurring project checks.

Verify each unit against its acceptance criteria. After integration, compare the tested revision with the final revision and rerun affected checks after changes. Report the exact revision or working tree tested and any remaining gaps.
