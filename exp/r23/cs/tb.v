`timescale 1ns/1ps
// ICG model (same as the TSMC TLATNCAX2: latch transparent while CK is low, ECK = CK & latched E)
module TLATNCAX2 (output ECK, input E, input CK);
    reg el; always @* if (!CK) el = E;
    assign ECK = CK & el;
endmodule
module tb;
    reg clk = 0; always #0.9 clk = ~clk;
    reg start_i = 0, v_i = 0, f_i = 0, l_i = 0, r0_i = 0, z_i = 0; reg [2:0] k_i = 0; reg [3:0] nC_i = 0; reg [4:0] lastl_i = 0;
    reg [191:0] px_i = 0; reg [7:0] cl_i = 0, cr_i = 0, p0_i = 0;
    wire vo; wire [359:0] m_o; wire [47:0] dir_o;
    dpk dut (.clk(clk), .start_i(start_i), .v_i(v_i), .f_i(f_i), .l_i(l_i), .r0_i(r0_i), .z_i(z_i), .k_i(k_i), .nC_i(nC_i), .lastl_i(lastl_i),
             .px_i(px_i), .cl_i(cl_i), .cr_i(cr_i), .p0_i(p0_i), .vo_o(vo), .m_o(m_o), .dir_o(dir_o));
    reg [235:0] st [0:200000]; reg [431:0] ex [0:200000];
    integer n, nst, nex = 0, errs = 0, chk = 0, t;
    reg [23:0] mk; reg [359:0] em; reg [47:0] ed; integer l;
    initial begin
        $readmemh("st.hex", st); $readmemh("ex.hex", ex);
        nst = 0; while (st[nst] !== 236'bx) nst = nst + 1;
        @(negedge clk); start_i = 1; @(negedge clk); start_i = 0; repeat (4) @(negedge clk);
        for (n = 0; n < nst + 8; n = n + 1) begin
            if (n < nst) begin
                v_i = st[n][235]; f_i = st[n][234]; l_i = st[n][233]; r0_i = st[n][232]; z_i = st[n][231]; k_i = st[n][230:228];
                nC_i = st[n][227:224]; lastl_i = st[n][223:219]; px_i = st[n][215:24]; cl_i = st[n][23:16]; cr_i = st[n][15:8]; p0_i = st[n][7:0];
            end else begin v_i = 0; end
            @(negedge clk);
        end
        $display("DPK %s checked=%0d errs=%0d", errs == 0 && chk > 0 ? "PASS" : "FAIL", chk, errs); $finish;
    end
    // drive at negedge from the stimulus word: ctl [19:0] = {1, f, l, r0, z, k[2:0], nC[3:0], lastl[4:0], 3'b0}
    always @(posedge clk) if (vo) begin
        {mk, em, ed} = ex[nex]; nex = nex + 1;
        for (l = 0; l < 24; l = l + 1) if (mk[l]) begin
            chk = chk + 1;
            if (m_o[15*l +: 15] !== em[15*l +: 15] || dir_o[2*l +: 2] !== ed[2*l +: 2]) begin
                errs = errs + 1;
                if (errs < 10) $display("MISMATCH out %0d lane %0d: M %0d vs %0d dir %0d vs %0d", nex - 1, l, m_o[15*l +: 15], em[15*l +: 15], dir_o[2*l +: 2], ed[2*l +: 2]);
            end
        end
    end
endmodule
