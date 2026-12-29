#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
REPO='https://github.com/yas-xray/yas-tunnel'
RELEASE_TAG=${YAS_RELEASE_TAG:-v1.1.1-rc.5}
if [[ -n "$RELEASE_TAG" ]];then
    [[ "$RELEASE_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$ ]] || { echo "Invalid release tag."; exit 1; }
    RELEASE="$REPO/releases/download/$RELEASE_TAG"
else
    RELEASE="$REPO/releases/latest/download"
fi
DATA=/var/lib/yas-tunnel
BIN=/usr/local/bin/yas-tunnel
ENGINE=/usr/local/libexec/yas-tunnel-udp-engine
UPDATE_ARMED=0
ENGINE_WAS_PRESENT=0
SPEED_ENGINE=/usr/local/libexec/yas-tunnel-udp-speed
SPEED_WAS_PRESENT=0
PANEL="$DATA/panel"
AGENT="$DATA/agent"
MODE=${1:-menu}
if (( $# > 0 )); then shift; fi
if [[ $EUID -ne 0 ]]; then echo "Run this installer with sudo or as root." >&2; exit 1; fi
if [[ $(uname -s) != Linux ]] || ! command -v apt-get >/dev/null || ! command -v systemctl >/dev/null; then
  echo "This release targets Debian/Ubuntu with systemd." >&2; exit 1
fi
case "$(uname -m)" in x86_64) ARCH=amd64;; aarch64|arm64) ARCH=arm64;; *) echo "Unsupported CPU architecture." >&2;exit 1;; esac
HOST='' OUTER='' OUTER6='' PANEL_PORT='' AGENT_PORT='' URL='' ID='' ENROLLMENT='' CA_HEX='' TLS_MODE=auto PUBLIC_PORT='' LOCAL_PORT='' CA_HASH='' JOIN='' FORCE_NAT=no
while (( $# )); do
    (( $# >= 2 )) || { echo "Missing value for $1" >&2; exit 1; }
    case "$1" in
      --host) HOST=$2;; --outer) OUTER=$2;; --outer6) OUTER6=$2;; --username) :;;
      --tls-mode) TLS_MODE=$2;; --nat) FORCE_NAT=$2;; --public-port) PUBLIC_PORT=$2;; --join) JOIN=$2;;
      --port) PANEL_PORT=$2;; --agent-port) AGENT_PORT=$2;;
      --panel-url) URL=$2;; --id) ID=$2;; --enrollment) ENROLLMENT=$2;; --ca-hex) CA_HEX=$2;;
      *) echo "Unknown option: $1" >&2; exit 1;;
    esac
    shift 2
done
[[ "$FORCE_NAT" == yes || "$FORCE_NAT" == no ]] || { echo "Use --nat yes or no.";exit 1; }
if [[ -n "$JOIN" ]];then
    [[ "$MODE" == node ]] || { echo "Join code is only for nodes.";exit 1; }
    IFS='|' read -r URL ID ENROLLMENT CA_HASH AGENT_PORT <<< "$JOIN"
    [[ "$URL" == https://* && "$URL" != *[$' \t\n\r']* && "$URL" != *'@'* && "$ID" =~ ^[0-9a-f]{24}$ && "$ENROLLMENT" =~ ^[0-9a-f]{64}$ && "$CA_HASH" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid join code.";exit 1; }
fi
say(){ printf '\033[32m%s\033[0m\n' "$*"; }
ask(){
  local msg=$1 value=''
  if [[ -r /dev/tty && -w /dev/tty ]]; then
    printf "%s" "$msg" >/dev/tty
    read -r value </dev/tty || true
  fi
  printf '%s' "$value"
}
if [[ "$MODE" == menu ]];then
  if [[ -f "$AGENT/config.json" && ! -f "$PANEL/panel.json" ]];then
    printf '\nYAS TUNNEL · NODE\n%s\n\n1) Update node\n2) Remove this node safely\n\n' "$REPO"
    case "$(ask 'Select an option [1-2]: ')" in
      1) MODE=update;; 2) MODE=remove-node;;
      *) echo "No valid option selected.";exit 1;;
    esac
  else
    printf '\nYAS TUNNEL\n%s\n\n1) Install web panel\n2) Update web panel\n3) Completely remove web panel\n\n' "$REPO"
    case "$(ask 'Select an option [1-3]: ')" in
      1) MODE=panel; [[ -n $PANEL_PORT ]] || PANEL_PORT=$(ask 'Panel HTTPS port [Enter = auto]: ');;
      2) MODE=update;; 3) MODE=uninstall;;
      *) echo "No valid option selected.";exit 1;;
    esac
  fi
