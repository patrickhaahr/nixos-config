# Grafana alerts through ntfy, with an external dead man's switch

Homelab alerts reach the owner's phone without a third-party push service, and a dead zaza still raises an alarm.

- **Push:** zaza runs ntfy (`homelab-alerting`) on loopback behind `ntfy.zaza.haahr.me`, which admits only tailnet and loopback clients, not the LAN. The owner's Android app subscribes to the `homelab` topic over tailscale. The topic needs no auth, because only tailnet devices reach it.
- **Rules and routing:** Grafana alerting, not Alertmanager, evaluates rules and sends every notification to one contact point. That contact point is Grafana's built-in webhook, posting to ntfy on loopback with ntfy's built-in `grafana` template (`?template=grafana`), at high priority and at most 10 alerts per message. The `grafana-to-ntfy` bridge the plan first named is unnecessary: the template renders the same title and message the bridge forwarded. Provisioned rules (#69) reference the Prometheus datasource by its fixed `uid`, `prometheus`.
- **Dead man's switch:** anything running on zaza cannot report zaza's own death, so healthchecks.io watches from outside. A systemd timer pings the check every 5 minutes from a sops-held URL, and healthchecks.io alerts the owner when the pings stop.
- The `alerting` evaluation check asserts that ntfy listens on loopback, that its vhost is tailnet-only and that the Prometheus datasource keeps its `uid`.
