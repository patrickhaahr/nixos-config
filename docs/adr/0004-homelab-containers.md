# Homelab containers and their lifecycle

Software nixpkgs lacks runs as podman containers, whose lifecycle needs more than `virtualisation.oci-containers` provides.

- `oci-containers` joins containers to a network but never creates one, so `homelab-podman` creates each network as a unit with no `RemainAfterExit`: auto-prune can delete a network while its containers are down, so every container start re-checks it. The module carries a `key` because several homelab aspects import it and the key deduplicates it.
- Weekly auto-prune runs with `--all`, because digest bumps leave the previous image behind; it drops every image no container uses and leaves volumes untouched.
- Wazuh 5 keeps its CA and certificates under `/var/lib/wazuh`. The setup unit generates them only on first use so enrolled agents keep trusting the same CA.
- Each Wazuh container reads its own SOPS-rendered credentials file. The manager and dashboard share the WUI password, while each uses a separate indexer account.
- Wazuh 5.0.0 treats two consecutive five-second status timeouts as a dead manager. During heavy disk I/O, all seven daemons were still running at shutdown. We give each probe 30 seconds and log failures. The manager still restarts on two confirmed failures. Drop the entrypoint patch when the image supports a configurable timeout and reports the failure reason.
- zaza's `nvidia` aspect enables the NVIDIA container toolkit, because its CDI spec is what lets a container take the GPU (`--device nvidia.com/gpu=all`).
