package sce255_g4_geometry;
    function automatic int lower(input int k, d, depth);
        return -depth > d-(k-depth) ? -depth : d-(k-depth);
    endfunction
    function automatic int upper(input int k, d, depth);
        return depth < d+(k-depth) ? depth : d+(k-depth);
    endfunction
    function automatic int band_depth(input int band);
        return band==7 ? 15 : 16;
    endfunction
    function automatic int offset(input logic [1:0] dir);
        return dir==1 ? -1 : dir==2 ? 1 : 0;
    endfunction
    function automatic logic [11:0] group_key(input int k, d, depth, group_no);
        int next_lo, next_hi, prior_lo, prior_hi, x, px;
        logic [11:0] key;
        next_lo=lower(k,d,depth);
        next_hi=upper(k,d,depth);
        prior_lo=lower(k,d,depth-1);
        prior_hi=upper(k,d,depth-1);
        key=0;
        for (int j=0;j<4;j++) begin
            x=next_lo+4*group_no+j;
            if (x>next_hi) key[3*j]=1;
            else for (int s=0;s<3;s++) begin
                px=x+offset(2'(s));
                key[3*j+s]=px>=prior_lo && px<=prior_hi;
            end
        end
        return key;
    endfunction
    `include "g4_book.svh"

    function automatic int code_size(input int n);
        if (n<=1) return 0;
        if (n<=2) return 1;
        if (n<=4) return 2;
        if (n<=8) return 3;
        if (n<=16) return 4;
        if (n<=32) return 5;
        return 6;
    endfunction
    function automatic int row_size(input int k, depth);
        return k==16 ? size16(depth) : size15(depth);
    endfunction
    function automatic int row_offset(input int k, depth);
        int amount;
        amount=0;
        for (int t=1;t<=16;t++) if (t<depth) amount+=row_size(k,t);
        return amount;
    endfunction

    // Rank one four-trit combination in U/L/R lexicographic order. For
    // each suffix, predecessor R forbids an immediately following L.
    // Unobserved image-edge cells take the first compatible legal choice.
    function automatic logic [13:0] encode_group(
        input logic [11:0] key,
        input logic [7:0] trits,
        input logic [3:0] care
    );
        logic [2:0] allowed [0:3], legal_mask [0:3];
        logic [6:0] normal [0:4], after_r [0:4], rank;
        logic common_ok [0:4], after_r_ok [0:4];
        logic prior_r, next_u, next_l;
        logic [1:0] selected;
        normal[4]=1;
        after_r[4]=1;
        common_ok[4]=1;
        after_r_ok[4]=1;
        for (int j=3;j>=0;j--) begin
            legal_mask[j]=key[3*j+:3];
            allowed[j]=care[j] ? legal_mask[j] & (3'b001 << trits[2*j+:2]) : legal_mask[j];
            after_r[j]=(legal_mask[j][0] ? normal[j+1] : 7'd0) +
                       (legal_mask[j][2] ? after_r[j+1] : 7'd0);
            normal[j]=after_r[j]+(legal_mask[j][1] ? normal[j+1] : 7'd0);
            after_r_ok[j]=(allowed[j][0] && common_ok[j+1]) ||
                          (allowed[j][2] && after_r_ok[j+1]);
            common_ok[j]=after_r_ok[j] || (allowed[j][1] && common_ok[j+1]);
        end
        rank=0;
        prior_r=0;
        for (int j=0;j<4;j++) begin
            next_u=allowed[j][0] && common_ok[j+1];
            next_l=allowed[j][1] && !prior_r && common_ok[j+1];
            selected=next_u ? 2'd0 : next_l ? 2'd1 : 2'd2;
            if (selected!=0 && legal_mask[j][0]) rank+=normal[j+1];
            if (selected==2 && legal_mask[j][1] && !prior_r) rank+=normal[j+1];
            prior_r=selected==2;
        end
        return {common_ok[0],normal[0],rank[5:0]};
    endfunction

    function automatic logic [34:0] encode_row(
        input int k, delta, depth, start_x, width,
        input logic [33:0] dirs
    );
        int lo, hi, pos, code_at, x;
        logic [6:0] entries;
        logic [33:0] data;
        logic [7:0] trits;
        logic [3:0] care;
        logic [5:0] rank;
        logic legal, found;
        lo=lower(k,delta,depth);
        hi=upper(k,delta,depth);
        data='0;
        code_at=0;
        legal=1;
        for (int g=0;g<5;g++) begin
            if (lo+4*g<=hi) begin
                trits=0;
                care=0;
                for (int j=0;j<4;j++) begin
                    pos=lo+4*g+j;
                    x=start_x+pos;
                    if (pos<=hi && x>=0 && x<width) begin
                        trits[2*j+:2]=dirs[2*(4*g+j)+:2];
                        care[j]=1'b1;
                    end
                end
                {found,entries,rank}=encode_group(group_key(k,delta,depth,g),trits,care);
                legal &= found;
                data |= 34'(rank)<<code_at;
                code_at += code_size(int'(entries));
            end
        end
        return {legal,data};
    endfunction

    function automatic logic [1:0] decode_cell(
        input logic [33:0] row_bits,
        input int k, delta, depth, pos
    );
        int lo, hi, group_no, at_bit, n, rank;
        logic [511:0] words;
        logic [6:0] entries;
        logic [7:0] word_data;
        lo=lower(k,delta,depth);
        hi=upper(k,delta,depth);
        if (depth<1 || pos<lo || pos>hi) return 2'd0;
        group_no=(pos-lo)/4;
        at_bit=0;
        for (int g=0;g<5;g++) begin
            if (g<group_no) begin
                {entries,words}=book(group_key(k,delta,depth,g));
                at_bit+=code_size(int'(entries));
            end
        end
        {entries,words}=book(group_key(k,delta,depth,group_no));
        n=code_size(int'(entries));
        rank=(int'(row_bits>>at_bit))&((1<<n)-1);
        word_data=words[8*rank+:8];
        return word_data[2*((pos-lo)%4)+:2];
    endfunction
endpackage

// Each band has an independent row-commit port. Endpoints are registered
// only after disclosure; a terminal row may bypass into same-edge issue.
// The two issue units return at L2 and L3.
module sce255_g4_trace #(parameter bit SHARE_COLLAR=0) (
    input  logic         i_clk, i_rst, i_cancel,
    input  logic         i_begin,
    input  logic [7:0]   i_width,
    input  logic [71:0]  i_anchors,
    input  logic [7:0]   i_band_valid,
    input  logic [7:0]   i_row_valid,
    output logic [7:0]   o_row_ready,
    input  logic [39:0]  i_row_depth,
    input  logic [271:0] i_row_dirs,
    output logic [1:0]   o_issue,
    output logic [5:0]   o_issue_band,
    output logic [7:0]   o_issue_chunk,
    output logic [1:0]   o_result_valid,
    output logic [5:0]   o_result_band,
    output logic [13:0]  o_result_y,
    output logic [5:0]   o_result_count,
    output logic [63:0]  o_result_x,
    output logic [15:0]  o_result_prior,
    output logic        o_done,
    output logic        o_y112_valid,
    output logic [7:0]  o_y112_x,
    input  wire  [7:0]  i_trace_permit,
    input  wire         i_rewind,
    output wire  [7:0]  o_prepared,
    input  wire [180:0]   i_collar_write,
    input  wire [1447:0]  i_collar_data,
    output wire [1447:0]  o_collar_live
);
    import sce255_g4_geometry::*;

    typedef struct packed {
        logic        valid;
        logic [2:0]  band;
        logic [4:0]  depth;
        logic [2:0]  count;
        logic [31:0] coords;
        logic [7:0]  prior_x;
    } result_t;

    logic active;
    logic [7:0] width;
    logic [7:0] anchor [0:8];
    logic [189:0] plane16 [0:6];
    logic [166:0] plane15;
    for (genvar n=0;n<181;n++) begin : G_COLLAR_READ
        if (!SHARE_COLLAR) assign o_collar_live[8*n+:8]=0;
        else if (n<161) assign o_collar_live[8*n+:8]=plane16[n/23][8*(n%23)+:8];
        else assign o_collar_live[8*n+:8]=plane15[8*(n-161)+:8];
    end
    logic [4:0] last_row [0:7], next_depth [0:7];
    logic [7:0] next_x [0:7];
    logic [2:0] left [0:7];
    logic [27:0] term_before, ready_before;
    wire [27:0] next_term_before, next_ready_before;
    wire [7:0] ready_preference [0:7];
    wire [7:0] ready_update;
    logic [7:0] described, terminal, busy, done_mask;
    logic [7:0] ready_band, eff_done;
    logic [7:0] eff_x [0:7];
    logic [4:0] eff_depth [0:7];
    logic [7:0] row_fire, terminal_fire, row_legal;
    logic [33:0] encoded [0:7];
    int row_base [0:7], capacity [0:7];
    int choice [0:1];
    logic [31:0] windows [0:1];
    logic [7:0] steps [0:1];
    logic signed [3:0] displacement [0:1];
    result_t new_result [0:1], feedback [0:1];
    result_t l2_0, l2_1;
    result_t l3_0, l3_1, l3_2;

    // Both units register the complete next chunk coordinate in stage one.
    // Bypass it only to the scheduler. Seam outputs still retire at L2/L3.
    wire result_t next_chunk [0:1];
    assign next_chunk[0]=l2_0;
    assign next_chunk[1]=l3_0;
    assign feedback[0]=l2_1;
    assign feedback[1]=l3_2;
    assign o_prepared=described;
    assign o_done=&eff_done && active && !i_rst && !i_cancel;

    for (genvar b=0;b<8;b++) begin : BAND_INPUT
        localparam int K=b==7 ? 15 : 16;
        wire [4:0] depth=i_row_depth[5*b+:5];
        assign o_row_ready[b]=active && described[b] && !i_rst && !i_cancel &&
                              depth==last_row[b]+5'd1 && depth<=5'(K);
        assign row_fire[b]=i_row_valid[b] && o_row_ready[b];
        assign terminal_fire[b]=row_fire[b] && depth==5'(K);
        always_comb begin : encoder
            int delta, y;
            delta=int'(anchor[b+1])-int'(anchor[b]);
            y=int'(depth);
            row_base[b]=row_offset(K,y);
            capacity[b]=row_size(K,y);
            {row_legal[b],encoded[b]}=row_fire[b]
                ? encode_row(K,delta,y,int'(anchor[b]),int'(width),i_row_dirs[34*b+:34])
                : 35'b0;
        end
    end

    function automatic logic [33:0] row_at(input int band, depth);
        int row_base_at;
        logic [189:0] plane;
        row_base_at=row_offset(band_depth(band),depth);
        plane=band==7 ? 190'(plane15) : plane16[band];
        if (row_fire[band] && int'(i_row_depth[5*band+:5])==depth) return encoded[band];
        if (depth<1) return '0;
        return 34'(plane>>row_base_at);
    endfunction

    // For each pair, keep the winner when both remaining chunk counts tie.
    // A single new event is younger. Simultaneous ready events use the
    // terminal order, with the smaller band winning simultaneous terminals.
    for (genvar hi=0;hi<8;hi++) begin : AGE
        assign ready_update[hi]=terminal_fire[hi] ||
               (next_chunk[0].valid && next_chunk[0].band==3'(hi)) ||
               (next_chunk[1].valid && next_chunk[1].band==3'(hi));
        assign ready_preference[hi][hi]=1'b0;
        for (genvar lo=0;lo<hi;lo++) begin : PAIR
            localparam int P=hi*(hi-1)/2+lo;
            assign next_term_before[P]=terminal_fire[hi] ? 1'b1 :
                                       terminal_fire[lo] ? 1'b0 : term_before[P];
            assign next_ready_before[P]=ready_update[hi] && ready_update[lo] ? next_term_before[P] :
                                        ready_update[hi] ? 1'b1 :
                                        ready_update[lo] ? 1'b0 : ready_before[P];
            assign ready_preference[lo][hi]=next_ready_before[P];
            assign ready_preference[hi][lo]=!next_ready_before[P];
        end
    end

    always_comb begin : choose
        int b, best;
        eff_done=done_mask;
        for (int j=0;j<8;j++) begin
            ready_band[j]=terminal[j] && !busy[j] && left[j]!=0;
            eff_x[j]=next_x[j];
            eff_depth[j]=next_depth[j];
            if (terminal_fire[j]) ready_band[j]=1;
        end
        for (int u=0;u<2;u++) begin
            if (next_chunk[u].valid) begin
                b=int'(next_chunk[u].band);
                eff_depth[b]=next_chunk[u].depth - 5'(next_chunk[u].count);
                eff_x[b]=next_chunk[u].prior_x;
                ready_band[b]=left[b]!=0;
            end
            if (feedback[u].valid && feedback[u].depth==5'(feedback[u].count))
                eff_done[feedback[u].band]=1;
        end
        for (int u=0;u<2;u++) begin
            best=-1;
            for (int j=0;j<8;j++) begin
                if (active && !i_rst && !i_cancel && i_trace_permit[j] &&
                    ready_band[j] && (u==0 || choice[0]!=j)) begin
                    if (best<0 || left[j]>left[best] ||
                        (left[j]==left[best] && ready_preference[j][best])) best=j;
                end
            end
            choice[u]=best;
        end
    end

    for (genvar u=0;u<2;u++) begin : UNIT
        always_comb begin : gather
            int b, k, delta, dep, pos;
            logic [33:0] row_data;
            windows[u]='0;
            b=choice[u];
            if (b>=0) begin
                k=band_depth(b);
                delta=int'(anchor[b+1])-int'(anchor[b]);
                dep=int'(eff_depth[b]);
                pos=int'(eff_x[b])-int'(anchor[b]);
                for (int s=0;s<4;s++) begin
                    row_data=row_at(b,dep-s);
                    for (int d=-3;d<=3;d++)
                        if (d>=-s && d<=s)
                            windows[u][2*(s*s+s+d)+:2]=decode_cell(row_data,k,delta,dep-s,pos+d);
                end
            end
        end
        sce255_g4_lookahead core(.rows(windows[u]),.choices(steps[u]),
                                  .displacement(displacement[u]));
        always_comb begin : result_words
            int b, x, current, count;
            b=choice[u];
            new_result[u]='0;
            o_issue[u]=b>=0;
            o_issue_band[3*u+:3]=0;
            o_issue_chunk[4*u+:4]=0;
            if (b>=0) begin
                x=int'(eff_x[b]);
                count=int'(eff_depth[b])<4 ? int'(eff_depth[b]) : 4;
                current=x;
                new_result[u].valid=1;
                new_result[u].band=3'(b);
                new_result[u].depth=eff_depth[b];
                new_result[u].count=3'(count);
                for (int j=0;j<4;j++) begin
                    if (j<count) begin
                        new_result[u].coords[8*j+:8]=8'(current);
                        current+=offset(steps[u][2*j+:2]);
                    end
                end
                new_result[u].prior_x=count==4 ? 8'(x+int'(displacement[u])) : 8'(current);
                o_issue_band[3*u+:3]=3'(b);
                o_issue_chunk[4*u+:4]=4'(4-int'(left[b]));
            end
            o_result_valid[u]=feedback[u].valid && !i_rst && !i_cancel;
            o_result_band[3*u+:3]=feedback[u].band;
            o_result_y[7*u+:7]={feedback[u].band,4'b0}+7'(feedback[u].depth);
            o_result_count[3*u+:3]=feedback[u].count;
            o_result_x[32*u+:32]=feedback[u].coords;
            o_result_prior[8*u+:8]=feedback[u].prior_x;
        end
    end

    // The final bottom-band packet covers rows 115..113. Its actual
    // predecessor is row 112, ready at the same feedback edge.
    wire [1:0] y112_result;
    for (genvar u=0;u<2;u++) begin : BOTTOM_RESULT
        assign y112_result[u]=o_result_valid[u] && feedback[u].band==7 &&
                              feedback[u].depth==5'(feedback[u].count);
    end
    assign o_y112_valid=active && !i_begin && (|y112_result);
    assign o_y112_x=y112_result[0] ? feedback[0].prior_x : feedback[1].prior_x;

    always_ff @(posedge i_clk) begin
        if (SHARE_COLLAR) begin
            for (int n=0;n<161;n++)
                if (i_collar_write[n]) plane16[n/23][8*(n%23)+:8]<=i_collar_data[8*n+:8];
            for (int n=161;n<181;n++)
                if (i_collar_write[n]) plane15[8*(n-161)+:8]<=i_collar_data[8*n+:8];
        end
        if (i_rst || i_cancel || i_begin || i_rewind) begin
            // Rewind samples alongside the real bottom retirement. Outputs for
            // that edge still come from its feedback packet.
            active<=(i_begin || i_rewind) && !i_rst && !i_cancel;
            width<=i_width;
            term_before<='1;
            ready_before<='1;
            if (i_rst || i_cancel) described<=0;
            else if (i_begin) described<=i_band_valid;
            else described<=8'h80;
            terminal<=0;
            busy<=0;
            done_mask<=i_rewind && !i_begin && !i_rst && !i_cancel ? 8'h80 : 8'b0;
            l2_0<='0;
            l2_1<='0;
            l3_0<='0;
            l3_1<='0;
            l3_2<='0;
            if (i_begin) begin
                for (int j=0;j<9;j++) begin
                    if ((j<8 && i_band_valid[j]) || (j>0 && i_band_valid[j-1]))
                        anchor[j]<=i_anchors[8*j+:8];
                end
            end
            if (i_begin || i_rewind) begin
                for (int j=0;j<8;j++) begin
                    if (i_begin || j!=7) begin
                        last_row[j]<=0;
                        if (i_begin && i_band_valid[j]) next_x[j]<=i_anchors[8*(j+1)+:8];
                        next_depth[j]<=5'(band_depth(j));
                        left[j]<=3'd4;
                    end
                end
            end
        end else if (active) begin
            term_before<=next_term_before;
            ready_before<=next_ready_before;
            l2_0<=new_result[0];
            l2_1<=l2_0;
            l3_0<=new_result[1];
            l3_1<=l3_0;
            l3_2<=l3_1;
            done_mask<=eff_done;
            described<=described|i_band_valid;
            for (int j=0;j<9;j++) begin
                if ((j<8 && i_band_valid[j]) || (j>0 && i_band_valid[j-1]))
                    anchor[j]<=i_anchors[8*j+:8];
            end
            for (int b=0;b<8;b++) begin
                if (i_band_valid[b] && !described[b]) next_x[b]<=i_anchors[8*(b+1)+:8];
                if (row_fire[b]) begin
                    last_row[b]<=i_row_depth[5*b+:5];
                    for (int g=0;g<34;g++) begin
                        if (g<capacity[b]) begin
                            if (b==7) plane15[row_base[b]+g]<=encoded[b][g];
                            else plane16[b][row_base[b]+g]<=encoded[b][g];
                        end
                    end
                end
                if (terminal_fire[b]) terminal[b]<=1;
            end
            for (int u=0;u<2;u++) begin
                if (next_chunk[u].valid) begin
                    busy[next_chunk[u].band]<=0;
                    next_x[next_chunk[u].band]<=next_chunk[u].prior_x;
                    next_depth[next_chunk[u].band]<=next_chunk[u].depth-5'(next_chunk[u].count);
                end
            end
            for (int u=0;u<2;u++) begin
                if (choice[u]>=0) begin
                    busy[choice[u]]<=1;
                    left[choice[u]]<=left[choice[u]]-1'b1;
                end
            end
            if (o_done) active<=0;
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && |(row_fire & ~row_legal)) $fatal(1,"G4 direction code absent");
        if (!i_rst && active && !i_begin && !i_cancel && !i_rewind && |(described & i_band_valid))
            $fatal(1,"G4 band described twice in a pass");
        if (!i_rst) for (int u=0;u<2;u++) begin
            if (o_result_valid[u] && feedback[u].depth==5'(feedback[u].count) &&
                feedback[u].prior_x!=anchor[feedback[u].band])
                $fatal(1,"G4 did not reach its decoded start band=%0d got=%0d expected=%0d",
                       feedback[u].band,feedback[u].prior_x,anchor[feedback[u].band]);
        end
    end
`endif
endmodule
