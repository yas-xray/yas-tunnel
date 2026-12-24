#!/usr/bin/env python3
"""Opt-in host TCP tuning; snapshot and restore only our own changes."""
import fcntl
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

STATE = Path("/var/lib/yas-tunnel/performance-state.json")
CONF = Path("/etc/sysctl.d/90-yas-tunnel-performance.conf")
MODULE = Path("/etc/modules-load.d/yas-tunnel-bbr.conf")
REQUEST = STATE.parent / "agent/performance-request.json"
STATUS = STATE.parent / "agent/performance-status.json"
LOCK = STATE.parent / "performance.lock"

def exists(path):
    return os.path.lexists(path)

def read(key):
    try:
        return " ".join(Path("/proc/sys", key.replace(".", "/")).read_text().split())
    except OSError:
        return None

def write(key, value):
    p = subprocess.run(["sysctl", "-w", f"{key}={value}"], capture_output=True, text=True)
    return p.returncode == 0 and read(key) == value

def save(state, destination=None):
    destination = destination or STATE
    fd, path = tempfile.mkstemp(dir=destination.parent, prefix=".performance-")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(state, f, indent=2)
            f.flush()
            os.fsync(f.fileno())
        os.replace(path, destination)
    finally:
        if os.path.exists(path):
            os.unlink(path)

def create(path, content):
    with path.open("x") as f:
        f.write(content)

def plan():
    ram = int(Path("/proc/meminfo").read_text().splitlines()[0].split()[1])
    cap = 64 * 1024**2 if ram >= 2*1024**2 else 32 * 1024**2 if ram >= 1024**2 else 16 * 1024**2
    values = {}
    def add(key, transform):
        before = read(key)
        if before is None:
            return
        try:
            after = str(transform(before))
        except (ValueError, IndexError):
            return
        if before != after:
            values[key] = {"before":before, "after":after}
    for key, floor in {
        "net.core.rmem_max":cap, "net.core.wmem_max":cap,
        "net.core.netdev_max_backlog":16384, "net.core.netdev_budget":600,
        "net.core.netdev_budget_usecs":8000, "net.core.somaxconn":65535,
        "net.ipv4.tcp_max_syn_backlog":65535, "net.ipv4.tcp_max_orphans":262144,
        "fs.nr_open":4194304,
        "net.netfilter.nf_conntrack_max":262144 if ram>=1024**2 else 65536,
    }.items():
        add(key, lambda v, floor=floor: max(int(v), floor))
    for key in ["net.ipv4.tcp_rmem", "net.ipv4.tcp_wmem"]:
        add(key, lambda v:" ".join(v.split()[:2]+[str(max(int(v.split()[2]),cap))]))
    add("net.ipv4.tcp_mtu_probing", lambda v:max(int(v),1))
    add("net.ipv4.tcp_fastopen", lambda v:int(v)|3)
    add("net.ipv4.tcp_slow_start_after_idle", lambda _:0)
    add("net.core.default_qdisc", lambda _:"fq")
    if "bbr" in (read("net.ipv4.tcp_available_congestion_control") or "").split():
        add("net.ipv4.tcp_congestion_control", lambda _:"bbr")
    return values

def apply():
    if any(exists(p) for p in (STATE, CONF, MODULE)):
        raise RuntimeError("Existing tuning state/configuration detected; restore it or inspect the files first.")
    subprocess.run(["modprobe", "tcp_bbr"], capture_output=True)
    values = plan()
    state = {"values":values, "config":None, "module":None}
    save(state)
    successful = {}
    for key, change in values.items():
        if read(key) != change["before"]:
            print(f"Skipped changed setting: {key}")
        elif write(key, change["after"]):
            successful[key] = change
            print(f"{key} = {change['after']}")
        else:
            print(f"Unsupported or rejected: {key}")
    # Preserve the initial snapshot for recovery if interrupted before this point.
    state["values"] = successful
    state["config"] = "# yas-tunnel opt-in performance settings\n" + "".join(
        f"{key} = {change['after']}\n" for key, change in successful.items())
    if "net.ipv4.tcp_congestion_control" in successful:
        state["module"] = "tcp_bbr\n"
    save(state)
    if state["module"]:
        create(MODULE, state["module"])
    create(CONF, state["config"])
    print("Performance profile applied. Existing active qdiscs are not replaced.")

def restore():
    if not exists(STATE):
        if exists(CONF) or exists(MODULE):
            raise RuntimeError("Tuning file exists without its snapshot; inspect manually.")
        print("No managed tuning profile.")
        return
    state = json.loads(STATE.read_text())
    for path, key in [(CONF,"config"),(MODULE,"module")]:
        if exists(path) and (path.is_symlink() or state[key] is None or path.read_text()!=state[key]):
            raise RuntimeError(f"{path} was modified externally; refusing to remove it.")
    for path in (CONF,MODULE):
        if exists(path):
            path.unlink()
    failures=[]
    for key, change in reversed(list(state["values"].items())):
        current = read(key)
        if current == change["after"]:
            if not write(key,change["before"]):
                failures.append(key)
        elif current != change["before"]:
            print(f"Preserving externally changed setting: {key}")
    if failures:
        raise RuntimeError("Could not restore: "+", ".join(failures)+"; snapshot retained.")
    STATE.unlink()
    print("Managed performance profile restored. BBR module is not unloaded.")

def sync():
    # The authenticated agent can request only an on/off policy and revision.
    # No shell commands, sysctl keys, or paths are accepted from the network.
    policy = json.loads(REQUEST.read_text())
    if (set(policy) != {"enabled", "revision"} or type(policy["enabled"]) is not bool
            or type(policy["revision"]) is not int or not 1 <= policy["revision"] <= 2**64-1):
        raise RuntimeError("Invalid optimization policy.")
    error = None
    try:
        if policy["enabled"]:
            if not exists(STATE):
                apply()
            state = json.loads(STATE.read_text())
            for path, key in [(CONF,"config"),(MODULE,"module")]:
                expected = state[key]
                if (expected is not None and (not exists(path) or path.is_symlink() or path.read_text()!=expected)
                        or expected is None and exists(path)):
                    raise RuntimeError(f"Existing profile is incomplete or modified: {path}. Restore or inspect it first.")
            if state["config"] is None:
                raise RuntimeError("Incomplete performance snapshot; restore before applying.")
            if any(read(k) != c["after"] for k,c in state["values"].items()):
                raise RuntimeError("Some managed settings differ from the saved profile; external changes were preserved.")
        else:
            restore()
    except Exception as e:
        error = str(e)
    save({"policy":policy,"error":error}, STATUS)
    if error:
        print(error, file=sys.stderr)

if __name__ == "__main__":
    if os.geteuid() or len(sys.argv)!=2 or sys.argv[1] not in ("apply","restore","sync"):
        sys.exit("Run as root: network-tuning.py apply|restore|sync")
    try:
        # Serialize CLI changes and web policy requests.
        with LOCK.open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            {"apply":apply,"restore":restore,"sync":sync}[sys.argv[1]]()
    except Exception as e:
        sys.exit(str(e))
