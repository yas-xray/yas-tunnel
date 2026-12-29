UDP Stealth performance prerelease.

- Authenticated packet batching in Turbo and Hyper; Eco unchanged.
- Native private speed-test listener, with real receiver-confirmed throughput and cancellation.
- Two-second ramp-up excluded from the timed UDP Stealth measurement.
- Installer restores the previous executables on a failed update.

On an isolated 80 ms, 2 Gbps-limit test path, stock Turbo measured 482.7 Mbps upload / 495.7 Mbps download. The batch-only candidate measured 533.1 / 550.6 Mbps under the same conditions. Wider windows were not enabled. Live ISP performance is not guaranteed.

Update both panel and nodes:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.2/install.sh) update
```

Existing settings are retained. The stable installation channel is unchanged.
