UDP Stealth compatibility prerelease.

- Original upstream v2.2.0 engine, byte-for-byte; no custom transport changes.
- Original v2.2.0 speed-test implementation via a separate adapter, using four streams and 350 ms warm-up / 1.1 s measurement. Other transport tests remain unchanged.
- Upstream resource defaults; existing profile selection is retained.
- Configuration and enrolled nodes are retained during update. Update both sides before running the new UDP Stealth test.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.1.1-rc.3/install.sh) update
```

The stable installation channel is unchanged. Live WAN performance is not guaranteed. Corresponding source and license notices are included.
