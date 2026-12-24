# yas-tunnel

Centralized web management for Linux tunnels.

> **Development preview (v0.1.0)** — install commands require release assets to be
> published first. Test on disposable servers before using on a live network.

## Features
- English web panel with light and dark themes
- Local and remote nodes; direct node-to-node data paths
- Linux GRE Raw and GRE over UDP (FOU)
- TCP-based TUN with selectable Direct or Reverse connection direction
- Random private /30 allocation with conflict checks, or manual selection
- TCP and UDP single-port forwarding
- Tunnel throughput tests: one and eight streams, both directions, latency and loss
- Per-tunnel Safe Auto Mode, disabled by default
- Local desired-state persistence when the panel connection is interrupted

## Install

Requirements: Debian/Ubuntu, systemd, root/sudo, an assigned IPv4 address, compatible
Linux networking modules. Build artifacts target amd64 and arm64; see the release.
Download the installer and inspect it before running it.

```bash
curl -fsSLo yas-tunnel-install.sh https://raw.githubusercontent.com/yas-xray/yas-tunnel/main/install.sh
less yas-tunnel-install.sh
sudo bash yas-tunnel-install.sh panel
```

Enter your panel IPv4/DNS name and the main server's IPv4 endpoint. Leave the panel
and local node ports blank to allocate free local TCP ports. The installer prints
the HTTPS address, generated login credentials, private CA fingerprint, and project link.

The panel uses a private TLS CA. Obtain its CA certificate via your trusted SSH
connection, verify its fingerprint, then configure trust on your administration device
before entering credentials. Do not ignore a certificate mismatch. The panel CA
certificate is at `/var/lib/yas-tunnel/panel/ca.pem` on the main server.

## Connect a node

In the panel, open **Nodes → Add node**, enter the remote server's name and IPv4,
then copy its generated install command and run it on that server. Enter a node port
or leave it blank to select a free local TCP port. The agent enrolls using a single-use
credential and verifies the panel's private CA. Keep the command private.

The node uses outbound HTTPS for management. Its configured node port is for local
health and tunnel-bound speed test listeners, not an incoming web management API.
The panel HTTPS port must be reachable by the enrolled nodes. Open only required
traffic in your host and provider firewalls; the installer does not change firewall
rules. Free local ports are not necessarily reachable externally.

## Create and use a tunnel
In **Tunnels → New tunnel**, choose two enrolled nodes and a transport:
- **Raw**: kernel GRE, IP protocol 47, no TCP/UDP tunnel port.
- **UDP**: kernel GRE encapsulated with FOU (UDP).
- **TCP**: a separate TCP-based TUN driver, not native GRE. Choose which endpoint dials.

A private /30 is randomly selected if omitted. If a node detects an overlap, choose
a different unused network. Forward ports are routed to services listening on the
other endpoint's tunnel IP. For public forwarding, restrict source addresses using
your firewall. Application-level forwarding does not preserve the original client IP.

GRE and FOU payloads are **not encrypted**. TCP TUN authenticates the peer without
encrypting the traffic. Management communication is independently encrypted.
Do not assume the tunnel provides confidentiality or anonymity.

## Speed tests and recovery

A test runs ICMP measurements over the direct and tunnel paths, and four iperf3
throughput runs (one/eight parallel streams in each direction). Expect real bandwidth
usage. Results are saved in the panel. The variation reported by ping is ICMP RTT
variation, not UDP one-way jitter.

Safe Auto Mode checks and restores owned interface configuration with a cooldown.
It is intentionally conservative and does not change unrelated routes or firewall rules.

## Updates and removal

Preserve a complete backup before updating. This preview uses the same installer to
update each server, not a web-driven updater. Released binaries are downloaded from
this repository and checked against its SHA-256 manifest.

```bash
curl -fsSLo yas-tunnel-install.sh https://raw.githubusercontent.com/yas-xray/yas-tunnel/main/install.sh
sudo bash yas-tunnel-install.sh update
# To remove services AND settings (confirmation required):
sudo bash yas-tunnel-install.sh uninstall
```

Export a sensitive settings backup in **Settings**; for disaster recovery, also
preserve the complete private directory `/var/lib/yas-tunnel` securely. The development
preview has no web restore function. A backup can contain management credentials,
private keys and tunnel secrets; never upload it publicly.

## Project

[github.com/yas-xray/yas-tunnel](https://github.com/yas-xray/yas-tunnel)

The core source is maintained separately. Only release assets, installer and
documentation are intended for public distribution. The maintainer must choose
release terms and review upstream dependency licenses before distribution.
