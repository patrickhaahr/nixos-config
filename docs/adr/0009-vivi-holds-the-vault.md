# vivi holds the vault

vivi, the Raspberry Pi 4, runs Vaultwarden and the DNS-over-HTTPS front for AdGuard, and nothing that runs agents. The password vault stays reachable while the larger hosts reboot, sleep or migrate, and no agent key is authorized on vivi.

- vivi trusts only ph's key; the Hermes host key is not authorized there and Hermes has no `Host vivi` entry, because passwordless sudo on vivi would hand an agent the vault.
- Vaultwarden serves its kept URL `vault.haahr.me` (ADR 0003), because passkeys and WebAuthn are bound to the domain they were enrolled under. The vault moved from the old Raspberry Pi OS box by copying its data directory (`db.sqlite3`, `rsa_key.pem`), not by export, so two-factor settings and device sessions survived.
- The DoH front serves its kept URL `dns.haahr.me` (ADR 0003) next to `dns.vivi.haahr.me`, with an explicit Cloudflare record pointing at vivi because the `*.haahr.me` wildcard answers with the old box.
- The DoH front logs nothing, because GET requests carry the DNS query in the URL, and accepts only private and tailnet addresses.
- vivi runs from an SD card, so Vaultwarden writes its consistent SQLite copy to `/var/backup/vaultwarden` and that directory, not the live database, is what gets backed up off the host.
- vivi runs the node exporter on loopback behind `node-exporter.vivi.haahr.me` with `homelab.privateClientsOnly`, so zaza's Prometheus scrapes it like every other host (ADR 0013): read-only metrics, no login and no account.
- ADR 0012's Known gap reaches the vault: an agent on zaza can log in as ph on nika and, from nika, decrypt the vault's backup held on zaza and use ph's vivi key to become root on vivi. The owner accepts this; vivi itself has no agent account and authorizes no agent key.
