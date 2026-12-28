# Toolchains

Apply only matching sections. Paths below assume one component at the root. Run component commands from their own directories in mixed repos. Keep native configs in scope. Pin dependencies through the project package manager and lockfiles.

## TypeScript

- Add `pkgs.bun` and `pkgs.nodejs_24`. Use the requested framework scaffolder with Bun, otherwise `bun init -y`. Add development dependencies with `bun add -d typescript oxfmt @cloudflare/oxlint-config oxlint@^1.97.0 tsrs@^7.1.0 @types/bun`.
- Copy `.oxfmtrc.json` and `oxlint.config.ts`. Exclude generated trees and framework caches in both. Merge existing rules and exclusions into the Cloudflare preset config and keep a single active config. For React add `react` and `jsx-a11y`. For Tailwind follow [shadcn lint setup](https://github.com/shadcn-ui/lint/blob/main/SETUP.md).
- Fix with `bun x oxfmt` and `bun x oxlint --type-aware --fix --deny-warnings`. Check with `bun x tsc --noEmit`, `bun test` and `bun run build` when shipping a build. Provide the corresponding scripts and tsconfig. Use `bun run dev` and `bun test <pattern>`.

## Rust

- Set `languages.rust.enable = true`. Use `cargo init` with the appropriate target. Merge the edition and lint tables from `configs/Cargo.toml`, preserving package metadata. Copy `clippy.toml`. In workspaces use root `[workspace.lints.*]` and member `lints.workspace = true`. Ignore `target/`. Replace the generated print macro with the actual entry point.
- Run `cargo fmt`, then `cargo clippy --fix --allow-dirty --allow-staged --all-targets --all-features` only with isolated changes. Verify with `cargo clippy --all-targets --all-features -- -D warnings` and `cargo test --all-features`. Include `--workspace` for all members. Use `cargo run`, `cargo build --release` and `cargo test --all-features -- <name> --nocapture`.

## Python

- Set `languages.python = { enable = true; package = pkgs.python315; venv.enable = true; uv = { enable = true; sync.enable = true; }; lsp.package = pkgs.basedpyright; };`. Include `pkgs.ruff` and ensure basedpyright is on PATH. Keep both out of uv dependencies.
- For an application use `uv init --app --package --python 3.15 <name>` and `uv add --dev pytest`. Copy `ruff.toml` and `pyrightconfig.json`. Ignore `.ruff_cache/`.
- Run `ruff format`, `ruff check --fix`, then `basedpyright` and `uv run pytest -q`. Use `uv run <project-script>` and `uv run pytest -k <name>`.

## C#

- Set `languages.dotnet = { enable = true; package = pkgs.dotnetCorePackages.sdk_10_0; };`. Copy `.editorconfig`, `Directory.Build.props` and `global.json` to the solution root.
- Use `dotnet new sln -n <Name>`, `dotnet new console -o src/<Name>` for consoles, and `dotnet new gitignore`. Install `TUnit.Templates` if needed. Run `dotnet new TUnit -o tests/<Name>.Tests`, add both projects with `dotnet sln add` and reference the app with `dotnet add tests/<Name>.Tests reference src/<Name>`. Replace sample tests with a property or integration test.
- Run `dotnet format`, then `dotnet build` and `dotnet test --no-build`. Use `dotnet run --project src/<Name>`, `dotnet publish src/<Name> -c Release` and `dotnet test --treenode-filter "/*/*/*/<name>"`.

## Blood

- Pin the Blood CLI and its compatible native compiler and linker in devenv. Check the project's Blood version and CLI help. Fetch declared dependencies with `blood pkg fetch`.
- Use `blood lint --fix <sources>` and repeat without `--fix` for every owned source tree. Run `blood check`, `blood test` and `blood build <entry.module> -o out/<app>`. Use `blood test -k <name> --show-output` and run the built executable locally.

## Roblox Luau

- Provide StyLua, Selene, Rojo, luau-lsp, pinned Roblox definitions and Lune. Configure the Roblox standard library, project mapping and test runner.
- Run `stylua src tests tools` on existing trees and `selene src tests`. Generate `rojo sourcemap default.project.json -o sourcemap.json` before `luau-lsp analyze --platform roblox --sourcemap sourcemap.json --definitions "@roblox=$ROBLOX_TYPES" --base-luaurc .luaurc src tests`.
- Run `lune run tests/run` with an optional test name if supported. Create the output directory and run `rojo build default.project.json -o build/game.rbxl`. Use local `rojo serve` for development. Keep publishing outside the gate. Verify engine-dependent behavior in Studio separately.

## Custom comment parsers

Review the pinned native libraries and paths first. For these trusted custom grammars add `--custom-languages allow` to each `ast-grep scan` invocation in tools/comment-guard. For each selected custom language copy its YAML from `configs/ast-grep/` into `tools/ast-grep/`. Merge the corresponding entry under one `customLanguages` key in sgconfig.yml. Keep existing ruleDirs and languageGlobs.

```yaml
customLanguages:
  blood:
    libraryPath: .devenv/blood.so
    extensions: [blood]
  luau:
    libraryPath: .devenv/tree-sitter-luau.so
    extensions: [luau]
```

For Blood copy `configs/blood-grammar.nix` beside devenv.nix. Include only the selected lines in devenv's enterShell. Verify grammar compatibility when changing the pinned Blood version.

```nix
enterShell = ''
  ln -sfn ${import ./blood-grammar.nix { inherit pkgs; }}/blood.so "$DEVENV_DOTFILE/blood.so"
  ln -sfn ${pkgs.tree-sitter-grammars.tree-sitter-luau}/parser "$DEVENV_DOTFILE/tree-sitter-luau.so"
'';
```
