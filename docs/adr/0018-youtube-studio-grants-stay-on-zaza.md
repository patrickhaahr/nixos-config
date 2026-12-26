# Executor gets a separate key for YouTube Studio on Zaza

The private YouTube Studio app can manage both connected channels. Executor Apps v2 may contact exactly one additional origin, `https://yt-studio.zaza.haahr.me`. Any v2 app can reach that origin, so the service checks a bearer key even on the private network. Keep the global private fetch switch off.

The gateway runs the pinned Blood server as a single child. This preserves the channel checks and OAuth cache used by the local stdio client. The HTTP SDK handles negotiation on a Unix socket shared with nginx. Executor falls back to MCP 2025-11-25 when discovery returns HTTP 400. Run the transport check when upgrading either SDK. A busy response means the request was never sent. After a lost response, check YouTube or the upload receipt before repeating a change.

## Operations

- Build on Nika. The flake pins the local Git checkout until it has an upstream. After committing a server change, run `nix flake update yt-studio-mcp` in the Nix configuration and verify Zaza. Its system closure keeps the pinned source available in the private cache.
- Run `nix build .#yt-studio-vm-test --no-link -L` on x86-64 Linux after changing credential handling, the service sandbox or upload recovery. A disposable VM uses a local HTTPS fixture and synthetic grants to check an interrupted upload across two service restarts.
- Keep the two grant files under `~/.config/yt-studio-mcp` and the separate random bearer key in `~/.config/yt-studio-mcp-executor.key` for `ph` on Zaza. The directory needs mode 0700 and each file needs 0600. Nix stores only their paths. After renewing an alias on Nika, copy that JSON file over SSH, verify its mode and restart `yt-studio-mcp.service`. Systemd loads the files at startup. Removing a local alias alone leaves Zaza’s copy active.
- Deploy the three files under `modules/aspects/homelab/yt-studio/executor` to the existing private Executor app. Link the `studio` user account in Executor with the separate key. Whoever holds that key has the full channel grants. Rotate it on both hosts and relink after any unintended disclosure.
- Stage media in `/srv/yt-studio` as `ph` with group `yt-studio-mcp` and mode 0640. Give the tool a relative filename. Keep uploads and retries on their original server. Zaza keeps receipts under `/var/lib/yt-studio-mcp`, independently of Nika.
