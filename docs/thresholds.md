# Why these thresholds

These are choices made for one small homelab, not standards. Adjust them to your own scrape
interval and tolerance. The tests pin each `for` duration just before, at, and just after it, and
each numeric threshold at its boundary (no certificate case sits just above 21 days).

| Rule | for | Severity | Threshold | Why |
|---|---|---|---|---|
| CoreServiceDown | 2m | critical | - | A core service (DNS, reverse proxy) takes everything else down: alert fast, but not on one failed probe. |
| ServiceDown | 3m | critical | - | A service behind the proxy: a little more patience, since a restart is common. |
| HostUnreachable | 3m | critical | - | A host that stops answering ping for three minutes is not a blip. |
| TcpServiceDown | 3m | warning | - | A non-core TCP service: worth knowing, not worth waking someone. |
| ExporterDown | 5m | warning | - | A failing scrape means blind spots, not an outage. |
| GuestDown | 5m | warning | - | Only guests set to start at boot; leaves room for a planned reboot. |
| StorageAlmostFull | 15m | warning | 0.85 | Time to act before the storage is full; 15 minutes ignores short peaks. Strict `>`: exactly 85 % does not fire. |
| LxcDiskAlmostFull | 15m | warning | 0.85 | Same reasoning for a container disk. |
| HostDiskAlmostFull | 15m | warning | 0.85 | Same reasoning for a host filesystem. |
| HostMemoryHigh | 15m | warning | 0.90 | Linux uses spare memory for caches that can be reclaimed: only sustained pressure on `MemAvailable` matters. |
| CertExpiringSoon | 1h | warning | 21 | Three weeks leave time to renew by hand if automation failed. |
| GuestNotBackedUp | 1h | warning | - | A guest in no backup job; the delay avoids noise right after creating one. |
| SwitchUplinkPortDown | 2m | critical | - | Losing an uplink cuts a segment; any status other than "up" counts. |

The Threshold column is a token that must appear in the rule expression; "-" means the rule has no numeric threshold.
