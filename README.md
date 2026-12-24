# yas-tunnel

Centralized web management for Linux tunnels.

> **Development preview (v0.3.1)** — install commands require release assets to be
> published first. Test on disposable servers before using on a live network.

## Features
- English web panel with light and dark themes
- Local and remote nodes; direct node-to-node data paths
- Linux GRE Raw and GRE over UDP (FOU) with IPv4/IPv6 outer addresses
- TCP-based TUN with selectable Direct or Reverse connection direction and IPv4/IPv6 outer addresses
- Password-only sign-in and automatic node address detection
- Random private /30 allocation with conflict checks, or manual selection
- TCP and UDP single-port forwarding
- Tunnel throughput tests: one and eight streams, both directions, latency and loss
- Per-tunnel Safe Auto Mode, disabled by default
- Local desired-state persistence when the panel connection is interrupted

## Install

Requirements: Debian/Ubuntu, systemd, root/sudo, an assigned public IPv4 or IPv6 address, compatible
Linux networking modules. Build artifacts target amd64 and arm64; see the release.
Install using the following command. You can inspect the downloaded script separately before running it.

```bash
curl -fsSLo yas-tunnel-install.sh https://raw.githubusercontent.com/yas-xray/yas-tunnel/main/install.sh && sudo bash yas-tunnel-install.sh
```

Installation and updates show a milestone-based progress bar. On failure, a private diagnostic log path is displayed. The existing password is not changed on update.

The English menu provides **Install web panel**, **Update web panel**, and **Completely remove web panel**. Direct subcommands remain supported for automation and node enrollment.

The installer detects public addresses assigned to the host without an external IP lookup
service; it prefers IPv4 for the panel URL when available. It allocates free local TCP ports
and generates a strong random password. No username or installation prompts are required.
Explicit overrides remain available: `--host`, `--outer`, `--outer6`, `--port`, and `--agent-port`.
When public addresses cannot be detected (for example a NAT-only host), supply the correct
explicit address. Automatic detection does not discover addresses assigned only at a NAT gateway.

For an IP-only HTTPS panel, installation attempts a public short-lived IP certificate with
Certbot/Let's Encrypt. Certificate issuance and renewal require TCP port 80 to be free and
reachable from the Internet. The installer will not stop another web service or modify the
firewall. It uses standard package dependencies, including Certbot from PyPI, not other tunnel
projects. When issuance succeeds, a systemd timer checks renewal twice daily.
The public IP is recorded in certificate transparency logs.

If issuance is unavailable, the panel uses its own private CA. Obtain its CA certificate via
your trusted SSH connection and verify the fingerprint before trusting it; do not bypass the
browser certificate warning. This certificate is stored at
`/var/lib/yas-tunnel/panel/ca.pem` on the main server.
The explicit `--tls-mode private` installation flag skips public issuance.

## Connect a node

In the panel, open **Nodes → Add node**, enter the remote server's name, and optionally
its public IPv4/IPv6 addresses, or leave both blank for authenticated agent detection.
Copy its generated command and run it on that server. The node port is chosen automatically unless overridden. The agent enrolls using a single-use
credential and verifies the panel's HTTPS hostname against public CA roots or the deployment's private CA. Keep the command private.

The node uses outbound HTTPS for management. Its configured node port is for local
health and tunnel-bound speed test listeners, not an incoming web management API.
The panel HTTPS port must be reachable by the enrolled nodes. Open only required
traffic in your host and provider firewalls; the installer does not change firewall
rules. Free local ports are not necessarily reachable externally.

## Create and use a tunnel
In **Tunnels → New tunnel**, choose two enrolled nodes and a transport:
- **Raw**: kernel GRE or ip6gre, IP protocol 47, no TCP/UDP tunnel port.
- **UDP**: kernel GRE encapsulated with FOU (UDP), including FOU6 where supported.
- **TCP**: a separate TCP-based TUN driver, not native GRE. Choose which endpoint dials.

