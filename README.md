# yas-tunnel

A lightweight web-based tunnel manager for Linux, written in Rust.

## Installation

Debian / Ubuntu with systemd (amd64, arm64).

```bash
curl -fsSLo yas-tunnel-install.sh https://raw.githubusercontent.com/yas-xray/yas-tunnel/main/install.sh
sudo bash yas-tunnel-install.sh
```

Use the installer menu to install, update or remove yas-tunnel. Review the script before running it.

## Features

- GRE (Raw / UDP), TCP TUN (Direct / Reverse)
- IPv4 and IPv6 transport
- Centralized node and tunnel management
- TCP / UDP port forwarding
- Tunnel speed tests
- Network optimization and automatic recovery

## Nodes

Open **Nodes > Add node** in the panel and run the generated command on the remote server.

## Update

Run the installer on the panel and each node, then select Update. Back up your settings first; updates may briefly interrupt traffic.

## Notes

The panel requires HTTPS. If a public certificate is unavailable, verify and trust your own CA at `/var/lib/yas-tunnel/panel/ca.pem`.

Tunnel traffic is not encrypted. Network optimization is optional and affects host-wide settings.

[Releases](https://github.com/yas-xray/yas-tunnel/releases) · [Third-party notices](NOTICE.md)
