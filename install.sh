#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
REPO='https://github.com/yas-xray/yas-tunnel'
RELEASE_TAG=${YAS_RELEASE_TAG:-}
if [[ -n "$RELEASE_TAG" ]];then
    [[ "$RELEASE_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$ ]] || { echo "Invalid release tag."; exit 1; }
    RELEASE="$REPO/releases/download/$RELEASE_TAG"
else
    RELEASE="$REPO/releases/latest/download"
fi
DATA=/var/lib/yas-tunnel
BIN=/usr/local/bin/yas-tunnel
PANEL="$DATA/panel"
AGENT="$DATA/agent"
MODE=${1:-panel}
if (( $# > 0 )); then shift; fi
if [[ $EUID -ne 0 ]]; then echo "Run this installer with sudo or as root." >&2; exit 1; fi
if [[ $(uname -s) != Linux ]] || ! command -v apt-get >/dev/null || ! command -v systemctl >/dev/null; then
  echo "This release targets Debian/Ubuntu with systemd." >&2; exit 1
fi
case "$(uname -m)" in x86_64) ARCH=amd64;; aarch64|arm64) ARCH=arm64;; *) echo "Unsupported CPU architecture." >&2;exit 1;; esac
HOST='' OUTER='' USERNAME='admin' PANEL_PORT='' AGENT_PORT='' URL='' ID='' ENROLLMENT='' CA_HEX=''
while (( $# )); do
    (( $# >= 2 )) || { echo "Missing value for $1" >&2; exit 1; }
    case "$1" in
      --host) HOST=$2;; --outer) OUTER=$2;; --username) USERNAME=$2;;
      --port) PANEL_PORT=$2;; --agent-port) AGENT_PORT=$2;;
      --panel-url) URL=$2;; --id) ID=$2;; --enrollment) ENROLLMENT=$2;; --ca-hex) CA_HEX=$2;;
      *) echo "Unknown option: $1" >&2; exit 1;;
    esac
    shift 2
