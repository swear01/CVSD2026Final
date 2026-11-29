package sce255_compact63_layout;
    function automatic int map_slot(input int band, k);
        return 63*band+k;
    endfunction

    function automatic int map_bank(input int slot);
        return slot%8<4 ? 8+slot%8 : 16+slot%8;
    endfunction

    function automatic logic [9:0] map_addr(input int slot);
        return 10'(16*(slot/8) + (slot%8<4 ? 15 : 7));
    endfunction

    function automatic int min_value(input int a, b);
        return a<b ? a : b;
    endfunction

    function automatic int max_value(input int a, b);
        return a>b ? a : b;
    endfunction

    function automatic int release_column(input int k, width);
        int cutoff;
        cutoff = k<48 ? 8*(k+1) : 16*(min_value(22,(8*(k-48)+7)/5)+1);
        return min_value(width-1,(cutoff+16)/2);
    endfunction

    function automatic logic in_width(input int k, width);
        int max_q;
        max_q=2*width-2;
        return k<48 ? k<(max_q+8)/8 : k-48<(5*(max_q/16)+7)/8;
    endfunction

    function automatic int first_page(input int column);
        return max_value(column,2*column-16)/16;
    endfunction

    function automatic int last_page(input int column, width);
        return min_value(column+width-1,2*column+16)/16;
    endfunction

    function automatic logic [62:0] query_bytes(input int column, width);
        logic [62:0] mask;
        int first, last, field, byte_id;
        first=first_page(column);
        last=last_page(column,width);
        mask='0;
        for (int p=0;p<24;p++) begin
            if (p>=first && p<=last) begin
                mask[2*p]=in_width(2*p,width);
                mask[2*p+1]=in_width(2*p+1,width);
                if (p!=0) begin
                    field=5*(p-1);
                    byte_id=48+field/8;
                    mask[byte_id]=in_width(byte_id,width);
                    if (field%8>3) mask[byte_id+1]=in_width(byte_id+1,width);
                end
            end
        end
        return mask;
    endfunction
endpackage