fi
# Show completed milestones instead of package manager / certificate output.
# Keep diagnostics private; never print them automatically.
progress(){
    local percent=$1 filled empty
    printf -v filled '%*s' "$((percent * 30 / 100))" ''
    printf -v empty '%*s' "$((30 - percent * 30 / 100))" ''
    if [[ -t 3 ]];then
        printf '\rYAS TUNNEL  [%s%s] %3d%%' "${filled// /#}" "${empty// /-}" "$percent" >&3
        [[ $percent != 100 ]] || printf '\n' >&3
    else
        printf 'YAS TUNNEL  [%s%s] %3d%%\n' "${filled// /#}" "${empty// /-}" "$percent" >&3
    fi
}
rollback_update(){
    local restart=0
    if [[ -f "$BIN.previous" ]];then
        if ! cmp -s "$BIN" "$BIN.previous";then restart=1;fi
        mv -f "$BIN.previous" "$BIN"
    fi
    if (( ENGINE_WAS_PRESENT ));then
        if [[ -f "$ENGINE.previous" ]];then
            if ! cmp -s "$ENGINE" "$ENGINE.previous";then restart=1;fi
            mv -f "$ENGINE.previous" "$ENGINE"
        fi
    elif [[ -e "$ENGINE" ]];then
        rm -f "$ENGINE"
        restart=1
    fi
    if (( SPEED_WAS_PRESENT ));then
        if [[ -f "$SPEED_ENGINE.previous" ]];then
            if ! cmp -s "$SPEED_ENGINE" "$SPEED_ENGINE.previous";then restart=1;fi
            mv -f "$SPEED_ENGINE.previous" "$SPEED_ENGINE"
        fi
    elif [[ -e "$SPEED_ENGINE" ]];then
        rm -f "$SPEED_ENGINE"
        restart=1
    fi
    if [[ -f "$DATA/agent-unit.previous" ]];then
        mv -f "$DATA/agent-unit.previous" /etc/systemd/system/yas-tunnel-agent.service
        systemctl daemon-reload || true
        restart=1
    fi
    rm -f "$BIN.new" "$ENGINE.new" "$SPEED_ENGINE.new"
    if (( restart ));then
        if [[ -e "$PANEL/panel.json" ]];then systemctl restart yas-tunnel-panel.service || true;fi
        systemctl restart yas-tunnel-agent.service || true
    fi
    UPDATE_ARMED=0
}
quiet_failure(){
    local rc=$?
    if (( rc != 0 && UPDATE_ARMED ));then
        rollback_update
        printf '\nPrevious executables restored.\n' >&4
    fi
    if (( rc != 0 ));then
        printf '\nOperation failed. Private diagnostic log: %s\n' "$RUN_LOG" >&4
        if [[ "$MODE" == panel && -n ${password:-} && -f "$PANEL/panel.json" ]];then
            printf 'Panel setup began; save these credentials in case recovery is needed.\nPanel URL: https://%s:%s\nPassword: %s\n' "$(display_host)" "${PUBLIC_PORT:-$PANEL_PORT}" "$password" >&3
        fi
    fi
}
quiet_start(){
    RUN_LOG=$(mktemp /var/log/yas-tunnel-install.XXXXXXXX.log)
    chmod 0600 "$RUN_LOG"
    exec 3>&1 4>&2
    trap quiet_failure EXIT
    exec >>"$RUN_LOG" 2>&1
    progress 0
}
quiet_finish(){
    progress 100
    exec 1>&3 2>&4 3>&- 4>&-
    trap - EXIT
}
download() (
    local asset="yas-tunnel-linux-$ARCH" sidecar="yas-udp-engine-linux-$ARCH" tmp engine_hash speed_hash speedasset="yas-udp-speed-linux-$ARCH"
    tmp=$(mktemp -d)
    trap 'rm -rf -- "${tmp:-}"' EXIT
    curl -fsSL --retry 3 "$RELEASE/$asset" -o "$tmp/$asset"
    curl -fsSL --retry 3 "$RELEASE/SHA256SUMS" -o "$tmp/SHA256SUMS"
    awk -v file="$asset" '$2==file && length($1)==64 {print $1"  "$2}' "$tmp/SHA256SUMS" >"$tmp/check"
    [[ $(wc -l < "$tmp/check") -eq 1 ]] || { echo "Missing or ambiguous checksum" >&2; return 1; }
    (cd "$tmp" && sha256sum --strict -c check)
    if [[ "$RELEASE_TAG" != v1.0.0 ]];then
    curl -fsSL --retry 3 "$RELEASE/$sidecar" -o "$tmp/$sidecar"
    case "$RELEASE_TAG/$ARCH" in
      v1.1.1-rc.5/amd64) engine_hash=afcaec3753571b225a6ce7b0f539b3f11156480a3d5e3b0e1efc25edc33f9d0f;speed_hash=ca1b6da1c676d8cf5c45cc2e552a5d0bc3096223ce1b3e05d373ca3d20b06401;;
      v1.1.1-rc.4/amd64) engine_hash=afcaec3753571b225a6ce7b0f539b3f11156480a3d5e3b0e1efc25edc33f9d0f;speed_hash=437f212aaeb0cb2fa0c3dce5b98c7a65cb0bb47906589424d8700ba4349f80a4;;
      v1.1.1-rc.5/arm64) engine_hash=03d17ef3ee8337c9cebc3111c6af50257f3b7045af4b9b2711e2bac33cd4dcf0;speed_hash=36b6ae3149560507455d170e67f57e8926385589f567d1be1f3b2b543f68c15a;;
      v1.1.1-rc.4/arm64) engine_hash=03d17ef3ee8337c9cebc3111c6af50257f3b7045af4b9b2711e2bac33cd4dcf0;speed_hash=84d9cacdc0fc995b3f6f1650d0b97b039cb17f2dec165b92a392e571166dadd9;;
      v1.1.1-rc.3/amd64) engine_hash=afcaec3753571b225a6ce7b0f539b3f11156480a3d5e3b0e1efc25edc33f9d0f;speed_hash=49bb3f6e672bf23aafe06d1e8d8eb7b7b8e7973ab6e7887aa636983247b79711;;
      v1.1.1-rc.3/arm64) engine_hash=03d17ef3ee8337c9cebc3111c6af50257f3b7045af4b9b2711e2bac33cd4dcf0;speed_hash=14a0f80258a82bc8287e828865c886c93e694f51818111c36c3423fdd19e08c7;;
      v1.1.1-rc.2/amd64) engine_hash=df58ebf3884445e71d90f3c74258fb2e084aa089401510a08e4d8a76afc90c26;;
      v1.1.1-rc.2/arm64) engine_hash=52a376d1c62a89ad7047827b14d90bac276a030dbfd5fc8d21fbf4f8a9be22ce;;
      v1.1.0/amd64|v1.1.1-rc.1/amd64) engine_hash=57867acc4d9599c66759e89c07e83204f43780ba033e0869485a27baed66c740;;
      v1.1.0/arm64|v1.1.1-rc.1/arm64) engine_hash=c669a899f7f74a2b9e533aa54f3837e79d8f36b3553377ed2b31ce9277179206;;
      *) echo "Unsupported UDP-engine release tag" >&2; return 1;;
    esac
    printf '%s  %s\n' "$engine_hash" "$sidecar" > "$tmp/engine-check"
    (cd "$tmp" && sha256sum --strict -c engine-check)
    install -d -m 0755 /usr/local/libexec
    install -m 0755 "$tmp/$sidecar" "$ENGINE.new"
    "$ENGINE.new" -selftest
    fi
    if [[ "$RELEASE_TAG" == v1.1.1-rc.3 || "$RELEASE_TAG" == v1.1.1-rc.4 || "$RELEASE_TAG" == v1.1.1-rc.5 ]];then
        curl -fsSL --retry 3 "$RELEASE/$speedasset" -o "$tmp/$speedasset"
        printf '%s  %s\n' "$speed_hash" "$speedasset" > "$tmp/speed-check"
        (cd "$tmp" && sha256sum --strict -c speed-check)
        install -m 0755 "$tmp/$speedasset" "$SPEED_ENGINE.new"
        [[ $("$SPEED_ENGINE.new" version 127.0.0.1:0) == 2.2.0 ]]
    fi
    install -m 0755 "$tmp/$asset" "$BIN.new"
    "$BIN.new" version
    if [[ "$RELEASE_TAG" != v1.0.0 ]];then mv -f "$ENGINE.new" "$ENGINE";fi
    if [[ "$RELEASE_TAG" == v1.1.1-rc.3 || "$RELEASE_TAG" == v1.1.1-rc.4 || "$RELEASE_TAG" == v1.1.1-rc.5 ]];then mv -f "$SPEED_ENGINE.new" "$SPEED_ENGINE";fi
    mv -f "$BIN.new" "$BIN"
)
install_performance() (
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf -- "${tmp:-}"' EXIT
    curl -fsSL --retry 3 "https://raw.githubusercontent.com/yas-xray/yas-tunnel/v1.0.0/network-tuning.py" -o "$tmp/performance.py"
    printf '%s  %s\n' 'dd99ca640869581a8a41a7b7ceb32e7519fda9e1d8e5552d6beb49f8c29978b0' "$tmp/performance.py" | sha256sum --strict -c -
    install -d -m 0755 "$DATA"
    install -m 0700 "$tmp/performance.py" "$DATA/performance.py.new"
    mv -f "$DATA/performance.py.new" "$DATA/performance.py"
)
performance_units(){
    cat >/etc/systemd/system/yas-tunnel-performance.service <<UNIT
[Unit]
Description=yas-tunnel apply authorized network optimization policy
[Service]
Type=oneshot
UMask=0077
ExecStart=/usr/bin/python3 $DATA/performance.py sync
TimeoutStartSec=90
UNIT
    cat >/etc/systemd/system/yas-tunnel-performance.path <<UNIT
[Unit]
Description=Watch yas-tunnel network optimization policy
[Path]
PathChanged=$AGENT/performance-request.json
Unit=yas-tunnel-performance.service
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload
    systemctl enable --now yas-tunnel-performance.path
}
choose_port(){
  local candidate=$1 family=${2:-4}
  if [[ -z "$candidate" ]]; then "$BIN" pick-port --family "$family"; else "$BIN" pick-port --family "$family" --port "$candidate"; fi
}
agent_unit(){
  install -d -m 0700 "$AGENT/stealth/configs" "$AGENT/stealth/runtime"
  cat >/etc/systemd/system/yas-tunnel-agent.service <<UNIT
[Unit]
Description=yas-tunnel node
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
ExecStartPre=+/usr/bin/touch /run/xtables.lock
ExecStart=$BIN agent --config $AGENT/config.json --dir $AGENT
Restart=always
RestartSec=5
KillSignal=SIGINT
TimeoutStopSec=15
NoNewPrivileges=true
ProtectHome=true
PrivateTmp=true
ProtectSystem=strict
BindPaths=$AGENT/stealth/configs:/etc/ctunnel/tunnels $AGENT/stealth/runtime:/run/ctunnel
ReadWritePaths=$AGENT -/etc/ctunnel/tunnels -/run/ctunnel -/run/xtables.lock
[Install]
WantedBy=multi-user.target
UNIT
}
retirement_units(){
  install -d -m 0755 /usr/local/libexec
  cat >/usr/local/libexec/yas-tunnel-retire <<'RETIRE'
#!/usr/bin/env bash
set -Eeuo pipefail
DATA=/var/lib/yas-tunnel
AGENT="$DATA/agent"
BIN=/usr/local/bin/yas-tunnel
# Only a remote node with an authenticated, locally persisted retirement marker.
[[ ! -e "$DATA/panel" && -f "$AGENT/retire.json" && -f "$AGENT/config.json" ]]
systemctl stop yas-tunnel-agent.service
systemctl disable yas-tunnel-agent.service
"$BIN" cleanup --dir "$AGENT"
systemctl disable --now yas-tunnel-performance.path 2>/dev/null || true
systemctl stop yas-tunnel-performance.service 2>/dev/null || true
if [[ -f "$DATA/performance-state.json" ]];then python3 "$DATA/performance.py" restore;fi
rm -f /etc/systemd/system/yas-tunnel-performance.path /etc/systemd/system/yas-tunnel-performance.service
# Acknowledge only after the agent has stopped and owned network resources are gone.
# On failure leave the credential and marker intact for a safe retry.
"$BIN" retire-ack --config "$AGENT/config.json"
systemctl disable --now yas-tunnel-retire.path
rm -f /etc/systemd/system/yas-tunnel-agent.service /etc/systemd/system/yas-tunnel-retire.path /etc/systemd/system/yas-tunnel-retire.service
rm -f "$BIN" "$BIN.previous" "$BIN.new" /usr/local/libexec/yas-tunnel-retire /usr/local/libexec/yas-tunnel-udp-engine /usr/local/libexec/yas-tunnel-udp-engine.new /usr/local/libexec/yas-tunnel-udp-engine.previous /usr/local/libexec/yas-tunnel-udp-speed /usr/local/libexec/yas-tunnel-udp-speed.new /usr/local/libexec/yas-tunnel-udp-speed.previous
rm -rf -- "$DATA"
systemctl daemon-reload
printf 'Remote node removed. Project: https://github.com/yas-xray/yas-tunnel\n'
RETIRE
  chmod 0700 /usr/local/libexec/yas-tunnel-retire
  cat >/etc/systemd/system/yas-tunnel-retire.service <<'UNIT'
[Unit]
Description=yas-tunnel safe remote node removal
[Service]
Type=oneshot
ExecStart=/usr/local/libexec/yas-tunnel-retire
Restart=on-failure
RestartSec=20
UNIT
  cat >/etc/systemd/system/yas-tunnel-retire.path <<'UNIT'
[Unit]
Description=Watch for authorized yas-tunnel retirement
[Path]
PathExists=/var/lib/yas-tunnel/agent/retire.json
Unit=yas-tunnel-retire.service
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now yas-tunnel-retire.path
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
  if [[ $HOST == *:* || $HOST =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]];then san="IP:$HOST";else san="DNS:$HOST";fi
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -sha256 -nodes -days 3650     -subj '/CN=yas-tunnel private CA' -addext 'basicConstraints=critical,CA:TRUE,pathlen:0'     -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout "$PANEL/ca-key.pem" -out "$PANEL/ca.pem" >/dev/null 2>&1
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes     -subj "/CN=$HOST" -keyout "$PANEL/key.pem" -out "$PANEL/server.csr" >/dev/null 2>&1
  printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=%s\n' "$san" > "$PANEL/extensions.cnf"
  openssl x509 -req -in "$PANEL/server.csr" -CA "$PANEL/ca.pem" -CAkey "$PANEL/ca-key.pem"     -CAcreateserial -out "$PANEL/cert.pem" -days 825 -sha256 -extfile "$PANEL/extensions.cnf" >/dev/null 2>&1
  if [[ -n "$LOCAL_PORT" ]];then
    openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj '/CN=127.0.0.1' -keyout "$PANEL/local-key.pem" -out "$PANEL/local.csr" >/dev/null 2>&1
    printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:127.0.0.1\n' >"$PANEL/extensions.cnf"
    openssl x509 -req -in "$PANEL/local.csr" -CA "$PANEL/ca.pem" -CAkey "$PANEL/ca-key.pem" -CAserial "$PANEL/ca.srl" -out "$PANEL/local-cert.pem" -days 825 -sha256 -extfile "$PANEL/extensions.cnf" >/dev/null 2>&1
    rm -f "$PANEL/local.csr"
  fi
  rm -f "$PANEL/server.csr" "$PANEL/extensions.cnf"
}
display_host(){
    if [[ $HOST == *:* ]]; then printf '[%s]' "$HOST"; else printf '%s' "$HOST"; fi
}
host_from_config(){
    python3 - "$PANEL/panel.json" <<'PYHOST'
import json,sys
print(json.load(open(sys.argv[1]))["public_host"])
PYHOST
}
safe_host(){
    python3 - "$HOST" <<'PYVALID'
import ipaddress,re,sys
h=sys.argv[1]
try: ipaddress.ip_address(h)
except ValueError:
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]{0,252}",h) or h.endswith("."):sys.exit(1)
PYVALID
}
is_public_ip(){
    python3 - "$HOST" <<'PYIP'
import ipaddress,sys
try: sys.exit(0 if ipaddress.ip_address(sys.argv[1]).is_global else 1)
except ValueError: sys.exit(1)
PYIP
}
certbot_deploy_script(){
  cat >"$DATA/acme-deploy.sh" <<'HOOK'
#!/usr/bin/env bash
set -Eeuo pipefail
PANEL=/var/lib/yas-tunnel/panel
LINEAGE=/var/lib/yas-tunnel/acme/live/yas-tunnel-panel
owner=yas-panel
test -s "$LINEAGE/fullchain.pem"
test -s "$LINEAGE/privkey.pem"
openssl x509 -in "$LINEAGE/fullchain.pem" -noout -checkend 3600 >/dev/null
a=$(openssl x509 -in "$LINEAGE/fullchain.pem" -pubkey -noout | openssl sha256)
b=$(openssl pkey -in "$LINEAGE/privkey.pem" -pubout | openssl sha256)
[[ "$a" == "$b" ]]
cp -a "$PANEL/cert.pem" "$PANEL/.cert.previous"
cp -a "$PANEL/key.pem" "$PANEL/.key.previous"
install -m 0600 -o "$owner" -g "$owner" "$LINEAGE/fullchain.pem" "$PANEL/.cert.new"
install -m 0600 -o "$owner" -g "$owner" "$LINEAGE/privkey.pem" "$PANEL/.key.new"
mv -f "$PANEL/.cert.new" "$PANEL/cert.pem"
mv -f "$PANEL/.key.new" "$PANEL/key.pem"
if ! systemctl restart yas-tunnel-panel.service || ! sleep 2 || ! systemctl is-active --quiet yas-tunnel-panel.service;then
    mv -f "$PANEL/.cert.previous" "$PANEL/cert.pem"
    mv -f "$PANEL/.key.previous" "$PANEL/key.pem"
    systemctl restart yas-tunnel-panel.service || true
    exit 1
fi
rm -f "$PANEL/.cert.previous" "$PANEL/.key.previous"
HOOK
  chmod 0700 "$DATA/acme-deploy.sh"
}
enable_public_tls(){
    [[ $TLS_MODE != private ]] || return 1
    if ! is_public_ip;then echo "Public IP certificate unavailable for this address." >&2; return 1;fi
    if [[ -n $(ss -H -ltn 'sport = :80' 2>/dev/null) ]];then
        echo "TCP 80 is already in use; will not stop another service. Public IP certificate not requested." >&2;return 1
    fi
    if [[ ! -x "$DATA/acme-venv/bin/certbot" ]];then
        apt-get install -y python3-venv || return 1
        python3 -m venv "$DATA/acme-venv" || return 1
        "$DATA/acme-venv/bin/pip" --disable-pip-version-check install 'certbot>=5.4,<6' || return 1
    fi
    local certbot="$DATA/acme-venv/bin/certbot"
    install -d -m 0700 "$DATA/acme" "$DATA/acme-work" "$DATA/acme-logs" || return 1
    certbot_deploy_script || return 1
    local attempt_log
    attempt_log=$(mktemp)
    local cert_args=(certonly --standalone --ip-address "$HOST" --preferred-profile shortlived
      --cert-name yas-tunnel-panel --non-interactive --agree-tos --register-unsafely-without-email --keep-until-expiring
      --config-dir "$DATA/acme" --work-dir "$DATA/acme-work" --logs-dir "$DATA/acme-logs")
    if ! timeout 240 "$certbot" "${cert_args[@]}" >"$attempt_log" 2>&1;then
        cat "$attempt_log"
        if grep -qi 'No such authorization' "$attempt_log";then
            echo "ACME authorization was not found. Retrying once in 15 seconds."
            sleep 15
            timeout 240 "$certbot" "${cert_args[@]}" || { rm -f "$attempt_log"; return 1; }
        else
            rm -f "$attempt_log"; return 1
        fi
    else
        cat "$attempt_log"
    fi
    rm -f "$attempt_log"
    cat >/etc/systemd/system/yas-tunnel-tls-renew.service <<UNIT
[Unit]
Description=Renew yas-tunnel public IP HTTPS certificate
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=$certbot renew --non-interactive --cert-name yas-tunnel-panel --config-dir $DATA/acme --work-dir $DATA/acme-work --logs-dir $DATA/acme-logs --deploy-hook $DATA/acme-deploy.sh
UNIT
    cat >/etc/systemd/system/yas-tunnel-tls-renew.timer <<UNIT
[Unit]
Description=Check yas-tunnel certificate renewal twice daily
[Timer]
OnCalendar=*-*-* 00,12:00:00
RandomizedDelaySec=1800
Persistent=true
[Install]
WantedBy=timers.target
UNIT
    systemctl daemon-reload || return 1
    systemctl enable --now yas-tunnel-tls-renew.timer || return 1
    "$DATA/acme-deploy.sh" || return 1
    say "Public IP HTTPS certificate installed; renewal timer enabled."
    return 0
}
private_tls_notice(){
    echo "The panel is HTTPS-only, but the browser may not trust its private CA. Do not bypass certificate warnings."
    echo "Verify and trust only your own CA, or make TCP 80 reachable and run: bash <(curl -fsSL https://raw.githubusercontent.com/yas-xray/yas-tunnel/main/install.sh) tls"
    printf 'CA file: %s/ca.pem\n' "$PANEL"
    openssl x509 -in "$PANEL/ca.pem" -noout -fingerprint -sha256
}
agents_ready_for_tls(){
    # Older agents trust only the deployment's private CA. Do not disconnect them.
    python3 - "$PANEL/database.json" <<'PYAGENTS'
import json,sys
db=json.load(open(sys.argv[1]))
old=[n["name"] for n in db["nodes"].values() if n.get("auth_hash") and not (n.get("report") or {}).get("supports_public_ca",False)]
if old:
    print("Update these enrolled agents and wait for their check-in before changing TLS:",", ".join(old))
    sys.exit(1)
PYAGENTS
}