done
say(){ printf '\033[32m%s\033[0m\n' "$*"; }
ask(){
  local msg=$1 value=''
  if [[ -r /dev/tty && -w /dev/tty ]]; then
    read -r -p "$msg" value </dev/tty || true
  fi
  printf '%s' "$value"
}
download() (
    local asset="yas-tunnel-linux-$ARCH" tmp
    tmp=$(mktemp -d)
    trap 'rm -rf -- "${tmp:-}"' EXIT
    curl -fsSL --retry 3 "$RELEASE/$asset" -o "$tmp/$asset"
    curl -fsSL --retry 3 "$RELEASE/SHA256SUMS" -o "$tmp/SHA256SUMS"
    awk -v file="$asset" '$2==file && length($1)==64 {print $1"  "$2}' "$tmp/SHA256SUMS" >"$tmp/check"
    [[ $(wc -l < "$tmp/check") -eq 1 ]] || { echo "Missing or ambiguous checksum" >&2; return 1; }
    (cd "$tmp" && sha256sum --strict -c check)
    install -m 0755 "$tmp/$asset" "$BIN.new"
    mv -f "$BIN.new" "$BIN"
)
choose_port(){
  local candidate=$1
  if [[ -z "$candidate" ]]; then "$BIN" pick-port; else "$BIN" pick-port --port "$candidate"; fi
}
agent_unit(){
  cat >/etc/systemd/system/yas-tunnel-agent.service <<UNIT
[Unit]
Description=yas-tunnel node
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
ExecStart=$BIN agent --config $AGENT/config.json --dir $AGENT
Restart=always
RestartSec=5
KillSignal=SIGINT
TimeoutStopSec=15
NoNewPrivileges=true
ProtectHome=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=$AGENT
[Install]
WantedBy=multi-user.target
UNIT
}
panel_unit(){
  cat >/etc/systemd/system/yas-tunnel-panel.service <<UNIT
[Unit]
Description=yas-tunnel web panel
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
User=yas-panel
Group=yas-panel
ExecStart=$BIN panel --dir $PANEL
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectHome=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=$PANEL
[Install]
WantedBy=multi-user.target
UNIT
}
start_units(){
    systemctl daemon-reload
    systemctl enable --now "$@"
    sleep 2
    for service in "$@"; do
        if ! systemctl is-active --quiet "$service"; then
            echo "Service failed: $service. Check journalctl -u $service" >&2
            exit 1
        fi
    done
}
certs(){
  local san
  if [[ $HOST =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]];then san="IP:$HOST";else san="DNS:$HOST";fi
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -sha256 -nodes -days 3650     -subj '/CN=yas-tunnel private CA' -addext 'basicConstraints=critical,CA:TRUE,pathlen:0'     -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout "$PANEL/ca-key.pem" -out "$PANEL/ca.pem" >/dev/null 2>&1
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes     -subj "/CN=$HOST" -keyout "$PANEL/key.pem" -out "$PANEL/server.csr" >/dev/null 2>&1
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n' "$san" > "$PANEL/extensions.cnf"
  openssl x509 -req -in "$PANEL/server.csr" -CA "$PANEL/ca.pem" -CAkey "$PANEL/ca-key.pem"     -CAcreateserial -out "$PANEL/cert.pem" -days 825 -sha256 -extfile "$PANEL/extensions.cnf" >/dev/null 2>&1
  rm -f "$PANEL/server.csr" "$PANEL/extensions.cnf"
}
case "$MODE" in
  panel|node)
    if [[ -e "$AGENT/config.json" || -e "$PANEL/panel.json" ]]; then echo "Already installed. Use update instead; existing settings were not changed." >&2;exit 1;fi
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y ca-certificates curl openssl iproute2 iputils-ping iperf3 kmod
    download
    install -d -m 0755 "$DATA"
    install -d -m 0700 "$AGENT"
    modprobe tun 2>/dev/null || true
    modprobe ip_gre 2>/dev/null || true
    modprobe fou 2>/dev/null || true
    if [[ $MODE == panel ]];then
      [[ -n "$HOST" ]] || HOST=$(ask 'Public panel IPv4 or DNS name: ')
      [[ $HOST =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]] || { echo "Invalid host.";exit 1; }
      [[ -n "$OUTER" ]] || OUTER=$(ask 'Main server tunnel IPv4 (Enter to use panel IPv4): ')
      OUTER=${OUTER:-$HOST}
      [[ -n "$PANEL_PORT" ]] || PANEL_PORT=$(ask 'Panel HTTPS port (Enter for automatic): ')
      PANEL_PORT=$(choose_port "$PANEL_PORT")
      [[ -n "$AGENT_PORT" ]] || AGENT_PORT=$(ask 'Local node port (Enter for automatic): ')
      AGENT_PORT=$(choose_port "$AGENT_PORT")
      if [[ $AGENT_PORT == "$PANEL_PORT" ]];then echo "Panel and local node ports must differ.";exit 1;fi
      password=$("$BIN" generate-password)
      install -d -m 0700 "$PANEL"
      certs
      YAS_ADMIN_PASSWORD="$password" "$BIN" init-panel --dir "$PANEL" --host "$HOST" --outer "$OUTER" --port "$PANEL_PORT" --agent-port "$AGENT_PORT" --username "$USERNAME" --cert "$PANEL/ca.pem"
      mv "$PANEL/local-agent.json" "$AGENT/config.json"
      # Keep the CA signing key outside the web service's writable directory.
      mv "$PANEL/ca-key.pem" "$DATA/ca-key.pem"
      if ! id yas-panel >/dev/null 2>&1;then useradd --system --no-create-home --shell /usr/sbin/nologin yas-panel;fi
      chown -R yas-panel:yas-panel "$PANEL"
      panel_unit
      agent_unit
      say "Panel configured; save these credentials before starting services"
      printf 'Panel URL: https://%s:%s\nUsername: %s\nPassword: %s\nLocal node port: %s\n' "$HOST" "$PANEL_PORT" "$USERNAME" "$password" "$AGENT_PORT"
      printf '\nPrivate CA: %s/ca.pem (verify fingerprint before trusting)\n' "$PANEL"
      openssl x509 -in "$PANEL/ca.pem" -noout -fingerprint -sha256
      printf 'Allow TCP %s in your host/cloud firewall if required.\n' "$PANEL_PORT"
      start_units yas-tunnel-panel.service yas-tunnel-agent.service
      say "Panel installed"
    else
      [[ -n "$URL" && -n "$ID" && -n "$ENROLLMENT" && -n "$CA_HEX" ]] || { echo "Use the installation command generated in Nodes.";exit 1; }
      [[ -n "$AGENT_PORT" ]] || AGENT_PORT=$(ask 'Node port (Enter for automatic): ')
      AGENT_PORT=$(choose_port "$AGENT_PORT")
      "$BIN" init-node --config "$AGENT/config.json" --panel-url "$URL" --id "$ID" --enrollment "$ENROLLMENT" --ca-hex "$CA_HEX" --port "$AGENT_PORT"
      agent_unit
      start_units yas-tunnel-agent.service
      say "Node service installed; check enrollment in the web panel"
      printf 'Node port: %s (local health + tunnel-only speed test)\nPanel: %s\n' "$AGENT_PORT" "$URL"
    fi
    ;;
  update)
    [[ -x "$BIN" && -e "$AGENT/config.json" ]] || { echo "Nothing installed.";exit 1; }
    cp -a "$BIN" "$BIN.previous"
    download
    "$BIN" version
    failed=0
    if [[ -e "$PANEL/panel.json" ]];then systemctl restart yas-tunnel-panel.service || failed=1;fi
    systemctl restart yas-tunnel-agent.service || failed=1
    sleep 2
    if (( failed )) || ! systemctl is-active --quiet yas-tunnel-agent.service || { [[ -e "$PANEL/panel.json" ]] && ! systemctl is-active --quiet yas-tunnel-panel.service; };then
      mv "$BIN.previous" "$BIN";systemctl try-restart yas-tunnel-panel.service yas-tunnel-agent.service || true
      echo "Update failed; previous executable restored. Inspect service logs." >&2;exit 1
    fi
    rm -f "$BIN.previous"
    say 'Update installed; verify all tunnel endpoints in the panel.'
    ;;
  uninstall)
    answer=$(ask 'Remove yas-tunnel services and configurations permanently? Type YES: ')
    [[ $answer == YES ]] || { echo "Cancelled.";exit 1; }
    systemctl disable --now yas-tunnel-agent.service yas-tunnel-panel.service 2>/dev/null || true
    if [[ -x "$BIN" && -d "$AGENT" ]];then "$BIN" cleanup --dir "$AGENT";fi
    rm -f /etc/systemd/system/yas-tunnel-agent.service /etc/systemd/system/yas-tunnel-panel.service "$BIN" "$BIN.previous"
    rm -rf -- "$DATA"
    systemctl daemon-reload
    say 'Uninstalled yas-tunnel'
    ;;
  *) echo "Usage: install.sh panel | node | update | uninstall";exit 1;;
esac
printf '\nProject: %s\n' "$REPO"
