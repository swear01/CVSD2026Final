`timescale 1ns/100fs
module sce255_query_cancel_tb;
    timeunit 1ns; timeprecision 100fs;
    logic clk=0;
    always #5 clk=~clk;
    logic rst, s3_valid, s3_ready, writer_idle, table_done;
    logic [6:0] row;
    logic [7:0] group_x;
    logic [23:0] wr, mr, wg, mg, qv;
    logic [239:0] wa, ma, qa, req_addr;
    logic [191:0] wd, qd;
    logic query_valid, query_ready, cancel, idle, result_valid, result_ready;
    logic [7:0] query_column;
    logic map_issue, map_accept, late_go, retry_pa, guard_hit, commit_fire;
    logic tanc_we, skip, full_ready, seed_owner, commit_req;
    logic [7:0] tc0, th0, tk;
    logic [47:0] dirs;
    logic s3_skip, bitmap_20_sent;
    logic [2:0] pend;
    wire ring_ok = pend==1 && seed_owner;
    logic [7:0] answer;
    logic [2:0] done_band;
    int finished, accepted, returned, hits, goes, retires, issues, skip_writes;

    sce255_compact63_write producer(
        .i_clk(clk), .i_rst(rst), .i_cancel(1'b0),
        .i_s3_valid(s3_valid), .o_s3_ready(s3_ready),
        .i_s3_row(row), .i_s3_x(group_x), .i_width(8'd183),
        .i_s3_dirs(dirs), .i_skip(s3_skip), .i_left_seed(8'd95), .i_anchor_x(8'd0), .i_mirror(1'b0),
        .o_bottom_ancestor(), .o_w_valid(wr), .o_w_addr(wa), .o_w_data(wd),
        .i_w_grant(wg), .o_quiescent(writer_idle), .o_table_done(table_done), .o_done_band(done_band)
    );
    sce255_compact63_query consumer(
        .i_clk(clk), .i_rst(rst), .i_cancel(cancel),
        .i_query_valid(map_issue), .o_query_ready(query_ready),
        .i_query_col(query_column), .i_query_band(3'd0), .i_width(8'd183), .i_rank_base(8'd0),
        .o_m_valid(mr), .o_m_addr(ma), .i_m_grant(mg),
        .i_q_valid(qv), .i_q_addr(qa), .i_q_data(qd),
        .o_result_valid(result_valid), .o_ancestor(answer), .i_result_ready(result_ready),
        .o_quiescent(idle)
    );
    sce_late_retry_guard guard(
        .clk(clk), .rst(rst), .bt(1'b1), .skip(skip),
        .query_valid(query_valid), .query_col(query_column),
        .same_owner(1'b1), .drained(1'b1), .compact_quiescent(idle),
        .map_ready(query_ready), .ring_ok(ring_ok), .all_clear(1'b0),
        .full_ready(full_ready), .commit_req(commit_req), .prior_retire_qualified(1'b0),
        .tanc0(8'd120), .native_tanc_we(1'b1), .native_tc0(8'd100),
        .native_th0(8'd100), .native_tk(8'hf0),
        .guard_hit(guard_hit), .map_issue(map_issue), .map_accept(map_accept), .map_cancel(cancel),
        .new_effect_enable(), .commit_fire(commit_fire), .prior_retire(),
        .late_go(late_go), .retry_pa(retry_pa), .tanc_we(tanc_we),
        .tc0(tc0), .th0(th0), .tk(tk)
    );
    sce255_banks #(.TAG_W(10)) memory(
        .i_clk(clk), .i_rst(rst), .i_hold(24'b0), .i_req_valid(wg|mg), .o_req_ready(),
        .i_req_write(wg), .i_req_addr(req_addr), .i_req_tag(req_addr), .i_req_data(wd),
        .o_rsp_valid(qv), .o_rsp_data(qd), .o_rsp_tag(qa)
    );

    assign wg=wr&{24{!rst}};
    assign mg=mr&~wg&{24{!rst}};
    for (genvar b=0; b<24; b=b+1) begin : ADDRESS
        assign req_addr[10*b+:10]=wg[b] ? wa[10*b+:10] : ma[10*b+:10];
    end

    always @(posedge clk) begin
        if (rst) begin
            finished<=0;
            accepted<=0;
            returned<=0;
            hits<=0;
            goes<=0;
            retires<=0;
            issues<=0;
            skip_writes<=0;
            bitmap_20_sent<=0;
        end else begin
            if (table_done) begin
                if (done_band!=0) $fatal(1,"unexpected table completion");
                finished<=finished+1;
            end
            if (s3_skip) begin
                int sent;
                sent=0;
                for (int b=0;b<24;b++) begin
                    if (wg[b]) begin
                        int y, slot;
                        y=int'(wa[10*b+:10])>>3;
                        slot=8*(y/2)+(b<12 ? b-8 : b-16);
                        if (!(slot>=26 && slot<46) && !(slot>=56 && slot<62))
                            $fatal(1,"skip overwrote retained byte %0d",slot);
                        sent++;
                    end
                end
                skip_writes<=skip_writes+sent;
            end else if (wg[20]) begin
                if (wa[200+:10]==10'd39) bitmap_20_sent<=1;
                if (wa[200+:10]==10'd103 && !bitmap_20_sent)
                    $fatal(1,"same-S3 bitmap/prefix order reversed");
            end
            if (guard_hit) hits<=hits+1;
            if (late_go) goes<=goes+1;
            if (commit_fire) retires<=retires+1;
            if (map_accept) issues<=issues+1;
            if (retry_pa && ({tc0,th0,tk}!==24'h7878e0 || tanc_we))
                $fatal(1,"retry PA used wrong threshold epoch");
            accepted<=accepted+$countones(mg);
            returned<=returned+$countones(qv);
            if (cancel && (|mr || result_valid || query_ready))
                $fatal(1,"cancel allowed new architectural effect");
        end
    end

    task automatic publish(input logic shifted, input logic right_only);
        @(negedge clk);
        s3_skip=right_only;
        for (int y=1;y<=16;y++) begin
            for (int x=right_only ? 96 : 0;x<183;x+=24) begin
                @(negedge clk);
                row=7'(y);
                group_x=8'(x);
                for (int k=0;k<24;k++)
                    dirs[2*k+:2]=shifted && x+k!=0 && x+k<183 ? 2'd1 : 2'd0;
                s3_valid=1;
                @(posedge clk);
                if (!s3_ready) $fatal(1,"producer refused legal live S3");
            end
        end
        @(negedge clk);
        s3_valid=0;
        wait (writer_idle);
        @(negedge clk);
        s3_skip=0;
    endtask

    initial begin
        rst=1;
        s3_valid=0;
        row=0;
        group_x=0;
        dirs=0;
        s3_skip=0;
        query_valid=0;
        query_column=0;
        result_ready=0;
        skip=1;
        seed_owner=0;
        pend=1;
        full_ready=0;
        commit_req=0;
        repeat (3) @(negedge clk);
        rst=0;
        publish(0,0);
        if (finished!=1) $fatal(1,"first map table did not commit");
        publish(0,1);
        if (finished!=2 || skip_writes!=26) $fatal(1,"skip mask did not preserve C44 bytes");

        @(negedge clk);
        query_column=71;
        query_valid=1;
        @(negedge clk);
        query_valid=0;
        @(negedge clk);
        if (!accepted || returned!=0) $fatal(1,"no outstanding real read at cancel");
        query_column=100;
        query_valid=1;
        @(negedge clk);
        if (idle || hits!=1 || issues!=1) $fatal(1,"guard lost accepted Q or let x100 through");
        query_valid=0;
        wait (idle);
        repeat (2) begin
            @(negedge clk);
            if (accepted!=returned || late_go) $fatal(1,"late go with an unqualified seed");
        end
        seed_owner=1;
        @(negedge clk);
        if (goes!=1 || !retry_pa) $fatal(1,"no same-owner retry PA");
        skip=0;

        publish(1,0);
        if (finished!=3 || goes!=1) $fatal(1,"retry map did not recommit");
        @(negedge clk);
        query_valid=1;
        repeat (2) begin
            @(negedge clk);
            if (issues!=1 || |mr) $fatal(1,"query before qualified replacement-map commit");
        end
        full_ready=1;
        @(negedge clk);
        query_valid=0;
        wait (result_valid);
        repeat (3) begin
            @(negedge clk);
            if (!result_valid || answer!=84) $fatal(1,"retry read old epoch or failed response hold");
        end
        result_ready=1;
        @(negedge clk);
        if (!idle || accepted!=returned) $fatal(1,"retry failed to retire");
        commit_req=1;
        @(negedge clk);
        commit_req=0;
        if (goes!=1 || retires!=1 || issues!=2 || hits!=1) $fatal(1,"duplicate effect");
        $display("QUERY_CANCEL PASS accepted=%0d returned=%0d tables=%0d skip_w=%0d hits=%0d goes=%0d commits=%0d",
                 accepted,returned,finished,skip_writes,hits,goes,retires);
        $finish;
    end
    initial #100000 $fatal(1,"query cancellation test timeout");
endmodule
