# yas-tunnel

A lightweight web-based tunnel manager for Linux, written in Rust.

## Installation

Debian / Ubuntu with systemd (amd64, arm64). Run as root.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.5/install.sh)
```

## Features

- udp-stealth (Direct / Reverse)
- IP tunnel (IPv4, native multi-queue TUN) and no-interface mode (IPv4 / IPv6)
- Auto, Eco, Turbo and Hyper profiles
- IPv4 / IPv6 endpoints
- Centralized nodes, editable tunnels and port forwarding
- Live tunnel TCP speed tests and original IPv4 UDP path comparison
- Network optimization and automatic recovery

## Nodes

Open **Nodes > Add node** and run the generated command on the remote server.

## Update

Run the installer on the panel and each node, then select Update. Back up your settings first. Existing UDP stealth links keep their mode and forwarding rules. Edit a tunnel to choose IP tunnel mode. Kernel port forwarding in IP mode requires IPv4 forwarding already enabled on the entry and the target service listening on its tunnel IP or all interfaces. The existing migration retires only YAS-managed legacy GRE and TCP links. Other tunnels are not removed. Updates and transport edits may interrupt traffic briefly.

NAT options are optional. If automatic address detection fails, provide the forwarded public address and port.

The panel requires HTTPS.

Based on C-Tunnel by CIAUB
https://github.com/CIAUB/C-Tunnel

[Releases](https://github.com/yas-xray/yas-tunnel/releases) · [Third-party notices](NOTICE.md)
