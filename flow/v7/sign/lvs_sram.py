"""Classify only an SRAM-only ICV mismatch. The raw LVS verdict stays separate."""
import os
import re, sys
from collections import Counter
from pathlib import Path

EVIDENCE = Path.home() / ".local/state/r1540x/signoff/r1540_sk_iPbPeb7Y"
V20 = Path.home() / ".local/state/eco1550b/gates_fx2/lvs"


def ports(text, kind):
    match = re.search(rf"ERROR: \d+ unmatched {kind} blackbox ports\n(.*?)(?:\nERROR:|\n=|\Z)", text, re.S)
    if not match:
        return None
    names = []
    armed = False
    for line in match.group(1).splitlines():
        if line.strip() == "--------------------":
            armed = True
            continue
        if not armed:
            continue
        if not line.strip():
            break
        names.append(line.strip())
    return names


def top(text):
    found = re.findall(r"(?m)^\s*(\d+) Unmatched (schematic|layout) (instance|net|port)\s*$", text)
    return tuple((int(n), side, what) for n, side, what in found)


def signature(root):
    err = (root / "lvs_errors.txt").read_text(errors="replace")
    res = (root / "results.txt").read_text(errors="replace")
    counts = {}
    for kind in ("schematic", "layout"):
        hit = re.search(rf"(\d+) Unmatched {kind} blackbox ports", err)
        counts[kind] = int(hit.group(1)) if hit else None
    fails = re.findall(r"\[FAIL\]\s+(\S+)", res)
    return {
        "counts": counts,
        "schematic": ports(err, "schematic"),
        "layout": ports(err, "layout"),
        "top": top(err),
        "violations": "There are 35 total violations." in res,
        "result": re.search(r"LVS Compare Result:\s*(\w+)", res).group(1) if "LVS Compare Result:" in res else "",
        "fails": fails,
        "sram": "SRAM_1024X8_T13 != sram_1024x8_t13  BLACKBOX" in res,
    }


def classify(e,df,net):
    import runpy
    got=signature(e/'lvs')
    err=(e/'lvs/lvs_errors.txt').read_text()
    if not __debug__:raise ValueError('assertions required')
    assert got['result']=='FAIL' and got['violations'] and got['sram']
    assert sorted(got['fails'])==['SCE','SRAM_1024X8_T13'],got['fails']
    assert sorted(got['top'])==sorted((0,a,b) for a in ('schematic','layout') for b in ('instance','net','port')),got['top']
    assert got['counts']=={k:len(got[k]) for k in ['schematic','layout']}
    errors=re.findall(r'(?m)^ERROR: (.*)',err)
    assert sorted(errors)==sorted([f"{got['counts'][k]} unmatched {k} blackbox ports" for k in ['layout','schematic']]+[f"{os.environ.get('NSRAM','32')} {k} blackbox instances with port error" for k in ['layout','schematic']]),errors
    if df.is_file() and net.is_file():
        verify=runpy.run_path(str(Path(__file__).with_name('ports.py')))['verify']
        why,table=verify(df,net,got['layout'],got['schematic'])
        (e/'lvs_aliases.tsv').write_text(table)
    else:
        assert not df.exists() and not net.exists(),'incomplete new evidence'
        v=signature(V20)
        def logic(a):return Counter(re.sub(r'^ICV_\d+_','',n) for n in a)
        assert got['counts']==v['counts']=={'schematic':31,'layout':89}
        assert all(logic(got[k])==logic(v[k]) for k in ['schematic','layout']),'no DEF/ICV net extraction and no exact legacy fingerprint'
        why='Legacy evidence only. Exact v20 SRAM port fingerprint.'
    print('SRAM-only classification PASS. ICV raw FAIL. Top mismatches 0.',why)
if __name__=='__main__':
    e=Path(sys.argv[1]) if len(sys.argv)>1 else EVIDENCE
    if len(sys.argv) not in [1,2,4]:sys.exit('usage: lvs_sram.py EVIDENCE [RESTORED_DEF ICV_NET_GZ]')
    try:
        df,net=map(Path,sys.argv[2:4]) if len(sys.argv)==4 else (e/'restored.def',e/'lvs/SCE.net.gz')
        if len(sys.argv)==4 and not (df.is_file() and net.is_file()):raise FileNotFoundError('missing explicit evidence')
        classify(e,df,net)
    except Exception as ex:
        sys.exit('SRAM-only classification FAIL: '+repr(ex))
