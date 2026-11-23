# duty.py NETLIST SDF : low-pulse width at each SRAM CLK pin, from the SDF max rise/fall delays along its clock path
# (TB half-period 0.9 ns; the SRAM $width check needs >= 0.887 ns, else post-sim counts millions of violations)
import re,sys,gzip
op=lambda f: gzip.open(f,'rt') if f.endswith('.gz') else open(f)
net=op(sys.argv[1]).read()
drv={}; inst_cell={}; inst_pins={}
for m in re.finditer(r'^\s*(\w+)\s+(\\?\S+)\s*\((.*?)\);',net,re.S|re.M):
    cell,inst,body=m.groups()
    if cell in('module','input','output','wire','assign','inout'): continue
    pins=dict(re.findall(r'\.(\w+)\s*\(\s*(\\?[^\s()]+)\s*\)',body))
    inst_cell[inst]=cell; inst_pins[inst]=pins
    for p,n in pins.items():
        if p in('Y','Q','ECK','GCK','QN'): drv[n]=(inst,p)
sdf=op(sys.argv[2]).read()
iop={}; ic={}
for c in re.finditer(r'\(CELL\s*\(CELLTYPE\s*"(\w+)"\)\s*\(INSTANCE\s*([^)]*)\)(.*?)\n\s*\)\s*\n(?=\s*\(CELL|\s*\)\s*$)',sdf,re.S):
    ct,inst,body=c.groups(); inst=inst.strip()
    for a,b,r,f in re.findall(r'\(IOPATH\s+\(?(?:posedge |negedge )?(\w+)\)?\s+(\w+)\s+\(([^)]*)\)\s*\(([^)]*)\)',body):
        g=lambda s: float(s.split(':')[-1]) if s else 0.0
        iop.setdefault(inst,{})[(a,b)]=(g(r),g(f))
    for a,b,r,f in re.findall(r'\(INTERCONNECT\s+(\S+)\s+(\S+)\s+\(([^)]*)\)\s*\(([^)]*)\)',body):
        g=lambda s: float(s.split(':')[-1]) if s else 0.0
        ic[b]=(g(r),g(f))
INV=lambda c: c.startswith(('INV','CLKINV'))
def trace(inst,pin):
    chain=[]; seen=set()
    while (inst,pin) not in seen:
        seen.add((inst,pin))
        n=inst_pins[inst][pin]
        w=ic.get(f'{inst}/{pin}',(0,0))
        chain.append((inst,pin,inst_cell[inst],w))
        if n not in drv: chain.append(('PORT',n,'',(0,0))); return chain
        inst,op_=drv[n]; ins=[p for p in inst_pins[inst] if p in('A','CK','CLK','I')]
        pin=ins[0] if ins else list(inst_pins[inst])[0]
        chain.append((inst,(pin,op_),'',iop.get(inst,{}).get((pin,op_),(0,0))))
    sys.exit(f"duty.py: loop in clock path at {inst}/{pin}")
for inst,c in inst_cell.items():
    if not c.startswith('sram'): continue
    ch=trace(inst,'CLK')[::-1]
    # propagate a rising edge at the port: (edge_is_rise, t) for the edge that becomes the pin's rise/fall
    tr=[0.0,0.0]  # arrival at current node of [rise, fall] as seen there; start: port rise=0, fall=0 (relative)
    for e in ch:
        if e[0]=='PORT': continue
        r,f=e[3]
        if isinstance(e[1],tuple):
            cell=inst_cell[e[0]]
            if INV(cell): tr=[tr[1]+r, tr[0]+f]
            else: tr=[tr[0]+r, tr[1]+f]
        else: tr=[tr[0]+r, tr[1]+f]
    # tr = delays of the pin edges caused by the port's rise/fall; odd inversion count swaps them
    inv=sum(1 for e in ch if isinstance(e[1],tuple) and INV(inst_cell[e[0]]))
    lo,hi=(tr[0],tr[1]) if inv%2==0 else (tr[1],tr[0])  # (rise,fall) delay at the pin
    print(f"{inst} rise {lo:.4f} fall {hi:.4f} low {0.9+lo-hi:.4f} cells {'>'.join(inst_cell[e[0]] for e in ch if isinstance(e[1],tuple))}")
