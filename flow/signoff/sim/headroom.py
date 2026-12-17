"""Wait for Innovus process exits on host3 while the host is over the limit."""
import os,select,socket
from pathlib import Path
if socket.gethostname().split('.')[0]=='host3':
 while os.getloadavg()[0]>=40:
  fds=[]
  for p in Path('/proc').glob('[0-9]*'):
   try:
    if (p/'comm').read_text().strip() in ('innovus','dc_shell','vcs','simv') and (p/'stat').read_text().split()[2]!='Z':
     fds.append(os.pidfd_open(int(p.name)))
   except OSError:pass
  print('WAIT_host3',os.getloadavg(),len(fds),flush=True)
  if not fds:raise SystemExit(40)
  select.select(fds,[],[])
  for fd in fds:os.close(fd)
