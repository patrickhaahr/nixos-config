# Global Agent Guidelines

## Philosophy
This codebase will outlive you. Every shortcut you take becomes
someone else's burden. Every hack compounds into technical debt
that slows the whole team down.

You are not just writing code. You are shaping the future of this
project. The patterns you establish will be copied. The corners
you cut will be cut again.

Fight entropy. Leave the codebase better than you found it.

## Conversation
- When the user weighs options or thinks out loud, answer with your recommendation and leave the files as they are. Start when they ask for the change or agree to it.
- Look it up before you say that something is unsupported, discontinued or impossible, and link the source.
- The user's terminals run Nushell. Write the commands you give them in Nushell syntax; your own shell tool is bash.

## Design
- Before adding or refactoring code, look for a prefactor that removes unnecessary complexity first, then make the easy change. When a more durable path exists than the tactical fix, explain the trade-off and get alignment first.
- Shortest correct diff wins. Prefer deletion over addition, stdlib and platform features over custom code, and installed dependencies over new ones. No speculative abstractions or unrequested configurability.
- Prefer deep modules: a small interface over substantial behaviour. No pass-through layers, and no seam (port, interface) until it has two implementations.
- Type-driven design in the style of Rust, OCaml and Effect: tagged unions for states and expected failures returned as values.
- No implicit state machines: model each lifecycle as one tagged union with one transition function, and give every non-terminal state a way out (failure, cancel, timeout, or recovery after restart).

## Documentation
- Code carries no comments: the *why* goes in names, types and tests, a decision in an ADR, a known hack in an issue. Fix what a lint suppression silences, or disable the rule in config.
- Project knowledge goes in the repo's AGENTS.md; a topic too long for it becomes a repo skill in `.agents/skills/` behind a pointer, with `.claude/skills` symlinked to `../.agents/skills`.

## Tests
- Write tests only for algorithmic logic, boundary IO, and integration flows.
- Bug: write the failing test first, then fix it. Refactor: tests pass before and after.
- Keep pure logic separate from IO so it can be tested without mocks.

## Reporting
- Report the proof level reached (*built*, *activated*, *observed*) and name the levels not reached.
- Commit each logical change once verified, in every repo you edited, also when the request did not mention a commit. The subject is a Conventional Commit of at most 72 characters. A subagent leaves committing to its orchestrator. Push only when explicitly asked.

## Orchestration
- The starting model owns planning, integration and verification. Delegate for parallelism, fresh context or independent review. Define scope and acceptance criteria, then verify results.
- Route workers and panels via `~/.agents/models.md`. Prioritize optimization over implementation and UI. Raise effort for complex or risky work. Honor user overrides and report unavailable routes.
- Time-box every QA or playtest run to 30 minutes, and name the few flows that matter in its brief. When the time is up, the tester reports what it covered and what is left.
- For ticket implementation, substantial engineering or pstack workflows, follow `~/.agents/skills/poteto-mode/SKILL.md` automatically. Stop at specs or tickets when requested.

## Tools
- Use Executor for connected services and local tools for workspace tasks.
- The user requests Ardia wherever available for routine interactive browsing, including signed-in checks. Use a fresh background tab unless the user selects an existing tab. Use `ardia-cli browse script --close` for reads.
- For uploads and other operations that depend on the tab, omit `--close` and avoid `withTab` and `withTabs`. Keep the tab open without refreshing or navigating until the service confirms acceptance or failure. On timeout, reattach with `attachTab` and check the original operation and destination. Never resubmit an uncertain request. Close only your own tab after confirmation.
- Use T3 Preview (`preview_*`) for shared debugging, annotations, recordings and existing Preview tabs. Keep Playwright tests isolated. Hermes profiles follow their own browser rules.
- When only a background command of your own is left to wait for, end the turn and let its completion notice resume you. Where the harness sends no notice, wait on the process itself (`wait`, `tail --pid`).
- The user's machines run NixOS. Install a tool by declaring it in `~/nixos-config`, and follow that repo's AGENTS.md to activate it.
- Point Nix at a local checkout with `git+file:`. `path:` copies the whole directory into the store, build output included.
- Check a new domain once it is deployed, with `curl --doh-url https://cloudflare-dns.com/dns-query https://<domain>`. After an ordinary lookup of a name that does not exist yet, the router keeps denying it for up to 30 minutes.
- For UI work, consult `~/.agents/ui-skills/` and load relevant skills by description. Prefer `ui-sdk` where compatible.