Choose an outer address family (Auto prefers IPv4, IPv6 uses both peers' public IPv6 addresses). Optional per-tunnel IP overrides take precedence over detected node addresses; the selected addresses stay fixed for that tunnel. The inner network remains private IPv4: a /30 is randomly selected if omitted. If a node detects an overlap, choose
a different unused network. Forward ports are routed to services listening on the
other endpoint's tunnel IP. For public forwarding, restrict source addresses using
your firewall. Application-level forwarding does not preserve the original client IP.

GRE and FOU payloads are **not encrypted**. TCP TUN authenticates the peer without
encrypting the traffic. Management communication is independently encrypted.
Do not assume the tunnel provides confidentiality or anonymity.

## Optional performance profile

In **Settings → Network optimization**, enable the global switch and confirm.
The stored policy applies to the main server and every current or future node
after it connects and runs a compatible agent. Disable it to restore settings
managed by yas-tunnel. Offline nodes apply the latest policy when they reconnect.
The optional host-wide TCP profile includes BBR when available, FQ default qdisc,
RAM-aware buffers up to 64 MiB, MTU probing and queue settings.
It affects other services and does not guarantee higher throughput. Existing active
qdiscs, routes and firewall rules are not replaced. The legacy CLI modes `tune` and `restore-tuning` remain available; when a global policy is set it takes precedence.
Uninstall also attempts to restore the profile before deleting its snapshot.

## Speed tests and recovery

A test runs ICMP measurements over the direct and tunnel paths, and four iperf3
throughput runs (one stream for 5 seconds and eight streams for 10 seconds in each direction). The origin is selected automatically from the tunnel configuration. The panel displays progress and can cancel tests; concurrent tests sharing an endpoint are rejected. The receiver-confirmed throughput is saved in the panel. Clear history removes all finished results without interrupting active tests. Expect real bandwidth usage. The variation reported by ping is ICMP RTT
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
# After all enrolled nodes are on v0.3.1, enable trusted IP TLS on an existing panel:
sudo bash yas-tunnel-install.sh tls
# To remove services AND settings (confirmation required):
sudo bash yas-tunnel-install.sh uninstall
```

Deletion is coordinated by the panel. Deleting a tunnel disables its forwarding and speed-test jobs, and retains its record until both nodes acknowledge removal of owned network resources. Removing a node also requests removal of its associated tunnels, waits for all endpoints, then stops the remote agent and removes its dedicated systemd units, binary, and data. A disconnected or old agent cannot confirm cleanup until it is reachable and updated. Full panel removal keeps the panel running until all managed remote nodes and tunnel endpoints acknowledge cleanup, and requires explicit confirmation. Shared OS packages, unrelated interfaces/routes/firewall rules and system audit logs are not deleted.

Export a sensitive settings backup in **Settings**; for disaster recovery, also
preserve the complete private directory `/var/lib/yas-tunnel` securely. The development
preview has no web restore function. A backup can contain management credentials,
private keys and tunnel secrets; never upload it publicly.

## Project

[github.com/yas-xray/yas-tunnel](https://github.com/yas-xray/yas-tunnel)

The core source is maintained separately. Only release assets, installer and
documentation are intended for public distribution. The maintainer must choose
release terms and review upstream dependency licenses before distribution.

### 0.2.1
- IPv6 GRE-over-UDP option corrected; new tunnels inspect both nodes for occupied private networks, GRE keys, and ports. The automatic /30 avoids detected private ranges. External resources are never intentionally removed or overwritten.
- Responsive mobile panels, focused tunnel setup and on-demand diagnostics. Optional node and panel ports; leave blank to choose an available port.
- Node terminal removal: download the current installer, run it on a remote node, and choose **Remove this node safely** (or run `sudo bash yas-tunnel-install.sh remove-node`). The panel and all affected peers must confirm cleanup before self-uninstallation.
- Updates retain the database, node identities and plans, but restarting the services may briefly interrupt traffic. Update every node as well as the panel. HTTPS remains mandatory; browser trust requires a valid public certificate or a verified trusted private CA.