case "$MODE" in
  panel|node)
    if [[ -e "$AGENT/config.json" || -e "$PANEL/panel.json" ]]; then echo "Already installed. Use update instead; existing settings were not changed." >&2;exit 1;fi
    quiet_start
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y ca-certificates curl openssl iproute2 iputils-ping iperf3 kmod python3 iptables
    progress 25
    install -d -m 0755 "$DATA"
    install -d -m 0700 "$AGENT"
    install_performance
    download
    performance_units
    progress 50
    modprobe tun 2>/dev/null || true
    modprobe ip_gre 2>/dev/null || true
    modprobe fou 2>/dev/null || true
    modprobe ip6_gre 2>/dev/null || true
    modprobe fou6 2>/dev/null || true
    if [[ $MODE == panel ]];then
      [[ "$TLS_MODE" == auto || "$TLS_MODE" == private ]] || { echo "Use --tls-mode auto or private.";exit 1; }
      AUTO4=$("$BIN" detect-ip --family 4)
      AUTO6=$("$BIN" detect-ip --family 6)
      HOST=${HOST:-${AUTO4:-$AUTO6}}
      NAT=0
      if [[ "$FORCE_NAT" == yes || -n "$PUBLIC_PORT" || ( -z "$AUTO4" && -z "$AUTO6" ) ]];then
        NAT=1
        [[ -n "$HOST" ]] || HOST=$(ask 'Public IPv4 or hostname forwarded to this NAT server: ')
        [[ -n "$HOST" ]] || { echo "A reachable public address is required behind NAT.";exit 1; }
        [[ -n "$OUTER" || -n "$OUTER6" ]] || {
          if [[ "$HOST" == *:* ]];then OUTER6=$HOST
          elif [[ "$HOST" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]];then OUTER=$HOST
          else OUTER=$(ask 'Public tunnel IPv4: ');fi
        }
      fi
      [[ -n "$HOST" ]] || { echo "A public panel address is required.";exit 1; }
      safe_host || { echo "Invalid host.";exit 1; }
      if [[ -z "$AUTO4" && -z "$AUTO6" && -z "$OUTER" && -z "$OUTER6" ]];then
        echo "No public address found for tunnels; specify --outer or --outer6.";exit 1
      fi
      family=4; [[ "$HOST" != *:* ]] || family=6
      if (( NAT ));then
        # One-to-one forwarded ports can use an automatically allocated port.
        [[ -n "$PANEL_PORT" ]] || PANEL_PORT=$(ask 'Local panel port [Enter = auto]: ')
        PANEL_PORT=$(choose_port "$PANEL_PORT" "$family")
        [[ -n "$PUBLIC_PORT" ]] || PUBLIC_PORT=$(ask "Public forwarded port [Enter = $PANEL_PORT]: ")
      fi
      PANEL_PORT=$(choose_port "$PANEL_PORT" "$family")
      PUBLIC_PORT=${PUBLIC_PORT:-$PANEL_PORT}
      chosen_agent_port=$AGENT_PORT
      AGENT_PORT=$(choose_port "$AGENT_PORT")
      if [[ $AGENT_PORT == "$PANEL_PORT" ]];then
        [[ -z "$chosen_agent_port" ]] || { echo "Panel and local node ports must differ.";exit 1; }
        while [[ $AGENT_PORT == "$PANEL_PORT" ]]; do AGENT_PORT=$(choose_port "");done
      fi
      if (( NAT ));then
        LOCAL_PORT=$(choose_port "")
        while [[ "$LOCAL_PORT" == "$PANEL_PORT" || "$LOCAL_PORT" == "$AGENT_PORT" ]];do LOCAL_PORT=$(choose_port "");done
      fi
      password=$("$BIN" generate-password)
      install -d -m 0700 "$PANEL"
      certs
      args=(--dir "$PANEL" --host "$HOST" --port "$PANEL_PORT" --agent-port "$AGENT_PORT" --cert "$PANEL/ca.pem")
      [[ -z "$LOCAL_PORT" ]] || args+=(--local-port "$LOCAL_PORT")
      args+=(--public-port "$PUBLIC_PORT")
      [[ -z "$OUTER" ]] || args+=(--outer "$OUTER")
      [[ -z "$OUTER6" ]] || args+=(--outer6 "$OUTER6")
      YAS_ADMIN_PASSWORD="$password" "$BIN" init-panel "${args[@]}"
      mv "$PANEL/local-agent.json" "$AGENT/config.json"
      # Keep the CA signing key outside the web service's writable directory.
      mv "$PANEL/ca-key.pem" "$DATA/ca-key.pem"
      if ! id yas-panel >/dev/null 2>&1;then
        useradd --system --no-create-home --shell /usr/sbin/nologin yas-panel
        id -u yas-panel > "$DATA/panel-user-created"
      fi
      chown -R yas-panel:yas-panel "$PANEL"
      panel_unit
      agent_unit
      progress 70
      start_units yas-tunnel-panel.service yas-tunnel-agent.service
      progress 85
      private_notice=0
      if ! enable_public_tls;then private_notice=1;fi
      quiet_finish
      printf 'Panel URL: https://%s:%s\nPassword: %s\n' "$(display_host)" "${PUBLIC_PORT:-$PANEL_PORT}" "$password"
      if (( private_notice ));then private_tls_notice;fi
    else
      if [[ -n "$CA_HASH" ]];then
        # Public CA only: exact fingerprint is verified before any enrollment
        # credential is sent. No trust bypass for management requests.
        ca_tmp=$(mktemp "$AGENT/ca-bootstrap.XXXXXXXX")
        if ! curl --insecure --proto '=https' --max-time 15 --max-filesize 65536 -fsS "$URL/api/bootstrap-ca" -o "$ca_tmp" ||
           [[ "$(sha256sum "$ca_tmp" | cut -d' ' -f1)" != "$CA_HASH" ]];then
          rm -f "$ca_tmp"; echo "Panel CA fingerprint mismatch or unreachable panel.";exit 1
        fi
        CA_HEX=$(python3 -c 'import sys; print(open(sys.argv[1],"rb").read().hex())' "$ca_tmp")
        rm -f "$ca_tmp"
      fi
      [[ -n "$URL" && -n "$ID" && -n "$ENROLLMENT" && -n "$CA_HEX" ]] || { echo "Use the installation command generated in Nodes.";exit 1; }
      AGENT_PORT=$(choose_port "${AGENT_PORT:-$PANEL_PORT}")
      "$BIN" init-node --config "$AGENT/config.json" --panel-url "$URL" --id "$ID" --enrollment "$ENROLLMENT" --ca-hex "$CA_HEX" --port "$AGENT_PORT"
      agent_unit
      retirement_units
      progress 80
      start_units yas-tunnel-agent.service
      quiet_finish
      printf 'Node installed. Check enrollment in the panel.\nNode port: %s\nPanel: %s\n' "$AGENT_PORT" "$URL"
    fi
    ;;
  update)
    [[ -x "$BIN" && -e "$AGENT/config.json" ]] || { echo "Nothing installed.";exit 1; }
    quiet_start
    if ! command -v iptables >/dev/null; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y iptables
    fi
    modprobe tun 2>/dev/null || true
    install_performance
    performance_units
    progress 25
    cp -a "$BIN" "$BIN.previous"
    if [[ -f "$ENGINE" ]];then
        cp -a "$ENGINE" "$ENGINE.previous"
        ENGINE_WAS_PRESENT=1
    fi
    if [[ -f "$SPEED_ENGINE" ]];then
        cp -a "$SPEED_ENGINE" "$SPEED_ENGINE.previous"
        SPEED_WAS_PRESENT=1
    fi
    UPDATE_ARMED=1
    download
    "$BIN" version
    progress 60
    [[ ! -e /etc/systemd/system/yas-tunnel-agent.service ]] || cp -a /etc/systemd/system/yas-tunnel-agent.service "$DATA/agent-unit.previous"
    agent_unit
    systemctl daemon-reload
    if [[ ! -e "$PANEL/panel.json" ]];then retirement_units;fi
    failed=0
    if [[ -e "$PANEL/panel.json" ]];then systemctl restart yas-tunnel-panel.service || failed=1;fi
    systemctl restart yas-tunnel-agent.service || failed=1
    sleep 2
    if (( failed )) || ! systemctl is-active --quiet yas-tunnel-agent.service || { [[ -e "$PANEL/panel.json" ]] && ! systemctl is-active --quiet yas-tunnel-panel.service; };then
      echo "Update failed. Inspect service logs." >&2;exit 1
    fi
    UPDATE_ARMED=0
    rm -f "$BIN.previous" "$DATA/agent-unit.previous" "$ENGINE.previous" "$SPEED_ENGINE.previous"
    progress 85
    private_notice=0
    if [[ -e "$PANEL/panel.json" ]];then
      HOST=$(host_from_config)
      PANEL_PORT=$(python3 -c 'import json; d=json.load(open("/var/lib/yas-tunnel/panel/panel.json")); print(d.get("public_port") or d["bind_port"])')
      if [[ "$TLS_MODE" != private ]] && ! systemctl is-active --quiet yas-tunnel-tls-renew.timer;then
        sleep 6
        if agents_ready_for_tls;then
          if ! enable_public_tls;then private_notice=1;fi
        fi
      fi
      quiet_finish
      printf 'Panel URL: https://%s:%s\nPassword: unchanged\n' "$(display_host)" "$PANEL_PORT"
      if (( private_notice ));then private_tls_notice;fi
    else
      quiet_finish
      echo 'Node updated. Existing configuration retained.'
    fi
    ;;
  tls)
    [[ -e "$PANEL/panel.json" && -x "$BIN" ]] || { echo "Panel not installed.";exit 1; }
    [[ $("$BIN" tls-capability) == public-ca-v1 ]] || { echo "Update yas-tunnel before migrating TLS.";exit 1; }
    HOST=$(host_from_config)
    agents_ready_for_tls
    enable_public_tls || { private_tls_notice;exit 1; }
    ;;
  tune)
    [[ -x "$BIN" && -f "$AGENT/config.json" ]] || { echo "Install yas-tunnel first.";exit 1; }
    [[ ! -e "$DATA/performance-state.json" ]] || { echo "A profile already exists. Restore it first.";exit 1; }
    echo "This changes host-wide TCP settings, including other services. Existing active qdiscs are not replaced."
    [[ "$(ask 'Apply optional tuning? Type YES: ')" == YES ]] || { echo "Cancelled.";exit 1; }
    install_performance
    python3 "$DATA/performance.py" apply
    ;;
  restore-tuning)
    [[ -f "$DATA/performance-state.json" ]] || { echo "No managed tuning profile.";exit 0; }
    python3 "$DATA/performance.py" restore
    ;;
  remove-node)
    [[ -x "$BIN" && -f "$AGENT/config.json" && ! -e "$PANEL/panel.json" ]] || { echo "This command is only for a remote node.";exit 1; }
    answer=$(ask 'Remove this node and its managed tunnels from both endpoints? Type YES: ')
    [[ $answer == YES ]] || { echo "Cancelled.";exit 1; }
    "$BIN" request-node-removal --config "$AGENT/config.json"
    say 'Removal requested. The node stays online until all involved servers acknowledge tunnel cleanup.'
    echo 'If a peer is offline, reconnect it. This node will uninstall itself automatically when safe.'
    ;;
  uninstall)
    [[ -e "$PANEL/panel.json" ]] || { echo "No web panel installed. Remove a remote node through its panel.";exit 1; }
    answer=$(ask 'Remove this panel, all associated tunnels and remote nodes permanently? Type YES: ')
    [[ $answer == YES ]] || { echo "Cancelled.";exit 1; }
    [[ -x "$BIN" && -e "$AGENT/config.json" ]] || { echo "Missing local agent configuration. Repair or update before removal.";exit 1; }
    # Keep panel online until both endpoints and all other nodes acknowledge cleanup.
    "$BIN" shutdown-network --config "$AGENT/config.json"
    systemctl disable --now yas-tunnel-tls-renew.timer 2>/dev/null || true
    systemctl stop yas-tunnel-tls-renew.service 2>/dev/null || true
    systemctl disable --now yas-tunnel-agent.service
    "$BIN" cleanup --dir "$AGENT"
    systemctl disable --now yas-tunnel-performance.path 2>/dev/null || true
    systemctl stop yas-tunnel-performance.service 2>/dev/null || true
    if [[ -f "$DATA/performance-state.json" ]];then python3 "$DATA/performance.py" restore;fi
    rm -f /etc/systemd/system/yas-tunnel-performance.path /etc/systemd/system/yas-tunnel-performance.service
    systemctl disable --now yas-tunnel-panel.service
    # Remove only our dedicated units/files, never shared packages or arbitrary routes.
    systemctl disable --now yas-tunnel-retire.path 2>/dev/null || true
    rm -f /etc/systemd/system/yas-tunnel-agent.service /etc/systemd/system/yas-tunnel-panel.service /etc/systemd/system/yas-tunnel-tls-renew.service /etc/systemd/system/yas-tunnel-tls-renew.timer /etc/systemd/system/yas-tunnel-retire.path /etc/systemd/system/yas-tunnel-retire.service "$BIN" "$BIN.previous" "$BIN.new" /usr/local/libexec/yas-tunnel-retire /usr/local/libexec/yas-tunnel-udp-engine /usr/local/libexec/yas-tunnel-udp-engine.new /usr/local/libexec/yas-tunnel-udp-engine.previous /usr/local/libexec/yas-tunnel-udp-speed /usr/local/libexec/yas-tunnel-udp-speed.new /usr/local/libexec/yas-tunnel-udp-speed.previous
    if [[ -f "$DATA/panel-user-created" ]] && [[ "$(id -u yas-panel 2>/dev/null)" == "$(cat "$DATA/panel-user-created")" ]];then
      userdel yas-panel
    fi
    rm -rf -- "$DATA"
    systemctl daemon-reload
    say 'Uninstalled yas-tunnel and its managed network resources'
    ;;
  *) echo "Usage: install.sh [panel | node | update | tls | tune | restore-tuning | remove-node | uninstall]";exit 1;;
esac
printf '\nProject: %s\n' "$REPO"
