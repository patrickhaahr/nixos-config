set shell := ["bash", "-c"]
export NIX_CONFIG := env('NIX_CONFIG', '') + "\nextra-experimental-features = nix-command flakes"

flake := env('FLAKE', justfile_directory())
rebuild := "nixos-rebuild"
# WSL has no polkit agent to prompt for run0, so nixos-rebuild asks for the password itself.
system-args := "--elevate run0 --no-reexec" + if env('WSL_DISTRO_NAME', '') != '' { " --ask-elevate-password" } else { "" }
elevate := env('ELEVATE', 'doas')
cache-host := env('CACHE_HOST', 'zaza')

[private]
default:
    @just --list --unsorted

# ------------------------------------------------------------------------------
# rebuild
# ------------------------------------------------------------------------------

[group('rebuild')]
[no-exit-message]
[private]
builder goal host=`hostname -s` *args:
    {{ rebuild }} {{ goal }} \
      --flake {{ flake }}#{{ host }} \
      {{ system-args }} \
      {{ args }}

[group('rebuild')]
[no-exit-message]
switch host=`hostname -s` *args: (builder "switch" host args)

[group('rebuild')]
[no-exit-message]
boot host=`hostname -s` *args: (builder "boot" host args)

[group('rebuild')]
[no-exit-message]
test host=`hostname -s` *args: (builder "test" host args)

[group('rebuild')]
[no-exit-message]
rollback *args:
    {{ rebuild }} switch --rollback \
      {{ system-args }} \
      {{ args }}

# Builds on this machine unless BUILD_HOST is set, then pushes the system
# closure to the zaza binary cache so other hosts substitute it.
[group('rebuild')]
[no-exit-message]
deploy host target=host action="switch" *args:
    #!/usr/bin/env bash
    set -euo pipefail

    build_args=()
    [[ -n "${BUILD_HOST:-}" ]] && build_args=(--build-host "$BUILD_HOST")
    ssh_args=()
    if [[ -f "$HOME/.ssh/id_ed25519_{{ target }}" ]]; then
      ssh_args=(-i "$HOME/.ssh/id_ed25519_{{ target }}" -o IdentitiesOnly=yes)
      export NIX_SSHOPTS="-i $HOME/.ssh/id_ed25519_{{ target }} -o IdentitiesOnly=yes"
    fi
    before="$(ssh -nq "${ssh_args[@]}" {{ target }} "bash -lc 'readlink -e /run/current-system || true'")"
    elevate="${DEPLOY_ELEVATE:-$(nix eval --raw {{ flake }}#nixosConfigurations.{{ host }}.config.system.tools.nixos-rebuild --apply 'tools: if tools.enableRun0Elevation or false then "run0" else "sudo"')}"

    nixos-rebuild "{{ action }}" \
      --flake {{ flake }}#{{ host }} \
      --target-host {{ target }} \
      "${build_args[@]}" \
      --use-substitutes \
      --no-reexec \
      --elevate "$elevate" \
      --ask-elevate-password \
      {{ args }}

    after="$(ssh -nq "${ssh_args[@]}" {{ target }} "bash -lc 'readlink -e /run/current-system || true'")"
    if [[ -n "$before" && -n "$after" && "$before" != "$after" ]]; then
      echo
      echo "===== {{ target }} ({{ action }}) ====="
      ssh "${ssh_args[@]}" {{ target }} TERM=xterm-256color nix store diff-closures "$before" "$after" || true
    fi

    if [[ -z "${BUILD_HOST:-}" && "{{ target }}" != "{{ cache-host }}" ]]; then
      out="$(nix build --no-link --print-out-paths {{ flake }}#nixosConfigurations.{{ host }}.config.system.build.toplevel)"
      NIX_SSHOPTS= nix copy --to "ssh-ng://{{ cache-host }}" "$out"
      echo "pushed {{ host }} closure to {{ cache-host }}"
    fi

# ------------------------------------------------------------------------------
# validation
# ------------------------------------------------------------------------------

[group('validation')]
[no-exit-message]
check *args: fmt lint
    bash tools/comment-guard
    nix flake check {{ flake }} {{ args }}

[group('validation')]
[no-exit-message]
build host=`hostname -s` *args:
    nix build \
      {{ flake }}#nixosConfigurations.{{ host }}.config.system.build.toplevel \
      --dry-run \
      {{ args }}

[group('validation')]
[no-exit-message]
verify host=`hostname -s` *args:
    just check
    just build {{ host }} {{ args }}

[group('validation')]
[no-exit-message]
lint *args:
    statix check {{ args }} .

