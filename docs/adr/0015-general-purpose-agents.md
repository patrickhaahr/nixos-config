# General-purpose agents use Executor and local tools

Supersedes [ADR 0008](0008-specialist-agents-own-their-skills.md).

T3 sessions share remote connectors through Executor. Local tools run in the workspace. The agent can delegate independent work without maintaining a provider instance, login and launcher for each domain.

Shared skills stay in `~/.agents/skills`. The UI collections live together in `~/.agents/ui-skills` so their cross-references work while a single instruction points agents to them on demand. Project-specific procedures belong in the project.

One discoverable Poteto skill routes to a pinned pstack tree outside the shared catalog. Keeping its directory layout preserves relative paths to playbooks, worker prompts, principles and scripts. The playbooks use project tests, T3 browser and device tools, and a review of the diff. The build removes upstream autonomy and model defaults from the main entry. T3 enforces its own tool permissions and the agent reads role assignments from `~/.agents/models.md`. Claude Code uses the same files as every other harness.
