UDP Stealth only.

- Original v2.2.0 encrypted UDP engine (Direct and Reverse), with selectable Eco, Turbo, Hyper and YAS resource-based Auto.
- Original receiver-confirmed measurement: 15 payload echoes, four streams, 350 ms warm-up, 1.1 s per direction and 80 ms gap; direct private engine socket, without an extra TCP relay.
- GRE Raw, GRE UDP, and TCP TUN are retired. Upgrading permanently removes only YAS-managed legacy tunnels and their forwarding rules; offline peers clean up on reconnect. A private pre-migration database backup is saved automatically.
- WG tunnels, node credentials and WG forwarding are retained. Update the panel and every node. The restart can briefly interrupt traffic.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.4/install.sh) update
```

This prerelease does not change the stable installation channel. Live WAN throughput varies. Corresponding source and license notices are included.
