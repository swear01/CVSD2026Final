// From a scratch dir under v7/, run dump_meet.cpp first, then:
// vcs -full64 -sverilog ../tb/tb_meet.v ../rtl/meet.v -R
`timescale 1ns/1ps
module tb_meet #(parameter real PERIOD=1.90);
    localparam LAT = 6; // cycles from sampling slab 7 high half to registered done
    reg clk = 0, v = 0;
    reg [2:0] s;
    reg hi;
    reg [4:0] w;
    reg [335:0] f,g;
    reg [47:0] d;
    reg [167:0] k;
    wire done;
    wire [2:0] ks;
    wire [4:0] kl;
    wire [1:0] kd;
    meet dut(clk,v,hi,s,w,
             hi ? f[335:168] : f[167:0], hi ? g[335:168] : g[167:0],
             hi ? d[47:24] : d[23:0], hi ? k[167:84] : k[83:0],done,ks,kl,kd);
    always #(PERIOD/2) clk = ~clk;
`ifdef SDFEN
    initial $sdf_annotate("net.sdf",dut);
`endif

    integer fd,n,i,j,r,l,cycle=0,checked=0;
    reg [9:0] want, held;
    reg [LAT:0] last = 0;
    reg [9:0] expected [0:LAT];
    reg hold_check = 0;
    task tick;
        integer h;
        begin
            @(posedge clk);
            // Check previous edge before clock-to-Q, then drive new inputs
            // after a register-like delay. No reset: flush initial Xs.
            if(cycle>LAT && done !== last[LAT])
                $fatal(1,"cycle %d done=%b expected=%b",cycle,done,last[LAT]);
            if(last[LAT]) begin
                if({ks,kl,kd} !== expected[LAT])
                    $fatal(1,"vector %d got %h expected %h",checked,{ks,kl,kd},expected[LAT]);
                checked=checked+1;
                held=expected[LAT];
                hold_check=1;
            end
            if(hold_check && {ks,kl,kd} !== held)
                $fatal(1,"cycle %d changed while idle",cycle);
            if(v) hold_check=0;
            last={last[LAT-1:0],v && hi && s==7};
            for(h=LAT;h>0;h=h-1) expected[h]=expected[h-1];
            expected[0]=want;
            cycle=cycle+1;
            #0.40;
        end
    endtask

    initial begin
        fd=$fopen("meet.vec","r");
        if(!fd || $fscanf(fd,"%d",n)!=1 || n<=0) $fatal(1,"bad meet.vec");
        repeat(LAT+2) tick;
        for(i=0;i<n;i=i+1) begin
            if($fscanf(fd,"%h",want)!=1) $fatal(1,"missing answer %d",i);
            for(j=0;j<8;j=j+1) begin
                v=1; s=j;
                r=$fscanf(fd,"%d %h %h %h %h",w,f,g,d,k);
                if(r!=5) $fatal(1,"short vector %d",i);
`ifndef SDFEN
                // Invalid lanes can be uninitialized in the real frontier.
                if(i%2) begin
                    for(l=w;l<24;l=l+1) begin
                        f[14*l +: 14]='bx; g[14*l +: 14]='bx;
                        d[2*l +: 2]='bx; k[7*l +: 7]='bx;
                    end
                    if(j==7) k[7*(w-1) +: 7]='bx;
                end
`endif
                hi=0; tick;
                hi=1; tick;
            end
            v=0; s='bx; w='bx; f='bx; g='bx; d='bx; k='bx;
            // Exercise back-to-back joins, bubbles and output retention.
            repeat((i%3==0) ? LAT+7 : (i%3==1) ? 1 : 0) tick;
        end
        repeat(LAT+5) tick;
        if(checked!=n) $fatal(1,"checked only %d of %d",checked,n);
        $display("PASS meet: %0d joins, latency %0d",checked,LAT);
        $finish;
    end
endmodule
