# Hermes profiles and secrets

Hermes gateway secrets live in sops-rendered files (the gateway env in `$HERMES_HOME/.env`, the OpenHome and Jellyfin API keys each in their own file), never in plaintext in the repo or the Nix store; `config.yaml` references them as `${VAR}`, which Hermes expands at load time.

- Named profiles load their own `config.yaml` and `.env`, not the shared ones. A setting made through Home Manager reaches only the shared profile, so activation enables plugins in every profile's `config.yaml` and copies the sops OpenHome API key into the `.env` of each profile whose config references it; without the copy, `${OPENHOME_API_KEY}` in a profile's MCP header expands empty and the call fails with 401.
- `profile_routes` are read literally. Activation resolves Signal group and sender placeholders from the sops `.env` after the upstream config merge. The uwu sender must be the one allowed user other than the home channel.
- On zaza, activation seeds missing settings in the weak and uwu profiles before enabling plugins and provisioning uwu's OpenHome key. Itslearning requires an existing `MCP_ITSLEARNING_API_KEY` in `~/.hermes/profiles/weak/.env`. Activation never copies that key.
- The weak sender route requires exactly one approved Signal UUID in `~/.hermes/profiles/weak/platforms/pairing/signal-approved.json`. Activation reads the file locally and resets the route to an unmatched placeholder if the file is absent, unreadable, malformed or ambiguous. Pairing changes take effect on the next activation. Routing grants no global Signal access.
- Only the shared default profile owns the Signal adapter; named profiles are targets of routes, so activation strips `SIGNAL_HTTP_URL` and `SIGNAL_ACCOUNT` from every named profile's `.env`. The gateway reads every profile's `.env` at boot, and a profile pointing at an account signal-cli lacks fails its contact refresh and home-channel notice.
- `skills.external_dirs` is seeded empty so the default profile carries only its local orchestration skills; specialist profiles own domain skills.
- Unauthorized Signal DMs are dropped silently: no pairing codes or decline messages go to unknown users.

## Zaza browser and guest profiles

The personal and homelab profiles share Ardia cookies, tabs and REPL state. Their `ardia_repl` plugin checks the active profile before every dispatch. Hermes retired the backend selector. Its browser_exec tool depends on browser-harness, which the Nix environment excludes. Every profile disables that toolset. Agent-browser uses a disposable session for tasks that can proceed without a login.

A Signal group includes an external user. Matching the external sender by `user_id` takes precedence over a group route and prevents a group message from selecting a trusted profile. Each sender also has a matching Signal DM chat route so the shared gateway can deliver existing reminders. The owner and the `uwu` sender can issue administrative slash commands in direct messages, which includes commands that act on the shared gateway. Only the owner can in groups. The shared gateway still owns transport, model credentials and configured MCP integrations.

The owner accepts shared host access for `weak` and `uwu`. Both use the local terminal as `hermes`. Each uses agent-browser with its profile name as the session and disables Ardia. These choices separate browser state by convention only. Either profile can run host commands and access files and credentials available to the same OS user.

The guest-seerr plugin checks the current Signal actor against the profile sender route. It decrypts only the Seerr field from the homelab runtime file for each Seerr operation. Both guests can request movies. Only uwu can request series, with explicit seasons or all regular seasons. All uwu calls select Eda (user 2) and writes verify that identity and reject administrator permissions. Weak uses the existing API key identity. Writes require an explicit Signal command and an unambiguous title or TMDB ID. These checks govern the plugin alone.

External profiles use profile_cron for their own scheduled prompts. The tool pins delivery to the verified Signal DM and excludes host scripts, work directories and tool overrides. Editing the schedule preserves an existing script. Replacing the prompt converts it to an agent task. Scheduled turns cannot use this tool. Both profiles use the gateway’s Codex image provider and share its usage allowance.
