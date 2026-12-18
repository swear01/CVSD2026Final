// ADV231 plusarg-driven copy of the official 00_TB/testbench.sv (same DUT hookup, same input/output/golden logic).
// Differences: seam/images/period/stall/post-wait/SRAM-prefill/maxcycle from plusargs; timescale 1ns/1ps (exact 1 ps period);
// TA kit TB v3 timing (I_DELAY = 1 ns after posedge on reset assert and every input change; +IDLY=0 gives the v1 repo-TB behaviour).
//   in_valid random stall; mismatch prints capped. Compile with +define+POST (gate, SDF) or none (RTL); +define+PREFILL_RTL / PREFILL_GATE for SRAM prefill.
`timescale 1ns/1ps
`ifdef POST
// [course template lines removed]
    `define SDF_FILE  "/var/tmp/adv231/env/05_POST/SCE_pr.sdf"
`endif
// [course template lines removed]
parameter DATA_W = 32; parameter PIX_NUM = 4; parameter PIX_W = DATA_W / PIX_NUM;
parameter IN_IMG_W = 188; parameter IN_IMG_H = 128;
parameter IN_PIX = IN_IMG_W * IN_IMG_H; parameter IN_PIX_PACK = IN_PIX / PIX_NUM;
real PER, IDLY; integer PW, STALL, MAXCYC, PFMODE, SEEDV;
reg [7:0] SEAMV; integer SEAMI;
reg [1023:0] IN_F, GOLD_F, TAG;
integer OUT_PIX_PACK;
wire clk, rst; reg [DATA_W-1:0] in_data; reg in_valid; wire in_ready; wire [DATA_W-1:0] out_data; wire out_valid;
real t0, t_fin; integer cyc_final;
integer sseed;
integer in_cnt, out_cnt, error_cnt, cycle_cnt, i;
// [course template lines removed]
reg [DATA_W-1:0] out_img [0:IN_PIX_PACK-1];
reg [DATA_W-1:0] gold_img [0:IN_PIX_PACK-1];
initial begin
    PER=1.6; IDLY=1.0; PW=2; STALL=0; MAXCYC=400000; PFMODE=0; SEEDV=1; SEAMI=8;
    void'($value$plusargs("PER=%f", PER)); void'($value$plusargs("IDLY=%f", IDLY)); void'($value$plusargs("PW=%d", PW));
    void'($value$plusargs("STALL=%d", STALL)); void'($value$plusargs("MAXCYC=%d", MAXCYC));
    void'($value$plusargs("PREFILL=%d", PFMODE)); void'($value$plusargs("SEED=%d", SEEDV));
    void'($value$plusargs("SEAM=%d", SEAMI));
    if (!$value$plusargs("IN=%s", IN_F)) $finish; if (!$value$plusargs("GOLD=%s", GOLD_F)) $finish;
    if (!$value$plusargs("TAG=%s", TAG)) TAG = "x";
    SEAMV = SEAMI; OUT_PIX_PACK = (IN_IMG_W - SEAMI) * IN_IMG_H / PIX_NUM;
    void'($urandom(SEEDV)); sseed = SEEDV;   // stall draws use their own $random(sseed) stream: identical stall pattern in RTL and gate
    $readmemh(IN_F, in_img); $readmemh(GOLD_F, gold_img);
end
clk_gen u_clk_gen (.clk(clk), .rst(rst), .rst_n());
SCE u_SCE (.i_clk(clk), .i_rst(rst), .i_seam_num(SEAMV), .i_in_data(in_data), .i_in_valid(in_valid), .o_in_ready(in_ready), .o_out_valid(out_valid), .o_out_data(out_data));
// [course template lines removed]
`endif
function [7:0] pf(input integer a, input integer b);   // 0 = X (model default, untouched) ; 1 = random ; 2 = all 0 ; 3 = all FF
    pf = (PFMODE==2) ? 8'h00 : (PFMODE==3) ? 8'hFF : $urandom;
endfunction
initial if (1) begin
    #0.001;
    if (PFMODE != 0) begin
`ifdef PREFILL_RTL
`include "prefill_rtl.vh"
`endif
`ifdef PREFILL_GATE
`include "prefill_gate.vh"
`endif
    end
end
initial begin
    in_cnt = 0; in_data = 0; in_valid = 1'b0;
    wait (rst === 1'b1); wait (rst === 1'b0);
    repeat (PW) @(posedge clk);
    #(IDLY);
// [course template lines removed]
        while (STALL > 0 && (({$random(sseed)} % 100) < STALL)) begin in_valid = 1'b0; @(posedge clk); #(IDLY); end
        in_data = in_img[in_cnt]; in_valid = 1'b1;
// [course template lines removed]
        while (in_ready !== 1'b1) @(posedge clk);
        #(IDLY);
    end
// [course template lines removed]
end
initial begin
    out_cnt = 0; error_cnt = 0; out_end = 1'b0;
    wait (rst === 1'b1); wait (rst === 1'b0);
// [course template lines removed]
                if (error_cnt <= 10) $display("[ ERROR] Output Word no. %0d expect %08h got %08h", out_cnt, gold_img[out_cnt], out_data);
            end
// [course template lines removed]
        end
    end
    t_fin = $realtime; out_end = 1'b1;
end
initial begin
// [course template lines removed]
    wait (rst === 1'b1); wait (rst === 1'b0);
    repeat (2) @(posedge clk); t0 = $realtime;
    forever begin @(posedge clk); cycle_cnt = cycle_cnt + 1; if (cycle_cnt >= MAXCYC) begin
        $display("ADV_RESULT %0s TIMEOUT cycles>=%0d out_cnt=%0d/%0d err=%0d", TAG, MAXCYC, out_cnt, OUT_PIX_PACK, error_cnt); $finish; end end
end
initial begin
// [course template lines removed]
    cyc_final = $rtoi((t_fin - t0) / PER + 0.5);   // race-free equivalent of the official cycle_cnt (edges after the 2nd post-reset edge, final edge included)
    $display("ADV_RESULT %0s %0s cycles=%0d words=%0d err=%0d", TAG, (error_cnt==0) ? "PASS" : "FAIL", cyc_final, OUT_PIX_PACK, error_cnt);
    #(2 * PER); $finish;
end
endmodule
module clk_gen (output reg clk, output reg rst, output reg rst_n);
    // same structure as the TA v3 clk_gen; PERIOD and I_DELAY come from +PER / +IDLY
    function real getper(input integer dummy); real p; begin p = 1.6; void'($value$plusargs("PER=%f", p)); getper = p; end endfunction
    real PERIOD = getper(0);
    function real getidly(input integer dummy); real p; begin p = 1.0; void'($value$plusargs("IDLY=%f", p)); void'($value$plusargs("RSTD=%f", p)); getidly = p; end endfunction   // +RSTD overrides the reset-assert delay only (B2 repro)
    real IDLYC = getidly(0);
    always #(PERIOD / 2.0) clk = ~clk;
    initial begin
        clk = 1'b1; rst = 1'b0; rst_n = 1'b1;
// [course template lines removed]
        #(IDLYC);
// [course template lines removed]
        #(3 * PERIOD);
// [course template lines removed]
    end
endmodule
