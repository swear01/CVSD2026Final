"""lowp.py NETLIST : module lowp, smallest low and high pulse at the CLK pin of every SRAM instance (at the port, where $width looks), printed at the end"""
import re,sys
s=open(sys.argv[1]).read(); n=re.findall(r'\bsram_1024x8_t13\s+(\\\S+|\w+)\s*\(',s); assert len(n)==32 and len(set(n))==32,len(n)
o=['\n`timescale 1ns/1ps\nmodule lowp; realtime f[0:31], r[0:31], lo[0:31], hi[0:31]; integer i; initial for (i = 0; i < 32; i = i + 1) begin f[i] = 0; r[i] = 0; lo[i] = 99; hi[i] = 99; end']
for i,x in enumerate(n):
    p='testbench.u_SCE.'+x+(' ' if x[0]=='\\' else '')+'.CLK'
    o.append(f'always @(negedge {p}) begin f[{i}] = $realtime; if (r[{i}] > 0 && $realtime - r[{i}] < hi[{i}]) hi[{i}] = $realtime - r[{i}]; end always @(posedge {p}) begin r[{i}] = $realtime; if (f[{i}] > 0 && $realtime - f[{i}] < lo[{i}]) lo[{i}] = $realtime - f[{i}]; end')
o.append('final begin '+' '.join(f'$display("LOWP {x.lstrip(chr(92))} low %0.3f high %0.3f", lo[{i}], hi[{i}]);' for i,x in enumerate(n))+' end\nendmodule\n')
print('\n'.join(o))
