# Label contract

The rules do not scrape anything. They expect series that carry the labels below. Your collection
configuration must produce them, or a rule stays silent. Each rule that reads a label is listed.

| Label | Meaning | Read by |
|---|---|---|
| `role` | `core` marks the services everything else depends on | CoreServiceDown, TcpServiceDown |
| `via` | `proxy` marks services probed through a reverse proxy | ServiceDown |
| `job` | the probe or exporter job: `blackbox_icmp`, `blackbox_tcp`, `snmp_switch` | HostUnreachable, TcpServiceDown, ExporterDown, SwitchUplinkPortDown |
| `name` | a human name for the target | CoreServiceDown, HostUnreachable, TcpServiceDown, HostDiskAlmostFull, HostMemoryHigh, SwitchUplinkPortDown |
| `instance` | the scrape target | ServiceDown, HostUnreachable, TcpServiceDown, ExporterDown, GuestDown, CertExpiringSoon |
| `id` | the Proxmox object: `lxc/<n>`, `qemu/<n>` or `storage/<node>/<name>` | GuestDown, StorageAlmostFull, LxcDiskAlmostFull, GuestNotBackedUp |
| `fstype` | the filesystem type | HostDiskAlmostFull |
| `mountpoint` | the mount point | HostDiskAlmostFull |
| `ifName` | the switch interface name | SwitchUplinkPortDown |

Every alert also carries `severity` (`critical` or `warning`), set by the rules. The Alertmanager
example routes on that label only.

## Series the rules read

| Series | Rules |
|---|---|
| `probe_success` | CoreServiceDown, ServiceDown, HostUnreachable, TcpServiceDown |
| `up` | ExporterDown |
| `pve_up`, `pve_onboot_status`, `pve_not_backed_up_info`, `pve_disk_usage_bytes`, `pve_disk_size_bytes` | GuestDown, StorageAlmostFull, LxcDiskAlmostFull, GuestNotBackedUp |
| `node_filesystem_avail_bytes`, `node_filesystem_size_bytes` | HostDiskAlmostFull |
| `node_memory_MemAvailable_bytes`, `node_memory_MemTotal_bytes` | HostMemoryHigh |
| `probe_ssl_earliest_cert_expiry` | CertExpiringSoon |
| `ifOperStatus` | SwitchUplinkPortDown |

## Behaviours that follow from the contract

- A series that carries both `role="core"` and `via="proxy"`, or `role="core"` on `blackbox_icmp`,
  fires two alerts. Only TcpServiceDown excludes `role="core"`.
- `probe_ssl_earliest_cert_expiry` is absent, not zero, when a probe fails before the TLS handshake
  (read in the blackbox_exporter source, not verified on every version). CertExpiringSoon therefore
  stays silent on a failed probe: use `probe_success` for that.
- The disk rules divide two series: a series without a counterpart on the other side is dropped.
