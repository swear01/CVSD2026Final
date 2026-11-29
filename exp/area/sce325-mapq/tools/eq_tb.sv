// Lockstep equivalence: sce255_compact63_query_ref vs sce255_compact63_query.
module eq_tb;
    parameter bit CHAIN = 1;
    logic clk=0, rst=1, cancel=0, qv=0, rready=1;
    logic [7:0] col, wid, rb;
    logic [2:0] qband;
    logic [23:0] grant, q_valid;
    logic [239:0] q_addr;
    logic [191:0] q_data;
    wire ready_a, ready_b, rv_a, rv_b, qu_a, qu_b;
    wire [23:0] mv_a, mv_b;
    wire [239:0] ma_a, ma_b;
    wire [7:0] an_a, an_b;
    wire [2:0] bd_a, bd_b;
    sce255_compact63_query_ref #(.CHAIN(CHAIN)) a (
        .i_clk(clk), .i_rst(rst), .i_cancel(cancel), .i_query_valid(qv), .o_query_ready(ready_a),
        .i_query_col(col), .i_width(wid), .i_query_band(qband), .i_rank_base(rb),
        .o_m_valid(mv_a), .o_m_addr(ma_a), .i_m_grant(grant), .i_q_valid(q_valid),
        .i_q_addr(q_addr), .i_q_data(q_data), .o_result_valid(rv_a), .o_ancestor(an_a),
        .i_result_ready(rready), .o_quiescent(qu_a), .o_response_band(bd_a));
    sce255_compact63_query #(.CHAIN(CHAIN)) b (
        .i_clk(clk), .i_rst(rst), .i_cancel(cancel), .i_query_valid(qv), .o_query_ready(ready_b),
        .i_query_col(col), .i_width(wid), .i_query_band(qband), .i_rank_base(rb),
        .o_m_valid(mv_b), .o_m_addr(ma_b), .i_m_grant(grant), .i_q_valid(q_valid),
        .i_q_addr(q_addr), .i_q_data(q_data), .o_result_valid(rv_b), .o_ancestor(an_b),
        .i_result_ready(rready), .o_quiescent(qu_b), .o_response_band(bd_b));

    // pending returns per bank: addr + countdown
    int unsigned seed;
    logic [9:0] pend_addr [0:23][$];
    int pend_due [0:23][$];
    longint cyc=0, results=0, legal_results=0, mism=0, grants=0, rets=0, cancels=0;
    int mode;
    int pcancel, pspur, pgrant;
    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed=1;
        void'($urandom(seed));
        pcancel=$urandom_range(0,3);
        pspur=$urandom_range(0,30);
        pgrant=$urandom_range(30,100);
    end
    always #5 clk=~clk;

    function automatic logic [9:0] rand_map_addr();
        int slot;
        slot=$urandom_range(0,503);
        return 10'(16*(slot/8) + (slot%8<4 ? 15 : 7));
    endfunction

    // drive inputs on negedge
    always @(negedge clk) begin
        cyc++;
        rst = cyc<3 || ($urandom_range(0,9999)==0);
        cancel = ($urandom_range(0,999) < pcancel*3);
        if (cancel) cancels++;
        rready = CHAIN ? 1'b1 : ($urandom_range(0,3)!=0);
        qv = $urandom_range(0,3)!=0;
        mode = $urandom_range(0,3);
        col = mode==0 ? 8'($urandom) : 8'($urandom_range(0,255));
        wid = mode==1 ? 8'($urandom_range(0,255)) : 8'($urandom_range(140,200));
        if (mode==2) wid = 8'($urandom_range(0,24));
        qband = 3'($urandom);
        rb = $urandom_range(0,1) ? 8'($urandom_range(0,8)) : 8'($urandom);
        // returns
        q_valid='0; q_addr='0; q_data='0;
        for (int bk=0;bk<24;bk++) begin
            q_data[8*bk+:8]=8'($urandom);
            q_addr[10*bk+:10]=10'($urandom);
            if (pend_due[bk].size()>0 && pend_due[bk][0]<=cyc && $urandom_range(0,3)!=0) begin
                q_valid[bk]=1'b1; q_addr[10*bk+:10]=pend_addr[bk][0];
                void'(pend_due[bk].pop_front()); void'(pend_addr[bk].pop_front()); rets++;
            end else if ($urandom_range(0,99)<pspur) begin
                q_valid[bk]=1'b1;
                q_addr[10*bk+:10]= $urandom_range(0,1) ? rand_map_addr() : 10'($urandom);
            end
        end
        #1;
        // grants: subset of requested (same for both)
        grant='0;
        for (int bk=0;bk<24;bk++)
            if (mv_a[bk] && $urandom_range(0,99)<pgrant) begin
                grant[bk]=1'b1;
            end
    end

    always @(posedge clk) begin
        if (!rst) begin
            for (int bk=0;bk<24;bk++) if (grant[bk]) begin
                pend_addr[bk].push_back(ma_a[10*bk+:10]);
                pend_due[bk].push_back(int'(cyc)+$urandom_range(0,5));
                grants++;
            end
        end else for (int bk=0;bk<24;bk++) begin pend_addr[bk].delete(); pend_due[bk].delete(); end
        if (rv_a) begin results++; end
        if (cyc>3 && ({ready_a,rv_a,qu_a,mv_a,ma_a,bd_a}!=={ready_b,rv_b,qu_b,mv_b,ma_b,bd_b} ||
            an_a!==an_b)) begin
            mism++;
            if (mism<10) $display("MISMATCH cyc=%0d ready %b/%b rv %b/%b q %b/%b mv %h/%h ma_eq=%0d an %h/%h state=%0d band=%0d col=%0d w=%0d",
                cyc,ready_a,ready_b,rv_a,rv_b,qu_a,qu_b,mv_a,mv_b,ma_a==ma_b,an_a,an_b,a.state,a.band,a.column,a.width);
        end
        if (cyc>3 && !rst && !cancel && a.state==1 && (a.left_mask&~a.accepted)==0 && a.flight_next==0) begin results+=0; if (a.legal) legal_results++; end
    end

    int unsigned ncyc;
    initial begin
        if (!$value$plusargs("cycles=%d", ncyc)) ncyc=200000;
        wait(cyc>=ncyc);
        $display("EQ seed=%0d CHAIN=%0d cycles=%0d results=%0d grants=%0d rets=%0d cancels=%0d legal=%0d mismatches=%0d",
                 seed, CHAIN, cyc, results, grants, rets, cancels, legal_results, mism);
        $finish;
    end
endmodule
