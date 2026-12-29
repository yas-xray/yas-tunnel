#!/usr/bin/env bash
set -Eeuo pipefail
tmp=$(mktemp -d -p "$PWD"); trap 'rm -rf "$tmp"' EXIT
BIN="$tmp/core"; ENGINE="$tmp/engine"; SPEED_ENGINE="$tmp/speed"; DATA="$tmp/data"; PANEL="$DATA/panel"
mkdir -p "$PANEL"
systemctl(){ :; }
printf oldcore >"$BIN.previous"; printf oldengine >"$ENGINE.previous"; printf oldspeed >"$SPEED_ENGINE.previous"
printf newcore >"$BIN"; printf newengine >"$ENGINE"; printf newspeed >"$SPEED_ENGINE"
ENGINE_WAS_PRESENT=1; SPEED_WAS_PRESENT=1; UPDATE_ARMED=1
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

rollback_update
[[ $(cat "$BIN") == oldcore && $(cat "$ENGINE") == oldengine && $(cat "$SPEED_ENGINE") == oldspeed && $UPDATE_ARMED == 0 ]]
rm -f "$ENGINE" "$SPEED_ENGINE"
printf oldcore >"$BIN.previous"; printf newcore >"$BIN"; printf newengine >"$ENGINE"; printf newspeed >"$SPEED_ENGINE"
ENGINE_WAS_PRESENT=0; SPEED_WAS_PRESENT=0; UPDATE_ARMED=1
rollback_update
[[ $(cat "$BIN") == oldcore && ! -e "$ENGINE" && ! -e "$SPEED_ENGINE" && $UPDATE_ARMED == 0 ]]
echo 'PASS: rollback restores all installed binaries and removes newly added helpers.'
