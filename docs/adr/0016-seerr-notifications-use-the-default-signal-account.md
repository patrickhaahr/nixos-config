# Seerr notifications use the default Signal account

Zaza's `homelab-seerr-signal` accepts private HTTPS POSTs at
`https://seerr-signal.zaza.haahr.me/webhook`. Configure Seerr's webhook agent
with Authorization `Bearer <token>`, only MEDIA_AUTO_APPROVED, MEDIA_APPROVED
and MEDIA_AVAILABLE, and this JSON template.

```json
{"notification_type":"{{notification_type}}","request_id":"{{request_id}}"}
```

Homelab provisions `/var/lib/seerr-signal-credentials/config` on zaza as root, mode
0600 in a root-only 0700 directory, before service start. Systemd loads it as a credential. Absence skips
startup. Start the unit after first provisioning and restart it after rotation.
The JSON object contains these fields.

- `token` is a random bearer secret without the prefix.
- `seerrKey` can read both users' requests and media details on lili.
- `jellyfinKey` can read the local library and episodes.
- `account` is the default Hermes Signal account string.
- `patrick` and `eda` each contain `requester` (positive integer Seerr user ID)
  and `dm` (Signal ACI UUID from the default and uwu DM routes respectively).
  When Patrick owns the sender account, use the literal string `noteToSelf`
  for `patrick.dm` to send a sync message without a recipient list. Eda
  always requires a UUID. Verify both pairs independently when provisioning.
  Requester IDs must be distinct, as must any configured ACIs. Shared Seerr identities cannot distinguish callers.

Only a fresh Seerr request lookup selects a recipient. The worker calls the
existing loopback signal-cli daemon directly. It never enumerates past requests.
SQLite retains one row per request and phase across restarts. Retries back off
from 30 seconds to 15 minutes and expire six hours after webhook receipt.
Ready waits for Seerr status 5 on the request and every requested TV season.
Status 2 retries. It also needs a unique Jellyfin match by TMDB ID and type, with
at least one physical episode per requested season for TV. The link opens the movie or series. A lost Signal acknowledgement
or a crash between sending and recording success can cause a repeat.

From `modules/aspects/homelab/seerr-signal`, run `python3 -B -m unittest -v`
and `python3 -B test_notify.py | python3 -B notify.py --dry-run`. The latter
uses synthetic input only and has no network or queue access.
