---
name: setup-repo
description: Scaffold a new repo, or align an existing one, with the devenv, just and lint tooling.
---

# Setup repo

## Compose the repository

1. Inspect manifests, workspaces, source trees, CI and project instructions. Identify each owned component, its path and how it ships. Ignore vendored and generated code when choosing toolchains.
2. Read the matching sections of [toolchains.md](toolchains.md). Use the requested framework's scaffolder first. For an unfamiliar stack inspect its native CLI and working projects, then apply the same contract. No new template is needed.
3. For a new repository copy the contents of `template/` once, including dotfiles. Merge any scaffold files. Select only applicable native files from `configs/`. Add the selected tools to one root devenv.nix and keep one set of hooks. Preserve `use devenv` in .envrc, ignore .direnv/ and .devenv/, review the shell and run `direnv allow`.
4. Replace both failing placeholder recipes. Put safe fixes in `_fix` and lint, type checking, tests and appropriate builds in `_verify`. Keep one root comment scan between them. For multiple components use scoped recipes and order prerequisites before consumers. Provide `just dev`, `just test-one <name>` and `just build` for release targets. Route ambiguous names by component, for example `api:<name>` and `web:<name>`.
5. Keep all built-in comment rules. For custom parsers follow [custom comment parsers](toolchains.md#custom-comment-parsers). Mark generated and vendored paths in .gitattributes. Remove scaffold comments only from new owned sources. Confirm each language rejects a real comment and accepts a comment marker inside a string.
6. Run `just check` and the focused test command. Check that real tests were discovered per suite. Empty suites are acceptable only during initial scaffolding. Never persist success overrides for missing tests. Keep local verification free of publication and deployment. CI runs `just check && git diff --exit-code`. The pre-commit hooks run the size guard and check. Review rewrites before staging only owned changes.
7. Follow `~/.agents/skills/poteto-mode/verification.md` to create or reuse and run the project verification skill.

## Align an existing repo
Compare instead of copying blindly:
- Keep the repo's working recipes; rename or add recipes so the contract above holds, and make `check` run everything CI runs.
- Merge `devenv.nix` hooks into an existing `devenv.nix`; keep its packages and services.
- Merge lint and formatter settings key by key. Report every rule the template adds that the code currently violates, and ask before mass-fixing; once approved, land the repo-wide format and autofix as its own commit before the hook goes live.
- Leave existing husky or lefthook setups in place; add the size guard there instead of adding devenv hooks.
- Existing files over the cap: list them, add `<path> -file-size-guard` to `.gitattributes` for each, and tell the user they need splitting.
- Existing comments: add a `tools/ast-grep/no-comments.yml` section per missing language (`ast-grep run -l <lang> -p '// x' --debug-query=cst` names its comment kinds), mark vendored and generated paths, run `bash tools/comment-guard --init`, and add `tools/comment-baseline -file-size-guard` to `.gitattributes`. Report the total; `/delete-comment` works it down.
