#!/bin/bash
# scoreboard.sh [--since HH:MM] : read-only table of R1540 draws on host2/host3/host4.
# Scans /var/tmp/r1540_w1e_dbt100_cts_oc_*_aims35.* per host; scores from the shared
# $DS/<name>_aims35/raw/{g2.txt,qarc.txt}. Sorted by mtime (score file, else DB dir).
# Env: HOSTS (default "host2 host3 host4"), DS (score root).
set -u
since=""
while [ $# -gt 0 ]; do
  case $1 in
    --since) since=${2:?HH:MM}; shift 2;;
    -h|--help) sed -n '2,6p' "$0"; exit 0;;
    *) echo "usage: $0 [--since HH:MM]" >&2; exit 2;;
  esac
done
HOSTS=${HOSTS:-"host2 host3 host4"}
DS=${DS:-$HOME/.local/state/r1540x/w1-exec/dbt100/ds}
tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
for h in $HOSTS; do
  timeout 60 ssh -n "$h" 'for d in /var/tmp/r1540_w1e_dbt100_cts_oc_*_aims35.*; do
      [ -d "$d" ] || continue
      s=cts; [ -d "$d/DBS" ] && ls "$d/DBS" 2>/dev/null | grep -qx route && s=route
      echo "$d $s $(stat -c %Y "$d")"
    done' 2>/dev/null | sed "s/^/$h /" >> "$tmp"
done
python3 -I - "$DS" "$tmp" "$since" <<'PY'
import sys,os,re,time
ds,lst,since=sys.argv[1:4]
rows=[]
for l in open(lst):
    h,d,stg,mt=l.split(); mt=int(mt)
    b=os.path.basename(d)
    m=re.match(r'r1540_w1e_dbt100_cts_(oc_.*)_aims35\.\w+$',b)
    if not m: continue
    name=m.group(1)
    sm=re.match(r'(oc_.*?)_(\d{4})(c\w+)$',name)
    cand,seed=(sm.group(1),sm.group(2)) if sm else (name,'?')
    sd=os.path.join(ds,name+'_aims35'); raw=sd+'/raw'
    g=raw+'/g2.txt'; r2r=ice=tns=low=wep='-'; mq='-'
    if os.path.exists(sd+'/done') and os.path.exists(g):
        stg='done'; mt=int(os.path.getmtime(g))
        t=open(g).readline()
        for k,v in re.findall(r'(r2r|icgE|tns|low)\s+([+-]?[\d.]+)',t):
            if k=='r2r': r2r=v
            elif k=='icgE': ice=v
            elif k=='tns': tns=v
            elif k=='low': low=v
        w=t.split(); wep=w[-1] if w else '-'
    q=raw+'/qarc.txt'
    if os.path.exists(q):
        mm=re.search(r'top \[\((\d\.\d+)',open(q).read()); mq=mm.group(1) if mm else '-'
    rows.append((mt,[cand,seed,h,stg,r2r,ice,tns,low,mq,wep,time.strftime('%m-%d %H:%M',time.localtime(mt))]))
if since:
    hh,mi=map(int,since.split(':')); n=time.localtime()
    cut=time.mktime((n.tm_year,n.tm_mon,n.tm_mday,hh,mi,0,0,0,-1))
    if cut>time.time(): cut-=86400
    rows=[r for r in rows if r[0]>=cut]
rows.sort(key=lambda r:r[0])
hdr=['candidate','seed','host','stage','r2r','icgE','tns','SRAMlow','maxQ','worst_endpoint','mtime']
t=[hdr]+[r[1] for r in rows]
w=[max(len(x[i]) for x in t) for i in range(len(hdr))]
for x in t: print('  '.join(c.ljust(w[i]) for i,c in enumerate(x)).rstrip())
PY
