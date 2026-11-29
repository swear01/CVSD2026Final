// Transaction equivalence: sce255_compact63_query_ref (single-cycle) vs a
// pipelined sce255_compact63_query. Each DUT has its own bank model over the
// same memory and the same query stream; per-query results must agree.
module tx_env #(parameter bit NEW=0, parameter int NQ=4000) (input logic clk, input logic rst);
    logic cancel, qv, ready, rv, qu;
    logic [7:0] col, wid, rb, an;
    logic [2:0] qband, rband;
    logic [23:0] grant, q_valid, mv;
    logic [239:0] q_addr, ma;
    logic [191:0] q_data;
    generate if (NEW) begin : G
        sce255_compact63_query #(.CHAIN(1)) dut (
            .i_clk(clk), .i_rst(rst), .i_cancel(cancel), .i_query_valid(qv), .o_query_ready(ready),
            .i_query_col(col), .i_width(wid), .i_query_band(qband), .i_rank_base(rb),
            .o_m_valid(mv), .o_m_addr(ma), .i_m_grant(grant), .i_q_valid(q_valid),
            .i_q_addr(q_addr), .i_q_data(q_data), .o_result_valid(rv), .o_ancestor(an),
            .i_result_ready(1'b1), .o_quiescent(qu), .o_response_band(rband));
    end else begin : G
        sce255_compact63_query_ref #(.CHAIN(1)) dut (
            .i_clk(clk), .i_rst(rst), .i_cancel(cancel), .i_query_valid(qv), .o_query_ready(ready),
            .i_query_col(col), .i_width(wid), .i_query_band(qband), .i_rank_base(rb),
            .o_m_valid(mv), .o_m_addr(ma), .i_m_grant(grant), .i_q_valid(q_valid),
            .i_q_addr(q_addr), .i_q_data(q_data), .o_result_valid(rv), .o_ancestor(an),
            .i_result_ready(1'b1), .o_quiescent(qu), .o_response_band(rband));
    end endgenerate

    int qi=0;                 // index of the query being presented / running
    int cur=-1;               // index of the running query
    int cancel_at=-1;
    logic [9:0] pend_addr [0:23][$];
    longint pend_due [0:23][$];
    longint cyc=0;
    logic [7:0] res [0:NQ-1];
    bit res_ok [0:NQ-1];
    bit res_legal [0:NQ-1];
    bit cancelled [0:NQ-1];
    int nres=0;
    int unsigned s;
    bit lg;
    int dbg=-1;
    initial void'($value$plusargs("dbgq=%d", dbg));
    always @(posedge clk) if (cur==dbg && dbg>=0)
        $display("DBG%0d cyc=%0d st=%0d mv=%h gr=%h qv=%h fl=%h rv=%b an=%0d", NEW, cyc, G.dut.state, mv, grant, q_valid & 24'hf00f00, G.dut.flight_q, rv, an);
    generate if (NEW) begin : L
        always @(posedge clk) if (!rst && !cancel && G.dut.state==tx_tb.LGST) lg<=G.dut.legal;
    end else begin : L
        always @(posedge clk) if (!rst && !cancel && G.dut.state==1 && (G.dut.left_mask&~G.dut.accepted)==0 && G.dut.flight_next==0) lg<=G.dut.legal;
    end endgenerate

    function automatic logic [7:0] mem(input int bank, input logic [9:0] addr);
        return tx_tb.mem[bank][addr];
    endfunction

    always @(negedge clk) begin
        cyc++;
        cancel = cur>=0 && cancel_at>=0 && cyc==cancel_at;
        qv = qi<NQ && ($urandom_range(0,9)<7);
        col=tx_tb.qcol[qi<NQ?qi:0]; wid=tx_tb.qw[qi<NQ?qi:0]; qband=tx_tb.qb[qi<NQ?qi:0];
        rb = (cur>=0 && G.dut.state!=3 && G.dut.state!=0) ? tx_tb.qrb[cur] : tx_tb.qrb[qi<NQ?qi:0];
        q_valid='0; q_addr='0; q_data='0;
        for (int bk=0;bk<24;bk++) begin
            q_data[8*bk+:8]=8'($urandom);
            q_addr[10*bk+:10]=10'($urandom);
            if (pend_due[bk].size()>0 && pend_due[bk][0]<=cyc && $urandom_range(0,3)!=0) begin
                q_valid[bk]=1'b1; q_addr[10*bk+:10]=pend_addr[bk][0];
                q_data[8*bk+:8]=mem(bk,pend_addr[bk][0]);
                void'(pend_due[bk].pop_front()); void'(pend_addr[bk].pop_front());
            end else if ($urandom_range(0,99)<tx_tb.pspur) begin
                // a MAP-shaped word of another band, or a non-MAP word
                int b2, slot;
                b2=(int'(rband)+$urandom_range(1,7))%8;
                slot=63*b2+$urandom_range(0,62);
                if (bk>=8 && bk<12 || bk>=20) begin
                    int k0; k0=$urandom_range(0,7);
                    slot=63*b2+((bk<12 ? bk-8 : bk-16) - 63*b2%8 + 8*k0 + 64)%8 + 8*k0;
                    if (slot>=63*b2+63) slot-=8;
                end
                // slot S' is only ever stored at its own bank
                q_valid[bk]=1'b1;
                if ($urandom_range(0,1) && bk==(slot%8<4 ? 8+slot%8 : 16+slot%8))
                    q_addr[10*bk+:10]=10'(16*(slot/8)+(slot%8<4 ? 15 : 7));
                else q_addr[10*bk+:10]={6'($urandom),4'($urandom_range(0,6))};
                q_data[8*bk+:8]=8'($urandom);
            end
        end
        #1;
        grant='0;
        for (int bk=0;bk<24;bk++)
            if (mv[bk] && $urandom_range(0,99)<tx_tb.pgrant) grant[bk]=1'b1;
    end

    always @(posedge clk) begin
        if (rst) begin
            for (int bk=0;bk<24;bk++) begin pend_addr[bk].delete(); pend_due[bk].delete(); end
        end else begin
            for (int bk=0;bk<24;bk++) if (grant[bk]) begin
                pend_addr[bk].push_back(ma[10*bk+:10]);
                pend_due[bk].push_back(cyc+$urandom_range(1,5));
            end
            if (rv && cur>=0) begin
                res[cur]=an; res_ok[cur]=1;
                res_legal[cur]=lg;
                nres++;
            end
            if (cancel && cur>=0) begin cancelled[cur]=1; end
            if (qv && ready) begin
                cur=qi; qi++;
                cancel_at = tx_tb.qcancel[cur]>0 ? int'(cyc)+tx_tb.qcancel[cur] : -1;
            end else if (rv || (cancel && !(qv && ready))) begin
                if (!(qv && ready)) cur=-1;
            end
        end
    end
endmodule

module tx_tb;
    parameter int NQ=4000;
    parameter int LGST=5;
    logic clk=0, rst=1;
    always #5 clk=~clk;
    logic [7:0] mem [0:23][0:1023];
    logic [7:0] qcol [0:NQ-1], qw [0:NQ-1], qrb [0:NQ-1];
    logic [2:0] qb [0:NQ-1];
    int qcancel [0:NQ-1];
    int pspur, pgrant;
    int unsigned seed;
    tx_env #(.NEW(0),.NQ(NQ)) ea (.clk(clk), .rst(rst));
    tx_env #(.NEW(1),.NQ(NQ)) eb (.clk(clk), .rst(rst));
    initial begin
        int mode;
        if (!$value$plusargs("seed=%d", seed)) seed=1;
        void'($urandom(seed));
        pspur=$urandom_range(0,30); pgrant=$urandom_range(30,100);
        for (int b=0;b<24;b++) for (int a=0;a<1024;a++) mem[b][a]=8'($urandom);
        for (int i=0;i<NQ;i++) begin
            mode=$urandom_range(0,3);
            qcol[i]=8'($urandom);
            qw[i]= mode==1 ? 8'($urandom) : mode==2 ? 8'($urandom_range(0,24)) : 8'($urandom_range(140,200));
            qb[i]=3'($urandom);
            qrb[i]=$urandom_range(0,1) ? 8'($urandom_range(0,8)) : 8'($urandom);
            qcancel[i]=$urandom_range(0,49)==0 ? $urandom_range(1,8) : 0;
        end
        repeat (3) @(posedge clk);
        #2 rst=0;
    end
    initial begin
        int both=0, mism=0, missing=0, legal=0;
        wait (ea.qi>=NQ && eb.qi>=NQ);
        repeat (200) @(posedge clk);
        for (int i=0;i<NQ;i++) begin
            if (ea.res_ok[i] && eb.res_ok[i]) begin
                both++;
                if (ea.res_legal[i]) legal++;
                if (ea.res[i]!==eb.res[i] || ea.res_legal[i]!==eb.res_legal[i]) begin
                    mism++;
                    if (mism<6) $display("MISMATCH qc=%0d,%0d,%0d q=%0d col=%0d w=%0d band=%0d rb=%0d ref=%0d/%0d new=%0d/%0d", qcancel[i], ea.cancelled[i], eb.cancelled[i], i, qcol[i], qw[i], qb[i], qrb[i], ea.res[i], ea.res_legal[i], eb.res[i], eb.res_legal[i]);
                end
            end else if (!ea.cancelled[i] && !eb.cancelled[i]) missing++;
        end
        $display("TX seed=%0d queries=%0d both=%0d legal=%0d mismatches=%0d missing=%0d cyc_ref=%0d cyc_new=%0d",
                 seed, NQ, both, legal, mism, missing, ea.cyc, eb.cyc);
        $finish;
    end
endmodule
