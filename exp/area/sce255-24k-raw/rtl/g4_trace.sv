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

    // A group's unused image-edge cells are free to take any legal
    // codebook choice. Fully occupied groups must match all four trits.
    function automatic logic [34:0] encode_row(
        input int k, delta, depth, start_x, width,
        input logic [33:0] dirs
    );
        int lo, hi, pos, code_at, count, x, rank;
        logic [511:0] words;
        logic [6:0] entries;
        logic [33:0] data;
        logic [7:0] trits, mask, word_data;
        logic legal, found;
        lo=lower(k,delta,depth);
        hi=upper(k,delta,depth);
        data='0;
        code_at=0;
        legal=1;
        for (int g=0;g<5;g++) begin
            if (lo+4*g<=hi) begin
                {entries,words}=book(group_key(k,delta,depth,g));
                count=int'(entries);
                trits=0;
                mask=0;
                for (int j=0;j<4;j++) begin
                    pos=lo+4*g+j;
                    x=start_x+pos;
                    if (pos<=hi && x>=0 && x<width) begin
                        trits[2*j+:2]=dirs[2*(4*g+j)+:2];
                        mask[2*j+:2]=2'b11;
                    end
                end
                rank=0;
                found=0;
                for (int i=0;i<64;i++) begin
                    word_data=words[8*i+:8];
                    if (i<count && !found && (word_data&mask)==trits) begin
                        rank=i;
                        found=1;
                    end
                end
                legal &= found;
                data |= 34'(rank)<<code_at;
                code_at += code_size(count);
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

