# lili runs services for an unprivileged Hermes

lili, the Raspberry Pi 5 that replaces the old `pi`, runs the homelab's data-holding services as native NixOS services. Hermes can log in to inspect it and can never read the secrets that unlock or back up that data.

- Hermes logs in as `hermes`, a user outside `wheel` with no sudo rule. root-only sops secrets (the HDD key, the restic passwords) stay unreadable to it, because Hermes on zaza and nika is otherwise a sudoer (`identity-hermes`). Hermes's `Host lili` entry names that user and Hermes's existing hosts key.
- ph logs in as `ph` with the key vivi trusts and has passwordless sudo. Hermes's hosts key is not authorized for ph on lili.
- `secrets/lili.yaml` is encrypted to ph and lili's host key only, never zaza's, so the agent host cannot decrypt lili's secrets. An evaluation check (`lili-wiring`) asserts the rule and the file's recipients, that `sops.useSystemdActivation` is false (the HDD key is decrypted in the activation script), and that `hermes` is neither in `wheel` nor trusting any key but Hermes's.
- lili's SSH host key is generated before flashing and injected onto the boot stick; the Nix store and git never hold it. The private half is kept in the ph-only `secrets/recovery.yaml`, and its age recipient in `.sops.yaml` lets `secrets/lili.yaml` exist before lili boots.
- lili does not accept tailscale's subnet routes (`--accept-routes=false`). On the old pi, accepting the route to its own LAN sent LAN replies through tailscale and broke SSH.
- lili takes its packages from the nixos-raspberrypi builder's nixpkgs, older than the main pin, and imports `raspberry-pi-5.page-size-16k` because jemalloc users such as Immich's Redis crash on the bcm2712 kernel's 16K pages without it.
- The boot stick image is built on nika and pushed to zaza's binary cache (`binary-cache`); lili substitutes from it.
