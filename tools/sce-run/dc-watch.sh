#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: dc-watch.sh DC_LOG DC_PGID EVIDENCE_DIR

Watch an append-only log from a DC process group started by this user with
setsid. On SCL-200 or SYNDB-30, record FAILFAST.txt and send TERM to that
group. Exit after the group is gone. Status 0 means no trigger, 1 means
fail-fast, and 2 means an invalid invocation or a watch error.

For formal runs, use the following pattern in the DC run directory after
loading Synopsys. For tools/syn.sh or syn2.sh, run the watcher on the same
host as DC. Use the same pattern inside a sce-run.sh command and pass its
scratch directory as the evidence location so FAILFAST.txt is sealed.

    setsid --wait bash -c 'printf "%s\n" "$$" > dc.pgid; exec dc_shell -f syn_sce290.tcl' > dc.log 2>&1 &
    launcher=$!
    until [[ -s dc.pgid ]] || ! kill -0 "$launcher" 2>/dev/null; do sleep 0.05; done
    dc_status=0
    watch_status=2
    if [[ -s dc.pgid ]]; then
        /path/to/tools/sce-run/dc-watch.sh dc.log "$(cat dc.pgid)" . &
        watcher=$!
        wait "$launcher" || dc_status=$?
        watch_status=0
        wait "$watcher" || watch_status=$?
    else
        wait "$launcher" || dc_status=$?
    fi

Check both statuses. Use a fresh run directory for each invocation.
EOF
}

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
    usage
    exit 0
fi
if (($# != 3)); then
    usage >&2
    exit 2
fi

exec python3 -B - "$@" <<'PY'
from datetime import datetime
import os
from pathlib import Path
import re
import signal
import stat
import sys
import time

TOKEN = re.compile(rb"(?<![\w-])(SCL-200|SYNDB-30)(?![\w-])")
INTERVAL = 0.2


def group_alive(pgid):
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    return True


def own_leader(pgid, log_stat):
    proc = Path("/proc") / str(pgid)
    try:
        fields = (proc / "stat").read_text().rsplit(") ", 1)[1].split()
        uid = proc.stat().st_uid
        outputs = [(proc / "fd" / fd).stat() for fd in ("1", "2")]
    except FileNotFoundError:
        if not group_alive(pgid):
            return None
        raise ValueError(f"cannot verify DC session leader {pgid}") from None
    if uid != os.geteuid() or fields[2:4] != [str(pgid)] * 2:
        raise ValueError(f"PGID {pgid} is not an owned session leader")
    if not any(os.path.samestat(log_stat, output) for output in outputs):
        raise ValueError(f"PGID {pgid} does not write to this log")
    return fields[19]


def trigger(stream, pgid):
    partial = b""
    while True:
        line = stream.readline()
        if not line:
            if group_alive(pgid):
                time.sleep(INTERVAL)
                continue
            # Consume the final write if DC exited immediately after our read.
            line = stream.readline()
        partial += line
        if not line or partial.endswith(b"\n"):
            if match := TOKEN.search(partial):
                return match[1].decode(), partial.decode(errors="replace").rstrip()
            if not line:
                return None
            partial = b""


def watch(log, pgid, evidence):
    # The launch creates the log before starting the owned DC process.
    fd = os.open(log, os.O_RDONLY | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as stream:
        log_stat = os.fstat(fd)
        if not stat.S_ISREG(log_stat.st_mode):
            raise ValueError("DC_LOG must be a regular file")
        owner = own_leader(pgid, log_stat) if group_alive(pgid) else None
        match = trigger(stream, pgid)
    if match is None:
        return 0

    code, line = match
    evidence.mkdir(parents=True, exist_ok=True)
    (evidence / "FAILFAST.txt").write_text(
        f"trigger={code}\npgid={pgid}\ntimestamp={datetime.now().astimezone().isoformat(timespec='seconds')}\n"
        f"log={log.resolve()}\n{line}\n"
    )
    if owner is not None and group_alive(pgid):
        # Reject a recycled group. A vanished leader can leave owned workers
        # in the original group, so the signal may still be needed.
        try:
            fields = (Path("/proc") / str(pgid) / "stat").read_text().rsplit(") ", 1)[1].split()
        except FileNotFoundError:
            fields = None
        if fields is not None and fields[19] != owner:
            raise ValueError(f"PGID {pgid} changed during the watch")
        try:
            os.killpg(pgid, signal.SIGTERM)
        except ProcessLookupError:
            pass
    while group_alive(pgid):
        time.sleep(INTERVAL)
    return 1


try:
    _, log, pid, evidence = sys.argv
    if not re.fullmatch(r"[1-9][0-9]{0,9}", pid):
        raise ValueError("DC_PGID must be a positive process group ID")
    pgid = int(pid)
    if not 1 < pgid < 2**31 or pgid == os.getpgrp():
        raise ValueError("refusing DC_PGID 1, out-of-range values, or the watcher's own group")
    sys.exit(watch(Path(log), pgid, Path(evidence)))
except (OSError, ValueError) as error:
    print(f"dc-watch: {error}", file=sys.stderr)
    sys.exit(2)
PY
