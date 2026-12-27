# General-purpose agents use Executor and local tools

Supersedes [ADR 0008](0008-specialist-agents-own-their-skills.md).

T3 sessions share remote connectors through Executor. Local tools run in the workspace. The agent can delegate independent work without maintaining a provider instance, login and launcher for each domain.

Shared skills stay in `~/.agents/skills`. The UI collections live together in `~/.agents/ui-skills` so their cross-references work while a single instruction points agents to them on demand. Project-specific procedures belong in the project.

The parent runs the shared Poteto checklist and verifies the integrated result. The pinned pstack library supplies optional workflows. Workers receive scoped briefs so they do not repeat orchestration. Project checks enforce mechanical rules. Independent review focuses on correctness and regressions.

Provider rotation in `~/.agents/models.md` distributes necessary jobs across subscriptions within a thread. Explicit user choices win. No global usage ledger or extra jobs are needed. T3 retains control of tool permissions.
