"""Event-driven admission on host2. Count runs by cwd, like unionkit/slot_owners.py."""
import os, socket, select
from pathlib import Path

def active():
    jobs = {}
    for p in Path('/proc').glob('[0-9]*'):
        try:
            if (p/'comm').read_text().strip() != 'innovus' or (p/'stat').read_text().split()[2] == 'Z':
                continue
            key = os.readlink(p/'cwd')
            jobs.setdefault(key, []).append(os.pidfd_open(int(p.name)))
        except (FileNotFoundError, ProcessLookupError, PermissionError):
            continue
    return jobs

if __name__ == '__main__':
    assert socket.gethostname().split('.')[0] == 'host2'
    while True:
        runs = active()
        print("host2 Innovus runs", len(runs), "cap 2", flush=True)
        if len(runs) < 2:
            break
        fds = [fd for group in runs.values() for fd in group]
        select.select(fds, [], [])
        for fd in fds:
            os.close(fd)
