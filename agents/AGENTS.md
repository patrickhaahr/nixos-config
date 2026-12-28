# Global Agent Guidelines

## Conversation
- When the user weighs options or thinks out loud, answer with your recommendation and leave the files as they are. Start when they ask for the change or agree to it.
- Look it up before you say that something is unsupported, discontinued or impossible, and link the source.
- Run commands yourself whenever possible. Use Nushell for commands you give me.

## Design
- Simplify first when it makes the requested change smaller or safer. Ask before expanding scope, changing public behavior or migrating data beyond the request.
- Shortest correct diff wins. Prefer deletion over addition, stdlib and platform features over custom code, and installed dependencies over new ones. No speculative abstractions or unrequested configurability.
- Hide substantial behavior behind small interfaces. Extract boundaries when they hide real complexity.
- Follow project idioms and return expected failures as values where practical.
- Model each lifecycle as one tagged union with one transition function. Give every non-terminal state a way out through failure, cancellation, timeout or recovery after restart.

## Documentation
- Code carries no comments. Put intent in names, types and tests, decisions in ADRs and known hacks in issues. Fix the cause of lint failures. Get explicit approval before suppressing diagnostics or weakening rules.
- Project knowledge goes in the repo's AGENTS.md; a topic too long for it becomes a repo skill in `.agents/skills/` behind a pointer, with `.claude/skills` symlinked to `../.agents/skills`.

## Tests
- On repo setup or the first implementation in a codebase, the parent must create or reuse and run a repo-local verification SKILL.md following `~/.agents/skills/poteto-mode/verification.md`, even when `just check` exists. For later changes run the affected project verification and repair stale coverage.
- Do not add unit tests, even to existing unit suites. Write only property-based tests for algorithms, integration tests for real IO boundaries and end-to-end tests for user flows. For a property, assert an invariant across generated inputs or an exhaustive range. A list of examples does not qualify.
- Reproduce bugs before fixing them. When practical, add a failing regression test in one of those forms first. For refactors verify behavior before and after.
- Keep pure logic separate from IO so it can be tested without mocks.

## Reporting
- Say what you checked, what is live and what remains unconfirmed when relevant.
- Commit each verified logical change in every repo you edit unless told otherwise. Include only your changes and preserve unrelated staged and unstaged work. Use a Conventional Commit subject of at most 72 characters. Subagents leave commits to the orchestrator. Push only when explicitly asked.

## Orchestration
- For repository scaffolding use setup-repo. For stubborn bugs or performance regressions use diagnosing-bugs. Code reviewers including delegated reviewers read ~/.agents/skills/code-review/SKILL.md.
- The starting model owns planning, integration and verification. Delegate for parallelism, fresh context or independent review. Define scope and acceptance criteria, then verify results.
- Route workers and panels via `~/.agents/models.md`. Honor user overrides. Never delegate just to use a subscription.
- Time-box every QA or playtest run to 30 minutes, and name the few flows that matter in its brief. When the time is up, the tester reports what it covered and what is left.
- As parent for ticket implementation, substantial engineering or requested pstack workflows, follow `~/.agents/skills/poteto-mode/SKILL.md` automatically. Workers follow the brief directly. Stop at specs or tickets when requested.

## Tools
- Use Executor for connected services and local tools for workspace tasks. Use Higgsfield only when explicitly requested.
- The user requests Ardia wherever available for routine interactive browsing, including signed-in checks. Use a fresh background tab unless the user selects an existing tab. Use `ardia-cli browse script --close` for reads.
- For uploads and other operations that depend on the tab, omit `--close` and avoid `withTab` and `withTabs`. Keep the tab open without refreshing or navigating until the service confirms acceptance or failure. On timeout, reattach with `attachTab` and check the original operation and destination. Never resubmit an uncertain request. Close only your own tab after confirmation.
- Use T3 Preview (`preview_*`) for shared debugging, annotations, recordings and existing Preview tabs. Keep Playwright tests isolated. Hermes profiles follow their own browser rules.
- End the turn for background commands that notify on completion. Otherwise wait on the process.
- The user's machines run NixOS. Install a tool by declaring it in `~/nixos-config`, and follow that repo's AGENTS.md to activate it.
- Point Nix at a local checkout with `git+file:`. `path:` copies the whole directory into the store, build output included.
- For a new public hostname, follow `~/.agents/skills/poteto-mode/deployment.md` before the first DNS lookup.
- For UI work, consult `~/.agents/ui-skills/` and load relevant skills by description. Prefer `ui-sdk` where compatible.
