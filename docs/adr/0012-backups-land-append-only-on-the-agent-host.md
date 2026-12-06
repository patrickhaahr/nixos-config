# Backups land append-only on the agent host

zaza holds the homelab's backups even though Hermes, the agent, runs there as a sudoer. The design assumes zaza can be compromised and limits what that costs: an attacker on zaza can stop new backups and read the encrypted blobs, but cannot decrypt, delete or rewrite them.

- **Append-only server:** `homelab-backup-server` runs restic's rest-server with `--append-only` and `--private-repos`, listening on loopback behind nginx (ADR 0003), reachable only from LAN and tailnet clients. Each client authenticates with its own rest-server user from a sops-managed htpasswd file, and can only reach the repository named after that user. nginx adds no auth of its own, because rest-server must see the user name.
- **Keys stay off zaza:** every repository has its own restic password. A client's password lives in that client's sops file and in `secrets/nika.yaml`; every password is also in the ph-only `secrets/recovery.yaml`. zaza holds only the htpasswd hashes and, once it backs itself up, its own repository's password.
- **Clients:** a host imports `homelab-backup-client` and lists its `homelab.backup.paths`; a nightly restic job backs them up into the repository named after the host, with its password and rest-server login from its own sops file (`restic_password`, `restic_rest_env`).
- **Prune from nika:** append-only forbids deletes for every rest-server user, so forgetting and pruning snapshots happens from nika, which holds every password (#49), and does not go through rest-server.
- **Second copy:** nika also copies every repository to a second location (#49), so losing zaza's disk loses no history.
- **Storage:** repositories live under `/mnt/backup/repos` on zaza's encrypted backup partition (`data-disks`). The server requires the mount and never creates its directory on the root disk: the `restic` user's home is moved off the partition, and a oneshot ordered after the mount creates `repos`. `/mnt/backup` itself stays root-owned for the SSH chroot #49 needs. The `backup-server` evaluation check asserts all of this.

## Known gap

The owner accepted this gap: Hermes's key on zaza can log in as ph on nika, and ph's age key there decrypts every backup password. A compromised zaza can therefore reach the keys through nika. Closing it would mean removing Hermes's access to ph on nika.
