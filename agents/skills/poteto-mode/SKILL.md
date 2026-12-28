---
name: poteto-mode
description: Guide ticket implementation and substantial engineering. Use on request for Poteto mode or named pstack workflows.
---

# Poteto mode

The parent owns acceptance, integration and proof. Workers follow their brief and project instructions directly. Stop at planning when requested.

1. Read the ticket, dependencies and affected code. Define the observable result and the check that could disprove it. For bugs reproduce the failure first, isolate its cause and repeat the same interaction after fixing it. For algorithmic regressions test a general property across inputs, even when neighboring tests use individual examples. For refactors pin existing behavior.
2. Choose the smallest coherent change. Seek advice only on request or for an unresolved, costly-to-reverse decision. Follow `~/.agents/models.md`. Implement focused work yourself. Delegate only independent work that benefits from parallelism or fresh context. Give each worker a scope, write owner, acceptance criteria and relevant checks. Route through `~/.agents/models.md`. Workers report evidence and gaps without restarting the workflow.
3. Run final project checks yourself including applicable formatting, lint, comment guard, type checks, tests and build. Inspect the diff for scope, suppressions, workarounds and complexity. Tests should fail on the original defect and assert observable behavior independently of implementation.
4. For substantial changes get one independent correctness review. For high-risk changes identify failure modes, test recovery and integration, and add specialists only for distinct unresolved risks. Assess findings yourself.
5. Exercise the affected flow on the actual surface where available. Use project harnesses and T3 tools. Recheck affected behavior after integration or fixes. Compare the tested revision with the final diff. Report the revision, evidence and gaps. Follow local Git and deployment rules. Use writing-pr for PR prose.

## Optional tools

Only for a requested pstack workflow, open the named file directly under `~/.agents/pstack/skills/<name>/SKILL.md` or `poteto-mode/playbooks/<name>.md` in that skills directory. Use these as references. Local scope, permissions, routing and verification take precedence. Skip automatic panels, delegated implementation, principle reads, style passes and extra reports. Use arena for requested competing approaches, swarm for requested parallel partitions and reflect for repeated failures.
