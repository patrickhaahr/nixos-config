# lili keeps all state on the HDD and fails closed without it

lili's boot stick is a disposable boot drive: every piece of state lives on the encrypted 4TB HDD. A stateful service on lili never starts without the HDD, and never starts on the HDD before its state has been moved there, so a missing disk or an early deploy can't create fresh, empty state that later shadows the real data.

- **Unlock:** `lili-hardware` declares the HDD as the `hdd` partition of `data-disks` (ADR 0012's storage aspect): crypttab after boot, never initrd, with the sops keyfile `hdd_disk_key` from `secrets/lili.yaml`, `nofail` and a 15 s device timeout, mounted at `/mnt/hdd`. The partition keeps the pi's filesystem and is found by its GPT partition label `lili-hdd`; #54 adds the keyfile as a keyslot from its exact bytes and keeps the owner's passphrase as the recovery slot. lili boots with SSH and tailscale whether the HDD unlocks or not.
- **State binds:** a service keeps its default state directory, so `homelab-*` aspects stay host-agnostic. `lili-hardware` adds one `dataDisks.state.<service>` entry per service (`disk`, plus `path` and `units` when they differ from `/var/lib/<service>` and `<service>.service`). `data-disks` bind-mounts `/mnt/hdd/state/<service>` onto `path`, `nofail` and requiring the HDD mount. It never creates `/mnt/hdd/state/<service>` itself: the rehearsal rsync (#54) and the cutover (#60) do, and a missing source fails the bind and with it the service.
- **Fail closed:** every listed unit requires its bind mount (`RequiresMountsFor`) and the `data-disks-state-<service>` gate, and has `ConditionPathExists=<path>/.migrated`, the migrated marker. Without the HDD the units fail on the missing mount. With the HDD but no marker they are skipped, so a deploy before the data moves succeeds with every stateful service down. #60 sets each marker only after the service's state and ownership are in place. List every unit that touches the state, including database setup and secret-generation units.
- **Immutable mountpoints:** `data-disks-lock-*` units make the empty HDD mountpoint and every bind target immutable (`chattr +i`) before their mounts, so nothing writes onto the stick while the HDD is missing. On such a boot `systemd-tmpfiles-setup` fails on rules under state paths; that is expected and leaves the stick untouched.
- **tmpfiles:** bind mounts are ordered before `systemd-tmpfiles-setup`, and the gate re-runs `systemd-tmpfiles --create --prefix=<path>` once the marker exists, so rules under a state path also apply when the HDD comes up late.
- **Users:** every user that owns state has a fixed uid and gid, so reinstalling the stick never changes ownership on the HDD. A unit listed in `dataDisks.state` may not run as a dynamic user. #60 chowns each moved state tree to its service user before setting its marker.

  | uid / gid | user | owns |
  |---|---|---|
  | 1000 | ph, with its own group `ph` | everything on the HDD today: `/mnt/hdd/media` and `/mnt/hdd/private` (Immich upload and external libraries, archives), as 1000:1000 was the pi's `ph` |
  | 1001 | hermes | nothing on the HDD; it must never be 1000, or the agent would own every private photo |
  | 71 | postgres | `/var/lib/postgresql` (nixpkgs' reserved id) |
  | 274, 275 | sonarr, radarr | their state (nixpkgs' reserved ids) |
  | 900 | git (Forgejo) | `/var/lib/forgejo` |
  | 901 | immich | `/var/lib/immich` |
  | 902 | qbittorrent | `/var/lib/qBittorrent`, bound from `state/qbittorrent` |
  | 903 | prowlarr | `/var/lib/prowlarr` |
  | 904 | bazarr | `/var/lib/bazarr` |
  | 905 | seerr | `/var/lib/seerr` |
  | 906 | openhome | openhome's databases |
  | 907 | redis-immich | `/var/lib/redis-immich` |
  | 910 (gid) | media | shared group of qBittorrent and the ARR services |

  The 900 block sits below NixOS's dynamic system ids, which count down from 999. Each service ticket sets its row; a service that needs a new user takes the next free id here.
- **Forgejo's layout:** `homelab-forgejo` keeps the rootless container's layout under `/var/lib/forgejo`, so #60 copies the pi's `forgejo_forgejo-data` volume as it is and chowns it to `git` (900:900): `APP_DATA_PATH` is the state root (`jwt/`, `ssh/`, `indexers/`, `queues/`, `packages/`, `home/`), repositories and LFS sit under `git/`, the SQLite database, sessions, avatars and attachments under `data/`, and the generated `app.ini` under `custom/conf/`. The units are `forgejo` and `forgejo-secrets`. Before the final copy run `forgejo manager flush-queues` on the pi; after the first start on lili run `forgejo doctor check --all`.
- **Exporter:** `homelab-node-exporter` runs node exporter on loopback behind the `node-exporter.<domain>` vhost with `homelab.privateClientsOnly`; zaza's `homelab-prometheus` imports the same aspect.
- **Checks:** `data-disks` asserts that each state bind is a `nofail` bind requiring its disk's mount; that each listed unit exists, requires its mount and marker, and runs with fixed ids; and that no other service keeps a `StateDirectory` under a state path without the marker. `lili-wiring` asserts that `hermes` is not uid 1000, that uid and gid 1000 map to `ph` alone and that `ph:ph` owns the HDD's root. The `data-disks-vm` NixOS test boots a dummy stateful service without the disk (it stays down and writes nothing), with the disk but no marker (still down), and with both (it starts and writes onto the disk).
- **Media tree:** `/mnt/hdd/media` is not state and has no marker: it is the pi's tree, already on the HDD. `homelab-media-host` makes it and its library directories setgid `media` (2775) without changing their owner, and re-applies that whenever the HDD mounts. qBittorrent runs as `qbittorrent:media` with `UMask=0002`, so what it writes is group-writable for the ARR services and world-readable for Jellyfin over NFS. #60 gives the existing files to the group once (`chgrp -R media`, `chmod -R g+w`, setgid on directories); their owner stays `ph`.
- **qBittorrent's settings** are not state either: `qBittorrent.conf` is rewritten from `serverConfig` at every start, so a change made in the web UI lasts until the next restart. The web UI login comes from `secrets/lili-qbittorrent.yaml` as systemd credentials and is substituted into the rewritten file, which sits in a `0700` profile directory.