// Current producer contract is one complete row per edge. A full row enters
// the direction plane at row_fire. A terminal row may bypass its plane into
// the new issue on that edge. Results have exact L2/L3 accept edges.
module sce255_g4_trace (
    input  logic         i_clk, i_rst, i_cancel,
    input  logic         i_begin,
    input  logic [7:0]   i_width,
    input  logic [71:0]  i_anchors,
    input  logic         i_row_valid,
    output logic         o_row_ready,
    input  logic [2:0]   i_row_band,
    input  logic [4:0]   i_row_depth,
    input  logic [33:0]  i_row_dirs,
    output logic [1:0]   o_issue,
    output logic [5:0]   o_issue_band,
    output logic [7:0]   o_issue_chunk,
    output logic [1:0]   o_result_valid,
    output logic [5:0]   o_result_band,
    output logic [13:0]  o_result_y,
    output logic [5:0]   o_result_count,
    output logic [63:0]  o_result_x,
    output logic        o_done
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
    logic [4:0] last_row [0:7], next_depth [0:7];
    logic [7:0] next_x [0:7];
    logic [2:0] left [0:7];
    logic [15:0] now, term_edge [0:7], ready_edge [0:7];
    logic [7:0] terminal, busy, done_mask;
    logic [7:0] ready_band, eff_done;
    logic [7:0] eff_x [0:7];
    logic [4:0] eff_depth [0:7];
    logic [15:0] eff_ready [0:7], eff_term [0:7];
    logic row_fire, terminal_fire;
    logic row_legal;
    logic [33:0] encoded;
    int row_base, capacity;
    int choice [0:1];
    logic [31:0] windows [0:1];
    logic [7:0] steps [0:1];
    logic signed [3:0] displacement [0:1];
    result_t new_result [0:1], feedback [0:1];
    result_t l2_0, l2_1;
    result_t l3_0, l3_1, l3_2;

    assign o_row_ready=active && !i_rst && !i_cancel &&
                       int'(i_row_depth)==int'(last_row[i_row_band])+1 &&
                       int'(i_row_depth)<=band_depth(int'(i_row_band));
    assign row_fire=i_row_valid && o_row_ready;
    assign terminal_fire=row_fire && int'(i_row_depth)==band_depth(int'(i_row_band));
    assign feedback[0]=l2_1;
    assign feedback[1]=l3_2;
    assign o_done=&eff_done && active && !i_rst && !i_cancel;

    always_comb begin : encode
        int b, k, d, y;
        b=int'(i_row_band);
        k=band_depth(b);
        d=int'(anchor[b+1])-int'(anchor[b]);
        y=int'(i_row_depth);
        row_base=row_offset(k,y);
        capacity=row_size(k,y);
        {row_legal,encoded}=encode_row(k,d,y,int'(anchor[b]),int'(width),i_row_dirs);
    end

    function automatic logic [33:0] row_at(input int band, depth);
        int row_base_at;
        logic [189:0] plane;
        row_base_at=row_offset(band_depth(band),depth);
        plane=band==7 ? 190'(plane15) : plane16[band];
        if (row_fire && int'(i_row_band)==band && int'(i_row_depth)==depth) return encoded;
        if (depth<1) return '0;
        return 34'(plane>>row_base_at);
    endfunction

    always_comb begin : choose
        int b, best;
        eff_done=done_mask;
        for (int j=0;j<8;j++) begin
            ready_band[j]=terminal[j] && !busy[j] && left[j]!=0;
            eff_ready[j]=ready_edge[j];
            eff_term[j]=term_edge[j];
            eff_x[j]=next_x[j];
            eff_depth[j]=next_depth[j];
        end
        if (terminal_fire) begin
            b=int'(i_row_band);
            ready_band[b]=1;
            eff_ready[b]=now;
            eff_term[b]=now;
        end
        for (int u=0;u<2;u++) begin
            if (feedback[u].valid) begin
                b=int'(feedback[u].band);
                eff_depth[b]=feedback[u].depth - 5'(feedback[u].count);
                eff_x[b]=feedback[u].prior_x;
                eff_ready[b]=now;
                ready_band[b]=left[b]!=0;
                if (left[b]==0) eff_done[b]=1;
            end
        end
        for (int u=0;u<2;u++) begin
            best=-1;
            for (int j=0;j<8;j++) begin
                if (active && !i_rst && !i_cancel && ready_band[j] && (u==0 || choice[0]!=j)) begin
                    if (best<0 || left[j]>left[best] ||
                        (left[j]==left[best] && eff_ready[j]<eff_ready[best]) ||
                        (left[j]==left[best] && eff_ready[j]==eff_ready[best] &&
                         eff_term[j]<eff_term[best])) best=j;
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
        end
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || i_cancel || i_begin) begin
            active<=i_begin && !i_rst && !i_cancel;
            width<=i_width;
            now<=0;
            terminal<=0;
            busy<=0;
            done_mask<=0;
            l2_0<='0;
            l2_1<='0;
            l3_0<='0;
            l3_1<='0;
            l3_2<='0;
            if (i_begin) begin
                for (int j=0;j<9;j++) anchor[j]<=i_anchors[8*j+:8];
                for (int j=0;j<8;j++) begin
                    last_row[j]<=0;
                    next_x[j]<=i_anchors[8*(j+1)+:8];
                    next_depth[j]<=5'(band_depth(j));
                    left[j]<=3'd4;
                    ready_edge[j]<=0;
                    term_edge[j]<=0;
                end
            end
        end else if (active) begin
            now<=now+1'b1;
            l2_0<=new_result[0];
            l2_1<=l2_0;
            l3_0<=new_result[1];
            l3_1<=l3_0;
            l3_2<=l3_1;
            done_mask<=eff_done;
            if (row_fire) begin
                last_row[i_row_band]<=i_row_depth;
                for (int g=0;g<34;g++) begin
                    if (g<capacity) begin
                        if (i_row_band==7) plane15[row_base+g]<=encoded[g];
                        else plane16[i_row_band][row_base+g]<=encoded[g];
                    end
                end
            end
            if (terminal_fire) begin
                terminal[i_row_band]<=1;
                term_edge[i_row_band]<=now;
                ready_edge[i_row_band]<=now;
            end
            for (int u=0;u<2;u++) begin
                if (feedback[u].valid) begin
                    busy[feedback[u].band]<=0;
                    ready_edge[feedback[u].band]<=now;
                    next_x[feedback[u].band]<=feedback[u].prior_x;
                    next_depth[feedback[u].band]<=feedback[u].depth-5'(feedback[u].count);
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
        if (!i_rst && row_fire && !row_legal) $fatal(1,"G4 direction code absent");
        if (!i_rst) for (int u=0;u<2;u++) begin
            if (o_result_valid[u] && left[feedback[u].band]==0 &&
                feedback[u].prior_x!=anchor[feedback[u].band])
                $fatal(1,"G4 did not reach its decoded start band=%0d got=%0d expected=%0d",
                       feedback[u].band,feedback[u].prior_x,anchor[feedback[u].band]);
        end
    end
`endif
endmodule
