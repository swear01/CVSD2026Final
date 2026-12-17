"""Run on the host that creates the ticket. Handle atomic rename and existing scores."""
import ctypes,os,sys,socket,subprocess,select,time
from pathlib import Path
root=Path.home()/'.local/state/r1540x/w1-exec/dbt100'
rank=Path.home()/'.local/state/r1540x/w4-exec/kit/rank.py'
lib=ctypes.CDLL(None,use_errno=True)
def await_event(predicate,where,timeout=15000):
    fd=lib.inotify_init1(os.O_CLOEXEC)
    if fd<0:raise OSError(ctypes.get_errno(),'inotify_init1')
    watched=set()
    deadline=time.monotonic()+timeout
    try:
        while True:
            folder=where()
            if folder not in watched:
                wd=lib.inotify_add_watch(fd,os.fsencode(folder),0x100|0x80|0x8|0x2)
                if wd<0:raise OSError(ctypes.get_errno(),str(folder))
                watched.add(folder)
                continue
            if predicate():return
            if not select.select([fd],[],[],max(0,deadline-time.monotonic()))[0]:raise TimeoutError(str(folder))
            os.read(fd,65536)
    finally:os.close(fd)
def publish(ticket):
    decision=ticket/'decision'
    if decision.is_file():
        assert decision.read_text().strip()=='route'
        print('ALREADY_ROUTE',ticket,flush=True)
        return
    if (ticket/'exit').exists():raise RuntimeError('Closed ticket '+str(ticket))
    subprocess.run([sys.executable,'-B',str(rank),'--all','--publish',str(ticket)],check=True)
    assert decision.read_text().strip()=='route'
    print('ROUTE_CONFIRMED',ticket,flush=True)
def main():
    target=Path(sys.argv[1]).resolve()
    assert target.parent==root/'ds' and target.name.endswith('_aims35')
    print('ARMED',socket.gethostname(),target,flush=True)
    await_event(lambda:(target/'draw.score').is_file() or (target/'exit').exists(),
                lambda:target if target.is_dir() else target.parent)
    publish(target)
if __name__=='__main__':main()
