import csv,re,sys
from pathlib import Path
src,net,sv=map(Path,sys.argv[1:])
rows=list(csv.DictReader(src.open(),delimiter='\t'))
design=net.read_text()
top='testbench.u_SCE'
v=['`timescale 1ps/1ps','module sce380_ap;',
   'integer epoch=0,accepted=0,words=0;',
   'always @(posedge testbench.u_SCE.i_clk) begin epoch++; if(testbench.u_SCE.i_in_valid && testbench.u_SCE.o_in_ready)accepted++; if(testbench.u_SCE.o_out_valid)words++;end',
   'final $display("W2_PROGRESS accepted=%0d output_words=%0d",accepted,words);']
def inst(path):return top+'.'+'.'.join(path.split('/'))
sources={}
for r in rows:
    kind,num=re.fullmatch(r'(IMG|PTR)(\d+)',r['source']).groups()
    i=int(num)//8
    macro,bit=re.fullmatch(r'(.+)/Q\[(\d+)\]',r['sram_pin']).groups()
    key=kind+str(i)
    if key not in sources:
        ff='pcen_r_reg_0_' if kind=='PTR' else f'icenG_reg_{max(0,i//4) if i>=12 else 0}_'
        has=lambda f:re.search(r'\s'+f+r'\s*\([^;]+\.Q\s*\(',design)
        hasqn=lambda f:re.search(r'\s'+f+r'\s*\([^;]+\.QN\s*\(',design)
        # O3 W160: CEN-state flop kept with QN only (DFF: Q==~QN) -> sample QN===1 instead of Q===0.
        offx=None
        if not has(ff) and hasqn(ff):
            offx=f'{inst(ff)}.QN===1';print(f'O3 QNOFF {key} {ff}',file=sys.stderr)
        if offx is None and not has(ff):  # W3: DC-merged CEN-state flop -> explicit proven substitute only (package224/offmap.tsv: old new evidence)
            om=net.parent.parent/'offmap.tsv'
            mp={l.split('\t')[0]:l.split('\t')[1] for l in om.read_text().splitlines() if l.strip()} if om.exists() else {}
            assert ff in mp,f'{ff} missing and no proven substitute in {om}'
            print(f'W3 OFFMAP {key} {ff} -> {mp[ff]}',file=sys.stderr);ff=mp[ff]
        assert ff and (has(ff) or offx),ff
        m=inst(macro);b='b'+key;offc=offx or (inst(ff)+'.Q===0')
        v.extend([f'integer {b}_stamp[0:3]; reg [7:0] {b}_word[0:3]; reg {b}_valid[0:3]; reg {b}_ck; integer {b}_count=0;',
        f'always @({m}.CLK) begin if ({b}_ck===0 && {m}.CLK===1) begin',
        f'{b}_stamp[epoch%4]=epoch; {b}_valid[epoch%4]=(({offc}) && {m}.CEN===0 && {m}.WEN===1 && !$isunknown({m}.A));',
        f'if({b}_valid[epoch%4]) begin {b}_count++; {b}_word[epoch%4]={m}.mem[{m}.A];end end {b}_ck={m}.CLK;end',
        f'final $display("W2_BANK {key} %0d",{b}_count);'])
        sources[key]=b
    b=sources[key];n=rows.index(r);cell,pin=r['endpoint'].rsplit('/',1);ff=inst(cell)
    assert pin in ('D','D0','D1'),pin
    rn=ff+'.RN===1' if 'DFFR' in r['master'] else "1'b1"
    # W3 mux-FF: a D0/D1 receiver only captures that leg when S0 selects it.
    if pin!='D': rn='('+rn+') && '+ff+'.S0==='+("1'b0" if pin=='D0' else "1'b1")
    # A pulse carrying a unique index arrives 1.40 ns after the capture edge.
    v.extend([f'reg prev{n}; integer good{n}=0,xrise{n}=0,xone{n}=0,rd{n}=0,kd{n}=0,confirmed{n}=0,ticket{n}=0,check{n}=0; reg sample{n};',
    f'always @({ff}.CK) begin if ($time>7240) begin',
    f'if(prev{n}===0 && {ff}.CK===1) begin good{n}++;',
    f'if(epoch>0 && {b}_stamp[(epoch-1)%4]===epoch-1 && {b}_valid[(epoch-1)%4]===1) begin rd{n}++;',
    f'if(({rn}) && !$isunknown({ff}.{pin}) && !$isunknown({b}_word[(epoch-1)%4][{bit}]) && {inst(macro)}.Q[{bit}]==={b}_word[(epoch-1)%4][{bit}]) begin',
    f'kd{n}++; sample{n}={ff}.{pin}; ticket{n}++; check{n}<=#1400 ticket{n}; end end end',
    f'else if ((prev{n}===0 && $isunknown({ff}.CK)) || ($isunknown(prev{n}) && {ff}.CK===1)) begin xrise{n}++; if({ff}.CK===1)xone{n}++; end end prev{n}={ff}.CK;end',
    f'always @(check{n}) if(check{n}>0 && check{n}==ticket{n} && ({rn}) && {ff}.Q===sample{n}) confirmed{n}++;',
    f'final $display("W2_LIVE {r["source"]} {cell} %0d %0d %0d %0d %0d %0d",good{n},xrise{n},xone{n},rd{n},kd{n},confirmed{n});'])
# Observe the actual routed ICG model, including delayed timing-check ports and latch notifier.
for n,g in enumerate(sorted({r['gate'] for r in rows if r['gate']!='main'})):
    gate=inst(g); v.extend([f'integer gx{n}=0,ge0{n}=0,ge1{n}=0,genx{n}=0,glx{n}=0,gn{n}=0;',
    f'always @({gate}.NOTIFIER) if ($time>7240) begin gn{n}++;if(gn{n}<3)$display("W2_NOTIFY {g} %0t",$time);end',
    f'always @(posedge {gate}.CK) if($time>7240)begin if({gate}.E===0) ge0{n}++;else if({gate}.E===1) ge1{n}++;else genx{n}++; if($isunknown({gate}.n0))glx{n}++; end',
    f'always @({gate}.ECK) if($time>7240 && $isunknown({gate}.ECK))begin gx{n}++;if(gx{n}<=2)$display("W2_GATE_X {g} t=%0t E=%b dE=%b CK=%b dCK=%b latch=%b notifier=%b",$time,{gate}.E,{gate}.dE,{gate}.CK,{gate}.dCK,{gate}.n0,{gate}.NOTIFIER);end',
    f'final $display("W2_GATE {g} E0=%0d E1=%0d EX=%0d latchX=%0d ECKX=%0d notifier_toggles=%0d",ge0{n},ge1{n},genx{n},glx{n},gx{n},gn{n});'])
v+=['endmodule']
sv.write_text('\n'.join(v)+'\n')
