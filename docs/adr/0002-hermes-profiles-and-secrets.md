# Hermes profiles and secrets

Hermes gateway secrets live in sops-rendered files (the gateway env in `$HERMES_HOME/.env`, the OpenHome and Jellyfin API keys each in their own file), never in plaintext in the repo or the Nix store; `config.yaml` references them as `${VAR}`, which Hermes expands at load time.

- Named profiles load their own `config.yaml` and `.env`, not the shared ones. A setting made through Home Manager reaches only the shared profile, so activation enables plugins in every profile's `config.yaml` and copies the sops OpenHome API key into the `.env` of each profile whose config references it; without the copy, `${OPENHOME_API_KEY}` in a profile's MCP header expands empty and the call fails with 401.
- `profile_routes` are read literally. Activation resolves Signal group and sender placeholders from the sops `.env` after the upstream config merge. The uwu sender must be the one allowed user other than the home channel.
- On zaza, activation seeds missing settings in the weak and uwu profiles before enabling plugins and provisioning uwu's OpenHome key. Itslearning requires an existing `MCP_ITSLEARNING_API_KEY` in `~/.hermes/profiles/weak/.env`. Activation never copies that key.
- The weak sender route requires exactly one approved Signal UUID in `~/.hermes/profiles/weak/platforms/pairing/signal-approved.json`. Activation reads the file locally and resets the route to an unmatched placeholder if the file is absent, unreadable, malformed or ambiguous. Pairing changes take effect on the next activation. Routing grants no global Signal access.
- Only the shared default profile owns the Signal adapter; named profiles are targets of routes, so activation strips `SIGNAL_HTTP_URL` and `SIGNAL_ACCOUNT` from every named profile's `.env`. The gateway reads every profile's `.env` at boot, and a profile pointing at an account signal-cli lacks fails its contact refresh and home-channel notice.
- `skills.external_dirs` is seeded empty so the default profile carries only its local orchestration skills; specialist profiles own domain skills.
- Unauthorized Signal DMs are dropped silently: no pairing codes or decline messages go to unknown users.

## Zaza browser and sandbox boundaries

The personal and homelab profiles share Ardia cookies, tabs and REPL state. Their `ardia_repl` plugin checks the active profile before every dispatch. Hermes retired the backend selector. Its browser_exec tool depends on browser-harness, which the Nix environment excludes. Every profile disables that toolset. Agent-browser uses a disposable session for tasks that can proceed without a login.

A Signal group includes an external user. Matching the external sender by `user_id` takes precedence over a group route and prevents a group message from selecting a trusted profile. Each sender also has a matching Signal DM chat route so the shared gateway can deliver existing reminders. Only the owner can issue administrative slash commands. The shared gateway still owns transport, model credentials and configured MCP integrations.

For `weak` and `uwu`, activation reapplies the sandbox policy to existing files. Shell, file and Python operations run in disposable rootless Podman containers without a network interface to the host or a host working directory. Hermes still stages each profile’s own skills and attachment caches read-only. Disable host browser, GUI, delegation, skill editing, connections and unrestricted job management for these profiles. Keep Podman’s socket on the gateway side because the gateway’s `NoNewPrivileges` prevents direct user namespace setup. A container startup failure must leave the external profile without shell access.

The external profiles expose agent_browser through the terminal toolset. Each call uses the current terminal sandbox. Chromium reaches a host HTTP proxy through a read-only socket mount. The proxy uses public DNS and systemd blocks loopback, private, link-local, carrier-grade NAT and IPv6 destinations. Any process in the sandbox can use that proxy for public traffic. The gateway retains the Podman socket and Ardia session.

Zaza uses ext4, where the Podman overlay cannot enforce the requested per-container disk quota. External containers use a read-only root and Hermes’s size-limited temporary filesystems for writable storage. Disable container log storage and Podman’s automatic writable mounts. The gateway still owns chat records and attachment caches.

External profiles use profile_cron for their own scheduled prompts. The tool pins delivery to the verified Signal DM and excludes host scripts, work directories and tool overrides. Editing the schedule preserves an existing script. Replacing the prompt converts it to an agent task. Scheduled turns cannot use this tool. Both profiles use the gateway’s Codex image provider and share its usage allowance.