# ------------------------------------------------------------------------------
# dev
# ------------------------------------------------------------------------------

[group('dev')]
[no-exit-message]
fmt:
    nix fmt {{ flake }}

[group('dev')]
[no-exit-message]
[positional-arguments]
update *inputs:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ $# -gt 0 ]]; then
      exec just update-flake "$@"
    fi
    just update-flake
    just update-skills
    just update-browser-use
    just update-e2e
    just update-hermes
    just update-osu
    just update-eac
    just update-kaigen
    just update-learnharness
    just update-wazuh
    just update-images

# Re-resolve every container image pinned as "repo:tag@sha256:..." under
# modules/ to the digest its tag points at now.
[group('dev')]
[no-exit-message]
update-images:
    #!/usr/bin/env bash
    set -euo pipefail
    crane="$(nix build --no-link --print-out-paths nixpkgs#crane)/bin/crane"
    pattern='"[a-z0-9./_-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}"'
    grep -rhoE "$pattern" modules | tr -d '"' | sort -u | while read -r pin; do
      ref="${pin%@*}"
      old="${pin#*@}"
      new="$("$crane" digest "$ref")"
      [[ "$new" == sha256:* ]] || { echo "cannot resolve $ref" >&2; exit 1; }
      [[ "$new" == "$old" ]] && continue
      grep -rlF "$pin" modules | xargs sed -i "s|$ref@$old|$ref@$new|g"
      echo "$ref ${old:7:12} -> ${new:7:12}"
    done

# Bump Wazuh to the latest wazuh-docker release: rewrites the version, the
# config source hash and the image tags in homelab/wazuh.nix, then resolves
# the new tags to digests.
[group('dev')]
[no-exit-message]
update-wazuh:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/homelab/wazuh.nix"
    latest="$(gh api repos/wazuh/wazuh-docker/releases/latest --jq .tag_name)"
    [[ "$latest" =~ ^v[0-9]+(\.[0-9]+)+$ ]] || { echo "cannot read latest wazuh-docker release" >&2; exit 1; }
    ver="${latest#v}"
    current="$(sed -n 's/^[[:space:]]*version = "\(.*\)";$/\1/p' "$aspect")"
    if [[ "$ver" == "$current" ]]; then
      echo "wazuh $current already latest"
      exit 0
    fi
    hash="$(nix flake prefetch --json "github:wazuh/wazuh-docker/$latest" | jq -r .hash)"
    sed -i -E \
      -e "s|^([[:space:]]*version = )\"[^\"]*\";|\\1\"$ver\";|" \
      -e "s|^([[:space:]]*hash = )\"sha256-[^\"]*\";|\\1\"$hash\";|" \
      -e "s#(docker.io/wazuh/wazuh-(manager|indexer|dashboard)):$current@#\\1:$ver@#" \
      "$aspect"
    just update-images
    echo "wazuh $current -> $ver"

# Update AI packages (Codex, Claude, OpenCode, T3 Code, Pi, Hermes, and more).
[group('dev')]
[no-exit-message]
update-ai:
    just update-flake llm-agents cliproxyapi
    just update-browser-use
    just update-e2e
    just update-hermes
    just update-learnharness

# Flake input resolution runs in the client, which needs its own GitHub token.
[private]
[no-exit-message]
[positional-arguments]
update-flake *inputs:
    #!/usr/bin/env bash
    set -euo pipefail
    token="$(gh auth token --hostname github.com)"
    export NIX_CONFIG="${NIX_CONFIG}"$'\n'"extra-access-tokens = github.com=$token"
    exec nix flake update "$@" --flake {{ flake }}

