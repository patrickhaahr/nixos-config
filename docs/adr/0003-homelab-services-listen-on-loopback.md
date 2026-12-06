# Homelab services listen on loopback behind nginx

zaza's web services bind to loopback and nginx terminates TLS for `*.zaza.haahr.me` (tailnet-only names; each homelab host gets its own `*.<host>.haahr.me` wildcard through `homelab.domain`, because a wildcard covers only one label), so no service handles certificates. Only nginx (80/443), the Wazuh agent ports (1514/1515) and the harmonia binary cache (tailnet interface only) are reachable from outside the host.

- A service may keep a name it had before the move to NixOS (a kept URL, e.g. `vault.haahr.me`), because apps, git remotes and WebAuthn registrations are bound to it. `homelab-proxy` adds every `*.haahr.me` vhost outside the host's `homelab.domain` to the host certificate as an extra name, so a kept URL needs only its vhost.
- `homelab-proxy` re-declares the `virtualHosts` submodule option; NixOS merges a re-declared submodule into the upstream one, so every vhost on the host defaults to the wildcard cert and the HTTPS redirect.
- The ACME DNS-01 challenge waits a fixed time instead of checking propagation: the router hijacks all port-53 traffic to AdGuard, whose cache never sees the fresh TXT record, so propagation checks time out.
- T3 Code keeps Tailscale Serve off: `--tailscale-serve` binds port 443 on the tailnet IP, where nginx already listens.
- Containers listen on all interfaces inside their network namespace but publish their web port only on `127.0.0.1`, so nginx is still the only way in.
- Wazuh runs upstream's dashboard config with server TLS off, because nginx terminates TLS in front of it.
- LibreSpeed's backend binds to `127.0.0.1`, because nginx proxies `/backend/` to it.
- SearXNG drops the default extra uwsgi `http = ":8080"` listener, which collides with Hermes' signal-cli; nginx talks to the uwsgi socket.
- Loki's frontend address and ring instance address are pinned to `127.0.0.1`: the querier dials the frontend at its advertised address, which defaults to the LAN IP and misses the loopback gRPC listener.
- Hermes' dashboard backend accepts only its bound host or `public_url`, so `public_url` names the nginx vhost.
- OpenHome's MCP adapter answers only the Host names in `allowedHosts`, so `homelab-openhome` lists the vhost name; the adapter then rejects its own loopback name, and every client goes through nginx. The Dashboard has no login, so its location admits only LAN, tailnet and loopback clients through `homelab.privateClientsOnly`. `/api/` and `/mcp` stay open to any client that holds the API key, as the mobile app and Hermes need.
- The media host (the pi now, lili from #57) opens NFS (TCP 2049) on `tailscale0` only and exports only the media tree, NFSv4 only and read-only, to zaza and nika by MagicDNS name. Every client mounts it through `homelab-media` as an on-demand `softerr` automount. The share is read-only, so a timed-out read corrupts nothing, and a vanished media host fails reads after about 30 s instead of blocking: a `hard` mount froze zaza's shutdown when the pi went offline. A consumer that must tell an offline library from an empty one checks `homelab.media.sentinel` itself.
