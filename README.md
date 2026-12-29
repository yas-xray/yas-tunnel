# yas-tunnel

A lightweight web-based tunnel manager for Linux, written in Rust.

## Installation

Debian / Ubuntu with systemd (amd64, arm64). Run as root.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.3/install.sh)
```

## Features

- GRE (Raw / UDP), TCP TUN and udp-stealth (Direct / Reverse)
- IPv4 / IPv6 endpoints
- Centralized nodes, editable tunnels and port forwarding
- Individual speed tests and transport comparison
- Network optimization and automatic recovery

## Nodes

Open **Nodes > Add node** and run the generated command on the remote server.

## Update

Run the installer on the panel and each node, then select Update. Back up your settings first; updates and transport edits may interrupt traffic briefly.

NAT options are optional. If automatic address detection fails, provide the forwarded public address and port. Raw GRE requires protocol 47 support.

The panel requires HTTPS. Raw GRE, FOU and TCP TUN payloads are not encrypted.

Based on C-Tunnel by CIAUB
https://github.com/CIAUB/C-Tunnel

[Releases](https://github.com/yas-xray/yas-tunnel/releases) · [Third-party notices](NOTICE.md)
