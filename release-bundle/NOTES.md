- Original v2.2.0 IP tunnel (multi-queue TUN) for IPv4, Direct and Reverse, selectable alongside the existing no-interface mode. Both use the same unmodified carrier binary. Existing links remain in their current mode.
- Kernel TCP/UDP forwarding in IP mode, tagged per tunnel. Requires IPv4 forwarding already enabled on the entry; target services must listen on the peer tunnel IP or all interfaces. No firewall flushes, policy changes, or global IP forwarding changes.
- Separate original v2.2.0 UDP packet-path comparison (IPv4, Direct and Reverse) from verified TCP throughput on a live tunnel. IPv6 comparison still uses real temporary tunnels.
- Clear node readiness and update-required messages.
- Original v2.2.0 carrier binaries are unchanged. The connection-test adapter is restricted to the selected peer, uses an expiring test lease, and does not open other transport listeners.
- Existing nodes, WG tunnels and forwards are retained. Update the panel and every node. The restart can briefly interrupt traffic. YAS-managed legacy GRE/TCP links are still retired by the existing migration.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.5/install.sh) update
```

This prerelease does not change the stable installation channel. UDP path capacity is not guaranteed application throughput. Corresponding source and license notices are included.
