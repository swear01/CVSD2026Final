"""Trace clock nets on the flattened physical DEF, including ICG internals."""
from pathlib import Path
import collections
import re
import sys

def snapshot(path):
    text=path.read_text()
    def records(section):
        body=text.split('\n'+section+' ',1)[1].split('\nEND '+section,1)[0]
        return {item.split(maxsplit=1)[0]:item for item in body.split('\n- ')[1:]}
    components=records('COMPONENTS')
    nets=records('NETS')
    pins={}
    netpins={}
    pending=set()
    for net,rec in nets.items():
        connections=re.findall(r'\( ([^\s()]+) ([^\s()]+) \)',rec.partition('+ ROUTED')[0])
        netpins[net]=tuple(sorted(connections))
        for inst,pin in connections:
            if inst in components:
                pins[inst,pin]=net
                if pin in ('CK','CLK'):pending.add(net)
    pending.add('i_clk')
    traced=set()
    while pending:
        net=pending.pop()
        if net in traced: continue
        traced.add(net)
        if ('PIN','i_clk') in netpins[net]: continue
        drivers=[(inst,pin) for inst,pin in netpins[net] if inst in components and pin in ('Y','ECK','ENCLK')]
        if len(drivers)!=1:raise ValueError((net,'clock drivers',drivers))
        inst,out=drivers[0]
        master=components[inst].split()[1]
        if re.fullmatch(r'(?:CLK)?(?:INV|BUF)X(?:L|\d+)',master): inp='A'
        elif master.startswith('TLATNCA'): inp='CK'
        else:raise ValueError((net,inst,master,'unexpected clock driver'))
        pending.add(pins[inst,inp])
    attached={inst for net in traced for inst,_ in netpins[net] if inst in components}
    geom={}
    for net in traced:
        _,sep,wires=nets[net].partition('+ ROUTED')
        if not sep:raise ValueError((net,'no physical route'))
        seg=tuple(sorted(re.sub(r'\s+',' ',p.strip().rstrip(';').strip()) for p in re.split(r'\bNEW\b',wires)))
        geom[net]=(netpins[net],seg)
    loc={i:re.search(r'\+ (?:PLACED|FIXED|COVER) (\( [^()]+ \) \w+)',components[i])[1] for i in attached}
    macros=sum(components[i].split()[1]=='sram_1024x8_t13' for i in attached)
    ff=[i for i,c in components.items() if re.match(r'^(?:S?E?|M)DFF',c.split()[1])]
    assert macros==28 and len(ff)>10000 and all((i,'CK') in pins and pins[i,'CK'] in traced for i in ff)
    return geom,loc,{i:components[i].split()[1] for i in attached},len(ff)

def main():
    base,oldloc,oldmasters,ff=snapshot(Path('out/geometry_base.def'))
    cand,newloc,newmasters,nff=snapshot(Path(f'out/geometry_{sys.argv[1]}.def'))
    assert ff==nff
    print('clock coverage FF',ff,'SRAM',28)
    difference=False
    for k,i in [('clock_pinsets',0),('clock_routes',1)]:
        bad=[n for n in sorted(base.keys()|cand.keys()) if n not in base or n not in cand or base[n][i]!=cand[n][i]]
        print(k,len(base),'differences',len(bad),bad[:10])
        difference |= bool(bad)
    bad=[n for n in sorted(oldloc.keys()|newloc.keys()) if oldloc.get(n)!=newloc.get(n)]
    print('clock_cell_or_sink_xy_orient',len(oldloc),'differences',len(bad),bad[:10])
    changed=[i for i in sorted(oldmasters.keys()|newmasters.keys()) if oldmasters.get(i)!=newmasters.get(i)]
    # O3: MAIN-approved single-receiver sink master swaps (CK net unchanged), declared via O3_ALLOW_MASTER
    import os
    allow=set(os.environ.get('O3_ALLOW_MASTER','').split())
    declared=[i for i in changed if i in allow]
    changed=[i for i in changed if i not in allow]
    for i in declared: print('declared_sink_master_swap',i,oldmasters.get(i),'->',newmasters.get(i))
    print('clock_cell_or_sink_master',len(oldmasters),'differences',len(changed),changed[:10])
    raise SystemExit(int(difference or bool(bad) or bool(changed)))
if __name__=='__main__': main()