# Pin the skill repos in agents/skill-sources/{sources,bundles}.nix to their default
# branch heads and rewrite sources.lock.json. Pass owner/repo slugs to bump only
# those; other entries keep their pins. Repos no longer listed are dropped.
[group('dev')]
[no-exit-message]
[positional-arguments]
update-skills *repos:
    #!/usr/bin/env bash
    set -euo pipefail
    dir="{{ justfile_directory() }}/agents/skill-sources"
    lock="$dir/sources.lock.json"
    spec="$(nix eval --json --impure --expr "import \"$dir/sources.nix\" // import \"$dir/bundles.nix\"")"
    prefetch="$(nix build --no-link --print-out-paths nixpkgs#nix-prefetch-git)/bin/nix-prefetch-git"
    new='{}'
    for slug in $(jq -r 'keys[]' <<<"$spec"); do
      # Same order and whole-repo rule as sparseCheckout in default.nix.
      paths="$(jq -c --arg s "$slug" '.[$s] | [.[]] | if any(. == "") then [] else . end' <<<"$spec")"
      if [[ $# -gt 0 && " $* " != *" $slug "* ]]; then
        pin="$(jq -c --arg s "$slug" '.[$s] // empty' "$lock")"
        [[ -n "$pin" ]] || { echo "$slug is not locked; run just update-skills $slug" >&2; exit 1; }
        new="$(jq --arg s "$slug" --argjson pin "$pin" '.[$s] = $pin' <<<"$new")"
        continue
      fi
      url="https://github.com/$slug"
      old="$(jq -r --arg s "$slug" '.[$s].rev // "none"' "$lock")"
      rev="$(git ls-remote "$url" HEAD | cut -f1)"
      [[ -n "$rev" ]] || { echo "cannot read HEAD of $slug" >&2; exit 1; }
      hash="$("$prefetch" --quiet --url "$url" --rev "$rev" --sparse-checkout "$(jq -r 'join("\n")' <<<"$paths")" | jq -r .hash)"
      new="$(jq --arg s "$slug" --arg rev "$rev" --arg hash "$hash" --argjson paths "$paths" \
        '.[$s] = {rev: $rev, hash: $hash, paths: $paths}' <<<"$new")"
      [[ "$rev" == "$old" ]] || echo "$slug ${old:0:7} -> ${rev:0:7}"
    done
    jq -S . <<<"$new" >"$lock"

# Bump hermes-agent to its latest upstream tag and refresh the lock entry.
[group('dev')]
[no-exit-message]
update-hermes:
    #!/usr/bin/env bash
    set -euo pipefail
    latest="$(gh api repos/NousResearch/hermes-agent/releases/latest --jq .tag_name)"
    [[ -n "$latest" ]] || { echo "cannot read latest hermes-agent release" >&2; exit 1; }
    if grep -q "hermes-agent/$latest\";" flake.nix; then
      echo "hermes-agent $latest already latest"
    else
      sed -i "s|hermes-agent/[^\"]*\";|hermes-agent/$latest\";|" flake.nix
      just update-flake hermes-agent
    fi

# Bump e2e to its latest npm release and @e2e-dev/web to the version at the same
# GitHub tag: rewrites both versions and both hashes in agent/e2e/default.nix.
[group('dev')]
[no-exit-message]
update-e2e:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/agent/e2e/default.nix"
    latest="$(curl -fsS https://registry.npmjs.org/e2e/latest | jq -r .version)"
    [[ -n "$latest" ]] || { echo "cannot read latest e2e release" >&2; exit 1; }
    current="$(nix eval --raw "{{ flake }}#e2e.version")"
    if [[ "$latest" == "$current" ]]; then
      echo "e2e $current already latest"
      exit 0
    fi
    tag="e2e%40$latest"
    web="$(gh api "repos/e2e-inc/e2e/contents/packages/web/package.json?ref=$tag" --jq .content | base64 -d | jq -r .version)"
    src="$(nix store prefetch-file --name source --unpack --hash-type sha256 --json "https://github.com/e2e-inc/e2e/archive/refs/tags/$tag.tar.gz" | jq -r .hash)"
    sed -i \
      -e "/name = \"e2e\";/{n;s|version = \".*\";|version = \"$latest\";|}" \
      -e "/name = \"@e2e-dev\/web\";/{n;s|version = \".*\";|version = \"$web\";|}" \
      -e "/tag = \"e2e@/{n;s|hash = \".*\";|hash = \"$src\";|}" \
      -e "/fetcherVersion = /{n;s|hash = \".*\";|hash = \"\";|}" \
      "$aspect"
    deps="$({ nix build --no-link "{{ flake }}#e2e.pnpmDeps" 2>&1 || true; } | sed -n 's/.*got: *//p')"
    [[ -n "$deps" ]] || { echo "cannot compute e2e pnpm deps hash" >&2; exit 1; }
    sed -i "/fetcherVersion = /{n;s|hash = \".*\";|hash = \"$deps\";|}" "$aspect"
    nix build --no-link "{{ flake }}#e2e"
    echo "e2e $current -> $latest (@e2e-dev/web $web)"

# Bump browser-use to its latest upstream tag: rewrites version + source
# hash in agent/browser-use/default.nix and regenerates the vendored uv.lock.
[group('dev')]
[no-exit-message]
update-browser-use:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/agent/browser-use"
    latest="$(gh api repos/browser-use/browser-use/releases/latest --jq .tag_name)"
    [[ -n "$latest" ]] || { echo "cannot read latest browser-use release" >&2; exit 1; }
    current="$(sed -n 's/^[[:space:]]*version = "\(.*\)";$/\1/p' "$aspect/default.nix")"
    if [[ "$latest" == "$current" ]]; then
      echo "browser-use $current already latest"
      exit 0
    fi
    url="https://github.com/browser-use/browser-use/archive/refs/tags/$latest.tar.gz"
    meta="$(nix store prefetch-file --unpack --hash-type sha256 --json "$url")"
    hash="$(sed -n 's/.*"hash": *"\([^"]*\)".*/\1/p' <<<"$meta")"
    src="$(sed -n 's/.*"storePath": *"\([^"]*\)".*/\1/p' <<<"$meta")"
    sed -i "s|^[[:space:]]*version = \".*\";|  version = \"$latest\";|" "$aspect/default.nix"
    sed -i "s|hash = \"sha256-.*\";|hash = \"$hash\";|" "$aspect/default.nix"
    workdir="$(mktemp -d)"
    trap 'rm -rf "$workdir"' EXIT
    projfile="$src/pyproject.toml"
    [[ -f "$projfile" ]] || projfile="$(echo "$src"/browser-use-*/pyproject.toml)"
    cp "$projfile" "$workdir/"
    (cd "$workdir" && nix shell nixpkgs#uv -c uv lock --python 3.12)
    cp "$workdir/uv.lock" "$aspect/uv.lock"
    echo "browser-use $current -> $latest"

# Refresh Kaigen CLI and Studio versions and checksums from the vendor's
# install.sh (Linux) and studio.sh, including pins for an unchanged version.
[group('dev')]
[no-exit-message]
update-kaigen:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/desktop/kaigen-studio.nix"
    script="$(curl -fsSL https://api.kaigen3d.com/studio.sh)"
    latest="$(sed -n 's/^VERSION="\([^"]*\)"/\1/p' <<<"$script")"
    studio_sha="$(sed -n 's/^STUDIO_SHA512="\([^"]*\)"/\1/p' <<<"$script")"
    icon_sha="$(sed -n 's/^ICON_SHA512="\([^"]*\)"/\1/p' <<<"$script")"
    cli_script="$(curl -fsSL https://api.kaigen3d.com/install.sh)"
    cli_latest="$(sed -n '/^  Linux)/,/^    ;;/s/^    VERSION="\([^"]*\)"$/\1/p' <<<"$cli_script")"
    cli_sha="$(sed -n '/^  Linux)/,/^    ;;/s/^    SHA512="\([^"]*\)"$/\1/p' <<<"$cli_script")"
    [[ "$latest" =~ ^[0-9]+(\.[0-9]+)+$ && "$cli_latest" =~ ^[0-9]+(\.[0-9]+)+$ \
      && "$studio_sha" =~ ^[0-9a-f]{128}$ && "$icon_sha" =~ ^[0-9a-f]{128}$ \
      && "$cli_sha" =~ ^[0-9a-f]{128}$ ]] || { echo "cannot parse Kaigen installer versions and checksums" >&2; exit 1; }
    sed -i -E \
      -e "s|^([[:space:]]*version = )\"[^\"]*\";|\1\"$latest\";|" \
      -e "s|^([[:space:]]*cliVersion = )\"[^\"]*\";|\1\"$cli_latest\";|" \
      -e "s|^([[:space:]]*cliSha512 = )\"[^\"]*\";|\1\"$cli_sha\";|" \
      -e "s|^([[:space:]]*studioSha512 = )\"[^\"]*\";|\1\"$studio_sha\";|" \
      -e "s|^([[:space:]]*iconSha512 = )\"[^\"]*\";|\1\"$icon_sha\";|" \
      "$aspect"
    echo "refreshed kaigen $cli_latest and kaigen-studio $latest release pins"

# Bump the CachyOS-signed Easy Anti-Cheat boot chain to what the CachyOS repo
# serves now: rewrites easy-anti-cheat/sources.json from the repo database.
[group('dev')]
[no-exit-message]
update-eac:
    #!/usr/bin/env bash
    set -euo pipefail
    sources="{{ justfile_directory() }}/modules/aspects/integration/easy-anti-cheat/sources.json"
    db="$(mktemp)"
    trap 'rm -f "$db"' EXIT
    curl -fsSL -o "$db" https://mirror.cachyos.org/repo/x86_64/cachyos/cachyos.db
    updated="$(cat "$sources")"
    for name in $(jq -r 'keys[]' "$sources"); do
      desc="$(tar --zstd -tf "$db" | grep -E "^$name-[^-]+-[^-]+/desc$")"
      field() { tar --zstd -xOf "$db" "$desc" | sed -n "/^%$1%$/{n;p}"; }
      version="$(field VERSION)"
      file="$(field FILENAME)"
      hash="sha256-$(field SHA256SUM | xxd -r -p | base64)"
      updated="$(jq --arg n "$name" --arg v "$version" --arg f "$file" --arg h "$hash" \
        '.[$n] = {version: $v, file: $f, hash: $h}' <<<"$updated")"
    done
    if [[ "$updated" == "$(jq . "$sources")" ]]; then
      echo "CachyOS EAC boot chain already latest"
      exit 0
    fi
    printf '%s\n' "$updated" > "$sources"
    jq -r 'to_entries[] | "\(.key) \(.value.version)"' "$sources"

# Bump osu-tachyon to the latest tachyon stream tag: rewrites version, tag URL
# and AppImage hash in desktop/osu-lazer.nix. (Stable osu-lazer tracks nixpkgs.)
[group('dev')]
[no-exit-message]
update-osu:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/desktop/osu-lazer.nix"
    latest="$(gh api repos/ppy/osu/releases --jq '[.[] | select(.prerelease)][0].tag_name')"
    [[ -n "$latest" ]] || { echo "cannot read latest osu tachyon release" >&2; exit 1; }
    ver="${latest%-tachyon}"
    current="$(sed -n 's/^[[:space:]]*version = "\(.*\)";$/\1/p' "$aspect")"
    if [[ "$ver" == "$current" ]]; then
      echo "osu-tachyon $current already latest"
      exit 0
    fi
    meta="$(nix store prefetch-file --json "https://github.com/ppy/osu/releases/download/$latest/osu.AppImage")"
    hash="$(sed -n 's/.*"hash": *"\([^"]*\)".*/\1/p' <<<"$meta")"
    sed -i "s|version = \".*\";|version = \"$ver\";|" "$aspect"
    sed -i "s|releases/download/[^\"]*/osu.AppImage|releases/download/$latest/osu.AppImage|" "$aspect"
    sed -i "s|hash = \"sha256-.*\";|hash = \"$hash\";|" "$aspect"
    echo "osu-tachyon $current -> $ver"

# Bump LearnHarness to its latest upstream release: rewrites version + AppImage
# hash in desktop/learnharness.nix. (URL and artifact name interpolate version.)
[group('dev')]
[no-exit-message]
update-learnharness:
    #!/usr/bin/env bash
    set -euo pipefail
    aspect="{{ justfile_directory() }}/modules/aspects/desktop/learnharness.nix"
    latest="$(gh api repos/amosblomqvist/learnharness/releases/latest --jq .tag_name)"
    [[ -n "$latest" ]] || { echo "cannot read latest learnharness release" >&2; exit 1; }
    ver="${latest#v}"
    current="$(sed -n 's/^[[:space:]]*version = "\(.*\)";$/\1/p' "$aspect")"
    if [[ "$ver" == "$current" ]]; then
      echo "learnharness $current already latest"
      exit 0
    fi
    meta="$(nix store prefetch-file --json "https://github.com/amosblomqvist/learnharness/releases/download/v${ver}/LearnHarness-${ver}-x86_64.AppImage")"
    hash="$(sed -n 's/.*"hash": *"\([^"]*\)".*/\1/p' <<<"$meta")"
    sed -i "s|version = \".*\";|version = \"$ver\";|" "$aspect"
    sed -i "s|hash = \"sha256-.*\";|hash = \"$hash\";|" "$aspect"
    echo "learnharness $current -> $ver"

[group('dev')]
[no-exit-message]
repl:
    nix repl {{ flake }}

[group('dev')]
[no-exit-message]
repl-host host=`hostname -s`:
    nix repl {{ flake }}#nixosConfigurations.{{ host }}

[group('dev')]
[no-exit-message]
dev name="default":
    nix develop {{ flake }}#{{ name }}

[group('dev')]
[no-exit-message]
history:
    nix profile history --profile /nix/var/nix/profiles/system

# ------------------------------------------------------------------------------
# utils
# ------------------------------------------------------------------------------

alias fix := repair

[group('utils')]
[no-exit-message]
clean:
    {{ elevate }} nix profile wipe-history --profile /nix/var/nix/profiles/system --older-than 7d

[group('utils')]
[no-exit-message]
gc:
    {{ elevate }} nix-collect-garbage --delete-older-than 7d
    {{ elevate }} nix store optimise

[group('utils')]
[no-exit-message]
gcroot:
    ls -al /nix/var/nix/gcroots/auto/

[group('utils')]
[no-exit-message]
verify-store:
    {{ elevate }} nix store verify --all

[group('utils')]
[no-exit-message]
repair *paths:
    {{ elevate }} nix store repair {{ paths }}