// Directions are those already selected by live forward DP. Every valid S3
// group updates previous-row tags in place. The saved old left tag bridges
// adjacent groups. At terminal S3, x+tag bits and C44 ranks publish on due.
module sce255_compact63_write #(
    parameter int LANES=24
) (
    input  logic                i_clk, i_rst, i_cancel,
    input  logic                i_s3_valid,
    output logic                o_s3_ready,
    input  logic [6:0]          i_s3_row,
    input  logic [7:0]          i_s3_x, i_width,
    input  logic [2*LANES-1:0]  i_s3_dirs,
    input  logic                i_skip,
    input  logic [7:0]          i_left_seed,
    input  logic [7:0]          i_anchor_x,
    output logic [7:0]          o_bottom_ancestor,
    output logic [23:0]         o_w_valid,
    output logic [239:0]        o_w_addr,
    output logic [191:0]        o_w_data,
    input  logic [23:0]         i_w_grant,
    output logic                o_quiescent,
    output logic                o_table_done,
    output logic [2:0]          o_done_band,
    output wire [8*LANES-1:0]   o_s3_tags,
    output wire [7:0]           o_prev_f96,
    input  wire                 i_wide_boundary,
    // Mirror pass (SCE302): every x, tag and table width is in the epoch's
    // ("primed") coordinates, x' = x + k. Columns x' < i_me are recomputed;
    // the right side x' >= i_me keeps the epoch's table bytes.
    input  wire                 i_mirror,
    input  wire [7:0]           i_mk, i_mseed,
    input  wire [1:0]           i_mesel,       // E = 24 / 48 / 72
    input  wire [69:0]          i_mcount,      // per band {m2, md}: epoch right-side bits below 2E+16 / 2E
    output wire [7:0]           o_mhist,       // pre-edge tag of x' = E-1
    output wire [31:0]          o_live32,      // live bits q' in [2E-16, 2E+16)
    // SCE309: a merged mirror row ends at x' >= E; this group closes the row (disclosed = W-1).
    input  wire                 i_s3_last
);
    import sce255_compact63_layout::*;
    logic [7:0] history [0:187];
    // An omitted selector preserves the B96 standalone writer interface.
    logic wide_boundary;
    always_comb begin
        case (i_wide_boundary)
            1'b1: wide_boundary=1;
            default: wide_boundary=0;
        endcase
    end
    assign o_prev_f96=wide_boundary ? history[120] : history[96];
    // An unconnected mirror input (standalone writer benches) reads as FULL/B-skip.
    logic mirror;
    always_comb begin
        case (i_mirror)
            1'b1: mirror=1;
            default: mirror=0;
        endcase
    end
    logic s3_last;
    always_comb begin
        case (i_s3_last)
            1'b1: s3_last=1;
            default: s3_last=0;
        endcase
    end
    wire [7:0] i_me=i_mesel==2'd0 ? 8'd24 : i_mesel==2'd1 ? 8'd48 : 8'd72;
    assign o_mhist=i_mesel==2'd0 ? history[23] : i_mesel==2'd1 ? history[47] : history[71];
    logic [7:0] old_left;
    logic [7:0] tag_next [0:LANES-1];
    for (genvar lane=0;lane<LANES;lane++) assign o_s3_tags[8*lane+:8]=tag_next[lane];
    logic [383:0] bitmap, bitmap_with_group;
    logic [114:0] prefix_bits;
    logic [62:0] todo, work_todo, after_grants;
    logic [7:0] table_width, disclosed;
    logic [2:0] band, work_band;
    logic open, terminal_group, first_group, last_group, capture_group;
    logic work_open, work_skip, skip_table, work_wide, table_wide;
    int work_width, work_disclosed;
    int selected [0:23];

    always_comb begin : group_inputs
        terminal_group=i_s3_row!=0 && i_s3_row[3:0]==0;
        first_group=int'(i_s3_x)==(i_skip ? (wide_boundary ? 120 : 96) : mirror ? int'(i_mk) : 0);
        last_group=int'(i_s3_x)+LANES>=int'(i_width) || s3_last;
        o_s3_ready=!i_rst && !i_cancel && !(terminal_group && first_group && (open || todo!='0));
        capture_group=i_s3_valid && o_s3_ready && terminal_group;
        o_bottom_ancestor=history[i_anchor_x];
        for (int lane=0;lane<LANES;lane++) begin
            int x;
            logic [1:0] direction;
            x=int'(i_s3_x)+lane;
            direction=i_s3_dirs[2*lane+:2];
            tag_next[lane]='0;
            if (x<int'(i_width) && (!mirror || x<int'(i_me))) begin
                if (i_s3_row[3:0]==1)
                    tag_next[lane]=8'(x+(direction==1 ? -1 : direction==2 ? 1 : 0));
                else if (direction==1) begin
                    if (first_group && lane==0)
                        tag_next[lane]=i_left_seed;
                    else
                        tag_next[lane]=lane==0 ? old_left : history[x-1];
                end else if (direction==2)
                    tag_next[lane]=mirror && x==int'(i_me)-1 ? i_mseed : history[x+1];
                else
                    tag_next[lane]=history[x];
            end
        end
    end

    always_comb begin : table_data
        int count, p0, max_disc;
        bitmap_with_group=bitmap;
        work_todo=todo;
        work_width=int'(table_width);
        work_band=band;
        work_disclosed=int'(disclosed);
        work_skip=skip_table;
        work_wide=table_wide;
        work_open=open;
        if (capture_group) begin
            max_disc=s3_last ? int'(i_width)-1 : min_value(int'(i_width)-1,int'(i_s3_x)+LANES-1);
            work_disclosed=max_disc;
            if (first_group) begin
                bitmap_with_group='0;
                work_width=int'(i_width);
                work_band=i_s3_row[6:4]-3'd1;
                work_skip=i_skip;
                work_wide=wide_boundary;
                work_open=1'b1;
                for (int k=0;k<63;k++)
                    work_todo[k]=in_width(k,work_width) && (mirror ?
                                 (k<int'(i_me)/4-2 || (k>=48 && k<=48+(5*(int'(i_me)/8-1)+4)/8)) :
                                 (!i_skip || (k>=(work_wide ? 32 : 26) && k<48) || k>=(work_wide ? 58 : 56)));
            end
            for (int lane=0;lane<LANES;lane++) begin
                p0=int'(i_s3_x)+lane+int'(tag_next[lane]);
                if (int'(i_s3_x)+lane<int'(i_width) && (!mirror || int'(i_s3_x)+lane<int'(i_me)))
                    bitmap_with_group[p0]=1'b1;
            end
        end
        count=work_skip ? (work_wide ? 120 : 96) : mirror ? int'(i_mk) : 0;
        prefix_bits='0;
        for (int p=0;p<24;p++) begin
            if (p!=0) begin
                // Mirror: page E/8 also counts the epoch's right bits below 2E;
                // page E/8+1 equals the epoch's own field (m2), shared bytes keep it.
                if (mirror && (p==4 || p==7 || p==10) && p==int'(i_me)/8+1)
                    prefix_bits[5*(p-1)+:5]=i_mcount[10*int'(work_band)+5+:5];
                else
                    prefix_bits[5*(p-1)+:5]=5'(count-min_value(p*8,work_width)+8+
                        (mirror && (p==3 || p==6 || p==9) && p==int'(i_me)/8 ? int'(i_mcount[10*int'(work_band)+:5]) : 0));
            end
            for (int u=0;u<16;u++) count += int'(bitmap_with_group[16*p+u]);
        end
    end

    assign o_live32=i_mesel==2'd0 ? bitmap_with_group[32+:32] : i_mesel==2'd1 ? bitmap_with_group[80+:32] :
                                     bitmap_with_group[128+:32];

    always_comb begin : write_ports
        int score [0:23];
        int b, slot, deadline, release_group;
        o_w_valid='0;
        o_w_addr='0;
        o_w_data='0;
        for (int u=0;u<24;u++) begin
            selected[u]=-1;
            score[u]=1024;
        end
        if (!i_rst && !i_cancel) begin
            for (int k=0;k<63;k++) begin
                slot=map_slot(int'(work_band),k);
                b=map_bank(slot);
                deadline=release_column(k,work_width);
                // Native C44 offers every due byte of one S3 group in
                // wire-ID order. Distinct cutoffs within that group do not
                // give a later prefix byte priority over an earlier bitmap.
                release_group=deadline/LANES;
                if (work_todo[k] && deadline<=work_disclosed && release_group<score[b]) begin
                    selected[b]=k;
                    score[b]=release_group;
                end
            end
            for (int u=0;u<24;u++) begin
                if (selected[u]>=0) begin
                    o_w_valid[u]=1'b1;
                    o_w_addr[10*u+:10]=map_addr(map_slot(int'(work_band),selected[u]));
                    if (selected[u]<48)
                        o_w_data[8*u+:8]=bitmap_with_group[8*selected[u]+:8];
                    else
                        o_w_data[8*u+:8]=8'(prefix_bits >> (8*(selected[u]-48)));
                end
            end
        end
        after_grants=work_todo;
        for (int u=0;u<24;u++)
            if (o_w_valid[u] && i_w_grant[u]) after_grants[selected[u]]=1'b0;
        o_quiescent=!open && todo=='0;
        o_done_band=work_band;
        o_table_done=work_open && (capture_group ? last_group :
                     int'(disclosed)==int'(table_width)-1) && after_grants=='0 && !i_cancel;
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || i_cancel) begin
            bitmap<='0;
            todo<='0;
            open<=1'b0;
            band<=0;
            table_width<=0;
            disclosed<=0;
            skip_table<=1'b0;
            table_wide<=1'b0;
        end else begin
            todo<=after_grants;
            if (i_s3_valid && o_s3_ready && i_s3_row!=0) begin
                old_left<=history[min_value(int'(i_width)-1,int'(i_s3_x)+LANES-1)];
                for (int lane=0;lane<LANES;lane++)
                    if (int'(i_s3_x)+lane<int'(i_width) && (!mirror || int'(i_s3_x)+lane<int'(i_me)))
                        history[int'(i_s3_x)+lane]<=tag_next[lane];
            end
            if (capture_group) begin
                table_width<=8'(work_width);
                disclosed<=8'(work_disclosed);
                band<=work_band;
                skip_table<=work_skip;
                table_wide<=work_wide;
                bitmap<=bitmap_with_group;
            end
            open<=work_open && !o_table_done;
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk)
        if (!i_rst && !i_cancel && (i_w_grant & ~o_w_valid)!='0)
            $fatal(1,"compact63 unsolicited W grant");
`endif
endmodule

// A query is created only by the pre-grant guard's accepted request. The
// query tracks each accepted physical M until its address-matched Q arrives.
//
// SCE325 narrow form. Slot 63*band+k lives in bank lane r=(k-band)&7
// (physical bank r<4 ? 8+r : 16+r) at word 8*band+k/8-(k%8<band), so lane
// c=k%8 of every k is one rotation of the eight MAP banks. A query covers
// at most three pages (first..first+2), so only their six page bytes and
// three field bytes are kept: 9 bytes instead of 63.
module sce255_compact63_query #(
    parameter bit CHAIN = 0
) (
    input  logic         i_clk, i_rst, i_cancel,
    input  logic         i_query_valid,
    output logic         o_query_ready,
    input  logic [7:0]   i_query_col, i_width,
    input  logic [2:0]   i_query_band,
    input  logic [7:0]   i_rank_base,   // columns absent below x' = i_rank_base (mirror table)
    output logic [23:0]  o_m_valid,
    output logic [239:0] o_m_addr,
    input  logic [23:0]  i_m_grant,
    input  logic [23:0]  i_q_valid,
    input  logic [239:0] i_q_addr,
    input  logic [191:0] i_q_data,
    output logic         o_result_valid,
    output logic [7:0]   o_ancestor,
    input  logic         i_result_ready,
    output logic         o_quiescent,
    output wire [2:0]    o_response_band
);
    typedef enum logic [2:0] {IDLE, READ, DECODE, OUT, DRAIN} state_t;
    state_t state;
    logic [7:0] column, width;
    logic [2:0] band;
    logic [62:0] left_mask, flight_q, accepted, returned, flight_next;
    logic [7:0] ancestor_dec;
    logic legal;
    logic start_query;
    logic [2:0] issue_band;
    logic [62:0] start_mask, issue_mask;

    // Physical bank of lane r.
    function automatic int lane_bank(input int r);
        return r<4 ? 8+r : 16+r;
    endfunction

    // first_page(col) = max(col,2col-16)/16.
    function automatic logic [4:0] first_of(input logic [7:0] col);
        return col<8'd16 ? 5'd0 : 5'(col[7:3]-5'd1);
    endfunction

    // last_page(col,width) = min(col+width-1, 2col+16)/16 (-1/16 is 0).
    function automatic logic [5:0] last_of(input logic [7:0] col, w);
        logic [9:0] a, b;
        a={2'b0,col}+{2'b0,w};          // col+width, last column is a-1
        b={1'b0,col,1'b0}+10'd17;       // 2col+16+1
        if (a==10'd0) return 6'd0;
        return a<b ? 6'((a-10'd1)>>4) : 6'((b-10'd1)>>4);
    endfunction

    // in_width(k,width).
    function automatic logic in_w(input int k, input logic [7:0] w);
        logic [4:0] m;
        logic [7:0] lim;
        if (k<48) return {1'b0,w}>9'(4*k);
        m=w==8'd0 ? 5'd0 : 5'((w-8'd1)>>3);
        lim=8'((8'(5*m)+8'd7)>>3);
        return 8'(k-48)<lim;
    endfunction

    // query_bytes(col,width) as threshold tests on col/8, (col+width-1)/16,
    // (width-1)/4 and (width-1)/8.
    function automatic logic [62:0] query_mask(input logic [7:0] col, w);
        logic [62:0] mask;
        logic [8:0] s, s1;
        logic [4:0] cq, m;
        logic [5:0] q;
        logic nz, sz;
        logic [23:0] rng;
        int field, byte_id;
        nz=w!=8'd0;
        q=6'((w-8'd1)>>2);
        m=5'((w-8'd1)>>3);
        s={1'b0,col}+{1'b0,w};
        s1=s-9'd1;
        sz=s==9'd0;
        cq=col[7:3];
        for (int p=0;p<24;p++)
            rng[p]=6'(cq)<=6'(p+1) && (p==0 || (6'(cq)>=6'(p-1) && !sz && 5'(s1[8:4])>=5'(p)));
        mask='0;
        for (int p=0;p<24;p++) begin
            mask[2*p]=rng[p] && nz && q>=6'(2*p);
            mask[2*p+1]=rng[p] && nz && q>=6'(2*p+1);
        end
        for (int i=0;i<15;i++) begin
            logic member;
            member=1'b0;
            for (int p=1;p<24;p++) begin
                field=5*(p-1);
                byte_id=field/8;
                if (byte_id==i || (field%8>3 && byte_id+1==i)) member|=rng[p];
            end
            mask[48+i]=member && nz && m>=5'((8*i+5)/5);
        end
        return mask;
    endfunction

    assign o_query_ready=(state==IDLE || (CHAIN && state==OUT && i_result_ready)) &&
                         !i_rst && !i_cancel;
    assign start_query=i_query_valid && o_query_ready;
    assign start_mask=query_mask(i_query_col,i_width);
    assign issue_band=CHAIN && start_query ? i_query_band : band;
    assign issue_mask=CHAIN && start_query ? start_mask :
                      state==READ ? left_mask : 63'b0;
    assign o_quiescent=state==IDLE;
    assign o_response_band=band;
    assign o_result_valid=state==OUT && !i_rst && !i_cancel;

    // Per-bank-lane views of the eight MAP banks.
    logic [7:0] bank_grant, bank_qv;
    logic [9:0] bank_qa [0:7];
    logic [7:0] bank_qd [0:7];
    for (genvar r=0;r<8;r++) begin : G_BANK
        assign bank_grant[r]=i_m_grant[lane_bank(r)];
        assign bank_qv[r]=i_q_valid[lane_bank(r)];
        assign bank_qa[r]=i_q_addr[10*lane_bank(r)+:10];
        assign bank_qd[r]=i_q_data[8*lane_bank(r)+:8];
    end

    // Issue: lane c=k%8 holds k=8j+c in bank lane (c-issue_band)&7. The
    // lowest pending j of a lane is its one request.
    logic [7:0] lane_v;
    logic [2:0] lane_j [0:7];
    // Return: lane c sees bank lane (c-band)&7. Flight is nonzero only in
    // READ and DRAIN, where issue_band==band.
    always_comb begin : memory_commands
        logic [2:0] r, c;
        logic g, found, borrow, lowok, hit;
        logic [6:0] u;
        o_m_valid='0;
        o_m_addr='0;
        accepted='0;
        returned='0;
        for (int cc=0;cc<8;cc++) begin
            r=3'(cc)-issue_band;
            g=bank_grant[r];
            found=1'b0;
            lane_j[cc]=3'd0;
            for (int j=0;j<8;j++) begin
                if (8*j+cc<63) begin
                    if (!found && issue_mask[8*j+cc]) begin
                        found=1'b1;
                        lane_j[cc]=3'(j);
                        accepted[8*j+cc]=g && !i_cancel && !i_rst;
                    end
                end
            end
            lane_v[cc]=found && !i_cancel && !i_rst;

            r=3'(cc)-band;
            borrow=3'(cc)<band;
            lowok=bank_qa[r][3:0]==(r<3'd4 ? 4'hf : 4'h7);
            u={1'b0,bank_qa[r][9:4]}+7'(borrow);
            hit=bank_qv[r] && lowok && u[6:3]=={1'b0,band};
            for (int j=0;j<8;j++)
                if (8*j+cc<63)
                    returned[8*j+cc]=flight_q[8*j+cc] && hit && u[2:0]==3'(j);
        end
        for (int rr=0;rr<8;rr++) begin
            c=3'(rr)+issue_band;
            borrow=c<issue_band;
            o_m_valid[lane_bank(rr)]=lane_v[c];
            if (lane_v[c])
                o_m_addr[10*lane_bank(rr)+:10]=
                    {6'({issue_band,3'b0}+6'(lane_j[c])-6'(borrow)), rr<4 ? 4'hf : 4'h7};
        end
        flight_next=(flight_q|accepted)&~returned;
    end

    // Kept bytes. Pages first..first+2 use page bytes 2*first+i (i<6) and
    // field bits 5(p-1) from bytes 48+fw+i (i<3), fw=5(first-1)/8. Page
    // first+t's field starts at bit sh-5+5t of the field window.
    logic [4:0] first;
    logic [5:0] last;
    logic [5:0] fw;
    logic [3:0] sh;
    logic [5:0] pret;
    logic [2:0] fret;
    logic [7:0] pqd [0:5];
    logic [7:0] fqd [0:2];
    logic [7:0] pkept [0:5];
    logic [7:0] fkept [0:2];
    logic [7:0] pdec [0:5];
    logic [7:0] fdec [0:2];
    assign first=first_of(column);
    assign last=last_of(column,width);
    always_comb begin : window
        logic [6:0] f0;
        logic [5:0] k;
        f0=7'(5*(first-5'd1));
        fw=first==5'd0 ? 6'd0 : 6'(f0>>3);
        sh=first==5'd0 ? 4'd0 : 4'(f0[2:0])+4'd5;
        for (int i=0;i<6;i++) begin
            k=6'({first,1'b0})+6'(i);
            pqd[i]=bank_qd[k[2:0]-band];
            pret[i]=1'b0;
            for (int q=0;q<48;q++)
                if (k==6'(q)) pret[i]=returned[q];
        end
        for (int i=0;i<3;i++) begin
            k=fw+6'(i);
            fqd[i]=bank_qd[k[2:0]-band];
            fret[i]=1'b0;
            for (int q=0;q<15;q++)
                if (k==6'(q)) fret[i]=returned[48+q];
        end
    end
    for (genvar i=0;i<6;i++) begin : G_PDEC
        assign pdec[i]=CHAIN && pret[i] ? pqd[i] : pkept[i];
    end
    for (genvar i=0;i<3;i++) begin : G_FDEC
        assign fdec[i]=CHAIN && fret[i] ? fqd[i] : fkept[i];
    end

    always_comb begin : decode
        logic [5:0] p, page;
        logic signed [10:0] lr, rank;
        logic [28:0] fbits;
        logic [15:0] page_bits;
        logic [7:0] lim;
        logic [4:0] count;
        logic [3:0] bit_id;
        logic rank_ok;
        logic [1:0] c2 [0:7];
        logic [2:0] c4 [0:3];
        logic [3:0] c8 [0:1];
        logic [15:0] hit;
        fbits={fdec[2],fdec[1],fdec[0],5'b0}>>sh;
        page=6'd0;
        rank='0;
        page_bits=16'd0;
        for (int t=0;t<3;t++) begin
            p=6'(first)+6'(t);
            if (p==6'd0) lr=11'(column)+11'sd1-11'(i_rank_base);
            else begin
                lim=8'({p,3'b0})<width ? 8'({p,3'b0}) : width;
                lr=11'(column)+11'sd9-11'(lim)-11'(fbits[5*t+:5]);
            end
            if (p<=last && p<6'd24 && lr>11'sd0) begin
                page=p;
                rank=lr;
                page_bits={pdec[2*t+1],pdec[2*t]};
            end
        end
        // Rank-th set bit: prefix counts from aligned block counts.
        rank_ok=rank>11'sd0 && rank<=11'sd16;
        for (int i=0;i<8;i++) c2[i]=2'(page_bits[2*i])+2'(page_bits[2*i+1]);
        for (int i=0;i<4;i++) c4[i]=3'(c2[2*i])+3'(c2[2*i+1]);
        for (int i=0;i<2;i++) c8[i]=4'(c4[2*i])+4'(c4[2*i+1]);
        bit_id=4'd0;
        legal=1'b0;
        for (int j=0;j<16;j++) begin
            count=5'd0;
            if ((j+1)&8) count=count+5'(c8[0]);
            if ((j+1)&4) count=count+5'(c4[((j+1)&8)/4]);
            if ((j+1)&2) count=count+5'(c2[((j+1)&12)/2]);
            if ((j+1)&1) count=count+5'(page_bits[j]);
            if ((j+1)==16) count=5'(c8[0])+5'(c8[1]);
            hit[j]=rank_ok && page_bits[j] && count==rank[4:0];
        end
        for (int j=0;j<16;j++) if (hit[j]) bit_id|=4'(j);
        legal=|hit;
        ancestor_dec={page[3:0],4'b0}+8'(bit_id)-column;
    end

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            state<=IDLE;
            left_mask<=0;
            flight_q<=0;
            column<=0;
            width<=0;
            band<=0;
            o_ancestor<=0;
        end else begin
            flight_q<=flight_next;
            for (int i=0;i<6;i++)
                if (pret[i] && !i_cancel && state==READ) pkept[i]<=pqd[i];
            for (int i=0;i<3;i++)
                if (fret[i] && !i_cancel && state==READ) fkept[i]<=fqd[i];
            if (i_cancel) begin
                left_mask<=0;
                state<=flight_next=='0 ? IDLE : DRAIN;
            end else if (start_query) begin
                band<=i_query_band;
                column<=i_query_col;
                width<=i_width;
                left_mask<=start_mask&~accepted;
                for (int i=0;i<6;i++) pkept[i]<=0;
                for (int i=0;i<3;i++) fkept[i]<=0;
                state<=READ;
            end else case (state)
                IDLE: begin end
                READ: begin
                    left_mask<=left_mask&~accepted;
                    if ((left_mask&~accepted)=='0 && flight_next=='0) begin
                        if (CHAIN) begin
                            o_ancestor<=ancestor_dec;
                            state<=OUT;
                        end else state<=DECODE;
                    end
                end
                DECODE: begin
                    o_ancestor<=ancestor_dec;
                    state<=OUT;
                end
                OUT: if (i_result_ready) state<=IDLE;
                DRAIN: if (flight_next=='0) state<=IDLE;
                default: state<=IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && !i_cancel && !legal &&
            (state==DECODE || (CHAIN && state==READ && (left_mask&~accepted)=='0 && flight_next=='0)))
            $fatal(1,"compact63 rank outside returned page band=%0d x=%0d",band,column);
        if (!i_rst && (i_m_grant & ~o_m_valid)!='0)
            $fatal(1,"compact63 unsolicited M grant");
    end
`endif
endmodule
