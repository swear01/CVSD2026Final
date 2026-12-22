`timescale 1ns/1ps
// Build bt_vec.cpp, generate bt.vec, then:
// vcs -full64 -sverilog -R bt.v tb_bt.v +vec=bt.vec
module tb_bt;
    reg clk = 0;
    always #0.8 clk = ~clk;
    reg rst, start, fstep, gstep, gfwd;
    reg [39:0] w;
    reg [7:0] k;
    reg [1:0] kd;
    wire [4:0] pcen_n;
    wire [49:0] pa_n;
    reg [39:0] pq;
    wire done, so;
    wire [2:0] t;
    wire [3:0] zf,zg;
    wire [7:0] fpos,gpos;
    bt dut(.clk(clk),.rst(rst),.start(start),.ks(k[7:5]),.kl(k[4:0]),
           .kd(kd),.w(w),.pcen_n(pcen_n),.pa_n(pa_n),.pq(pq),
           .done(done),.t(t),.zf(zf),.zg(zg),.so(so),
           .fstep(fstep),.fpos(fpos),.gstep(gstep),.gpos(gpos),.gfwd(gfwd));

    // External address register followed by synchronous SRAM. Drive X
    // on idle banks, and after a realistic macro access delay.
    reg [39:0] ram [0:1023];
    reg [4:0] pcen;
    reg [49:0] pa;
    integer b;
    always @(posedge clk) begin
        pcen <= pcen_n;
        pa <= pa_n;
        for (b=0;b<5;b=b+1)
            pq[8*b+:8] <= #1.5 pcen[b] ? 8'hxx : ram[pa[10*b+:10]][8*b+:8];
    end

    reg [1023:0] path;
    reg [2:0] et;
    reg [3:0] ezf, ezg;
    reg eso;
    integer fd,n,i,mode,cycles,total,passes,fi,gi,fc,gc;
    reg [8*512-1:0] file_name;
    task check_pos;
        begin
            if (fpos !== path[fi*8+:8] || gpos !== path[gi*8+:8])
                $fatal(1,"pass %0d gfwd=%b F[%0d]=%h expected %h G[%0d]=%h expected %h",
                       passes,gfwd,fi,fpos,path[fi*8+:8],gi,gpos,path[gi*8+:8]);
        end
    endtask
    task test;
        begin
            // Try gfwd asserted at start as in the integrated top,
            // and asserted only after done as allowed by the interface.
            start=1;
            gfwd=mode && passes[0];
            @(negedge clk);
            start=0;
            cycles=0;
            while (done !== 1'b1 && cycles<600) begin
                @(negedge clk);
                cycles=cycles+1;
            end
            if (done !== 1'b1) $fatal(1,"pass %0d timeout",passes);
            if ({t,zf,zg,so} !== {et,ezf,ezg,eso})
                $fatal(1,"pass %0d plan %h %h %h %b expected %h %h %h %b",
                       passes,t,zf,zg,so,et,ezf,ezg,eso);
            if (!mode) total=total+cycles;
            fi=0; gi=gfwd?64:127;
            check_pos;
            @(negedge clk);
            if (done !== 0) $fatal(1,"done must pulse for one cycle");
            gfwd=mode[0];
            if (mode) gi=64;
            @(negedge clk);
            // Earliest step three clocks after done; exercise both
            // simultaneous steps and staggered, independent stalls.
            fc=0; gc=passes[1]?1:0;
            while (fi<63 || gi!=(mode?127:64)) begin
                check_pos;
                fstep=(fi<63 && fc==0);
                gstep=(gi!=(mode?127:64) && gc==0);
                if (fstep) begin fi=fi+1; fc=mode && !passes[2]?6:5; end
                if (gstep) begin gi=mode?gi+1:gi-1; gc=mode || passes[2]?5:7; end
                if (fc>0) fc=fc-1;
                if (gc>0) gc=gc-1;
                @(negedge clk);
                if (done !== 0) $fatal(1,"unexpected done during replay");
            end
            fstep=0; gstep=0;
            check_pos;
            if ({t,zf,zg,so} !== {et,ezf,ezg,eso})
                $fatal(1,"pass %0d plan changed during replay",passes);
        end
    endtask

    initial begin
        rst=1; start=0; gfwd=0; fstep=0; gstep=0;
        total=0; passes=0;
        if (!$value$plusargs("vec=%s",file_name)) file_name="bt.vec";
        fd=$fopen(file_name,"r");
        if (!fd) $fatal(1,"cannot open %0s",file_name);
        repeat (3) @(negedge clk);
        rst=0;
        n=$fscanf(fd,"%h %h %h %h %h %h %h",w,k,kd,et,ezf,ezg,eso);
        while (n==7) begin
            if ($fscanf(fd,"%h",path)!=1) $fatal(1,"missing path");
            for (i=0;i<1024;i=i+1)
                if ($fscanf(fd,"%h",ram[i])!=1) $fatal(1,"missing word %d",i);
            for (mode=0;mode<2;mode=mode+1) test;
            passes=passes+1;
            n=$fscanf(fd,"%h %h %h %h %h %h %h",w,k,kd,et,ezf,ezg,eso);
        end
        if (!$feof(fd) || !passes || passes%32) $fatal(1,"incomplete vectors");
        $fclose(fd);
        $display("PASS %0d passes, both G orders; mean start-to-done %.3f cycles",
                 passes,1.0*total/passes);
        $finish;
    end
endmodule
