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
    output logic                o_busy_next,   // SCE321: open || todo!=0 after this edge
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

    // SCE318 window: an accepted group starts at x = 24*win_m + win_f with
    // win_f = mirror ? i_mk : 0 (mk <= 3). Every per-lane history access of
    // the group falls in history[x .. x+24] = win[0..24]: an 8:1 word select
    // of 28 entries, then a 4:1 fine shift.
    logic [1:0] win_f;
    logic [2:0] win_m;
    logic [7:0] word_win [0:27];
    logic [7:0] win [0:24];
    logic       lane_ok [0:LANES-1];
    always_comb begin : window
        logic [7:0] xb;
        win_f=mirror ? i_mk[1:0] : 2'd0;
        xb=i_s3_x-8'(win_f);
        win_m='0;
        for (int t=1;t<8;t++) if (xb>=8'(24*t)) win_m=3'(t);
        for (int j=0;j<28;j++) begin
            word_win[j]='0;
            for (int t=0;t<8;t++) if (win_m==3'(t) && 24*t+j<188) word_win[j]=history[24*t+j];
        end
        for (int i=0;i<25;i++) win[i]=word_win[i+int'(win_f)];
    end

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
            lane_ok[lane]=x<int'(i_width) && (!mirror || x<int'(i_me));
            if (lane_ok[lane]) begin
                if (i_s3_row[3:0]==1)
                    tag_next[lane]=8'(x+(direction==1 ? -1 : direction==2 ? 1 : 0));
                else if (direction==1) begin
                    if (first_group && lane==0)
                        tag_next[lane]=i_left_seed;
                    else
                        tag_next[lane]=lane==0 ? old_left : win[lane==0 ? 0 : lane-1];
                end else if (direction==2)
                    tag_next[lane]=mirror && x==int'(i_me)-1 ? i_mseed : win[lane+1];
                else
                    tag_next[lane]=win[lane];
            end
        end
    end

    // SCE318 window scatter: lane l of a group at x sets bit x+l+tag = 2x+2l+d,
    // d=tag-(x+l) in [TAG_LO,TAG_HI]. The OR of the lanes is a window that lands
    // at 2x+TAG_LO = 48*win_m + 2*win_f + TAG_LO.
    localparam int TAG_LO=-16, TAG_HI=16;
    localparam int GW=2*(LANES-1)+TAG_HI-TAG_LO+1;
    logic [GW-1:0] group_win;
    logic [GW+5:0] group_fine;
    logic [383:0]  group_bits;
    always_comb begin : scatter
        logic [8:0] d;
        group_win='0;
        for (int lane=0;lane<LANES;lane++) begin
            d=9'(tag_next[lane])-9'(i_s3_x)-9'(lane);
            for (int v=TAG_LO;v<=TAG_HI;v++)
                if (lane_ok[lane] && d==9'(v)) group_win[2*lane+v-TAG_LO]=1'b1;
        end
        group_fine=(GW+6)'(group_win)<<(2*win_f);
        group_bits='0;
        for (int b=0;b<384;b++)
            for (int t=0;t<8;t++)
                if (b-48*t-TAG_LO>=0 && b-48*t-TAG_LO<GW+6 && win_m==3'(t)) group_bits[b]=group_fine[b-48*t-TAG_LO];
    end

    always_comb begin : table_data
        int max_disc;
        logic [4:0] cnt;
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
            bitmap_with_group|=group_bits;
        end
        // Only the low five bits of each prefix count are kept, so the running
        // count is carried modulo 32.
        cnt=work_skip ? (work_wide ? 5'(120) : 5'(96)) : mirror ? 5'(i_mk) : 5'd0;
        prefix_bits='0;
        for (int p=0;p<24;p++) begin
            if (p!=0) begin
                // Mirror: page E/8 also counts the epoch's right bits below 2E;
                // page E/8+1 equals the epoch's own field (m2), shared bytes keep it.
                if (mirror && (p==4 || p==7 || p==10) && p==int'(i_me)/8+1)
                    prefix_bits[5*(p-1)+:5]=i_mcount[10*int'(work_band)+5+:5];
                else
                    prefix_bits[5*(p-1)+:5]=cnt-5'(min_value(p*8,work_width))+5'd8+
                        (mirror && (p==3 || p==6 || p==9) && p==int'(i_me)/8 ? i_mcount[10*int'(work_band)+:5] : 5'd0);
            end
            cnt+=5'($countones(bitmap_with_group[16*p+:16]));
        end
    end

    assign o_live32=i_mesel==2'd0 ? bitmap_with_group[32+:32] : i_mesel==2'd1 ? bitmap_with_group[80+:32] :
                                     bitmap_with_group[128+:32];

    // SCE318: slot 63*band+k sits in bank residue r=(k-band)&7, so each key
    // group g=k%8 owns one bank per band. Each group picks its own champion
    // with the original (floor(deadline/LANES), k) priority, then the band
    // rotates the eight champions onto banks 8..11/20..23.
    function automatic int key_cut(input int k);
        int cutoff;
        cutoff = k<48 ? 8*(k+1) : 16*(min_value(22,(8*(k-48)+7)/5)+1);
        return (cutoff+16)/2;
    endfunction

    logic       grp_valid [0:7];
    logic [2:0] grp_j [0:7];
    logic [7:0] grp_data [0:7];
    logic [2:0] bank_g [0:7], grp_r [0:7];
    logic       grp_grant [0:7];

    always_comb begin : write_ports
        int width_group, wsel;
        logic width_due;
        logic [3:0] score;
        logic [8:0] slot;
        // deadline = min(w-1, C[k]); deadline<=disclosed iff either term is,
        // and floor(min(w-1,C)/LANES) = min(floor((w-1)/LANES), floor(C/LANES)).
        width_due=work_width-1<=work_disclosed;
        width_group=0;
        for (int t=1;t<=255/LANES;t++)
            if (work_width-1>=LANES*t) width_group=t;
        o_w_valid='0;
        o_w_addr='0;
        o_w_data='0;
        after_grants=work_todo;
        for (int g=0;g<8;g++) begin
            grp_valid[g]=1'b0;
            grp_j[g]='0;
            grp_data[g]='0;
            score=4'd15;
            for (int j=0;j<8;j++) begin
                if (8*j+g<63) begin
                    if (!i_rst && !i_cancel && work_todo[8*j+g] && (width_due || key_cut(8*j+g)<=work_disclosed) &&
                        4'(min_value(width_group,key_cut(8*j+g)/LANES))<score) begin
                        grp_valid[g]=1'b1;
                        grp_j[g]=3'(j);
                        score=4'(min_value(width_group,key_cut(8*j+g)/LANES));
                        grp_data[g]=8*j+g<48 ? bitmap_with_group[8*(8*j+g)+:8] : 8'(prefix_bits >> (8*(8*j+g-48)));
                    end
                end
            end
        end
        for (int r=0;r<8;r++) begin
            bank_g[r]=3'(r)+work_band;
            wsel=r<4 ? 8+r : 16+r;
            slot=9'(63*int'(work_band))+9'(bank_g[r])+9'(8*int'(grp_j[bank_g[r]]));
            if (grp_valid[bank_g[r]]) begin
                o_w_valid[wsel]=1'b1;
                o_w_addr[10*wsel+:10]={slot[8:3],r<4 ? 4'd15 : 4'd7};
                o_w_data[8*wsel+:8]=grp_data[bank_g[r]];
            end
        end
        // Inverse rotation: group g faces bank residue (g-band)&7.
        for (int g=0;g<8;g++) begin
            grp_r[g]=3'(g)-work_band;
            grp_grant[g]=grp_valid[g] && i_w_grant[grp_r[g]<4 ? 8+grp_r[g] : 16+grp_r[g]];
            for (int j=0;j<8;j++)
                if (8*j+g<63 && grp_grant[g] && grp_j[g]==3'(j)) after_grants[8*j+g]=1'b0;
        end
        o_quiescent=!open && todo=='0;
        o_busy_next=!i_rst && !i_cancel && ((work_open && !o_table_done) || after_grants!='0);
        o_done_band=work_band;
        o_table_done=work_open && (capture_group ? last_group :
                     int'(disclosed)==int'(table_width)-1) && after_grants=='0 && !i_cancel;
    end

    // Lanes rotated by win_f onto word positions, and the old-left pick
    // min(W-1,x+23)-x (an accepted group always has x<W).
    logic [7:0] rot_tag [0:26];
    logic       rot_ok [0:26];
    logic [4:0] left_pick;
    always_comb begin : write_align
        for (int i=0;i<27;i++) begin
            rot_tag[i]='0;
            rot_ok[i]=1'b0;
            for (int f=0;f<4;f++)
                if (win_f==2'(f) && i-f>=0 && i-f<LANES) begin
                    rot_tag[i]=tag_next[i-f];
                    rot_ok[i]=lane_ok[i-f];
                end
        end
        left_pick=5'(LANES-1);
        for (int l=0;l<LANES-1;l++) if (int'(i_width)-1==int'(i_s3_x)+l) left_pick=5'(l);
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
                old_left<=win[left_pick];
                // Entry 24w+j takes lane j-win_f of a group in word w, or (j<3)
                // lane j+24-win_f of a group in word w-1.
                for (int w=0;w<8;w++)
                    for (int j=0;j<24;j++)
                        if (24*w+j<188) begin
                            if (win_m==3'(w) && rot_ok[j])
                                history[24*w+j]<=rot_tag[j];
                            else if (j<3 && w>0 && win_m==3'(w-1) && rot_ok[24+j])
                                history[24*w+j]<=rot_tag[24+j];
                        end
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
    // SCE318 window bounds, checked on every accepted group: start x=24m+mk' with
    // mk'=mirror?mk:0 and x<W; each live lane's tag within +-16 of its column
    // (so bit 2x+2l+d of the 384-bit map stays in the window and in range).
    // A mirror pass with mk>3 is vetoed upstream (mirror_bad_dp) at its row-1
    // check group; row 1 neither reads history nor captures the map, and the
    // FULL retry rewrites row 1. So mk>3 is legal only in row 1 before a cancel.
    logic sce318_bad_k;
    always @(posedge i_clk) begin
        if (i_rst || i_cancel) sce318_bad_k<=1'b0;
        else if (i_s3_valid && o_s3_ready) begin
            if (mirror && i_mk>8'd3) begin
                sce318_bad_k<=1'b1;
                if (i_s3_row!=7'd1)
                    $fatal(1,"compact63 SCE318 window: mirror mk=%0d beyond row 1 (row=%0d)",i_mk,i_s3_row);
            end else if (sce318_bad_k)
                $fatal(1,"compact63 SCE318 window: group after an unvetoed mk>3 mirror row");
            if (i_s3_x<(mirror ? i_mk : 8'd0) || (i_s3_x-(mirror ? i_mk : 8'd0))%8'd24!=0)
                $fatal(1,"compact63 SCE318 window: x=%0d mk=%0d mirror=%0d",i_s3_x,i_mk,mirror);
            if (i_s3_x>=i_width)
                $fatal(1,"compact63 SCE318 window: x=%0d >= width=%0d",i_s3_x,i_width);
            for (int lane=0;lane<LANES;lane++)
                if (lane_ok[lane] && (int'(tag_next[lane])-(int'(i_s3_x)+lane)<TAG_LO ||
                                      int'(tag_next[lane])-(int'(i_s3_x)+lane)>TAG_HI ||
                                      int'(i_s3_x)+lane+int'(tag_next[lane])>383))
                    $fatal(1,"compact63 SCE318 window: x=%0d lane=%0d tag=%0d",i_s3_x,lane,tag_next[lane]);
        end
    end
`endif
endmodule
// A query is created only by the pre-grant guard's accepted request. The
// query tracks each accepted physical M until its address-matched Q arrives.
//
// SCE325 narrow form. Slot 63*band+k lives in bank lane r=(k-band)&7
// (physical bank r<4 ? 8+r : 16+r) at word 8*band+k/8-(k%8<band), so lane
// c=k%8 of every k is one rotation of the eight MAP banks. A query covers
// at most three pages (first..first+2), so only their page and field bytes
// are kept: 12 bytes instead of 63.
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

    // First field byte offset 5*(first-1)/8 (0 for first==0).
    function automatic logic [4:0] fw_of(input logic [4:0] first);
        logic [6:0] f0;
        f0=7'(5*(first-5'd1));
        return first==5'd0 ? 5'd0 : 5'(f0>>3);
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

`ifdef SCE329_FASTMASK
    // SCE329 (variant, `define SCE329_FASTMASK): query_mask without the col+width adder.
    // Exhaustively equal to query_mask (65536 col/width pairs). Off by default: at the
    // partition level a faster left_b cone lets DC upsize the rest (critical range). With col={cq,c3} and
    // width={wh,wl}, col+width>16p iff cq+wh >= 2p+1-e, e=(c3+wl>=1)+(c3+wl>=9).
    // rng[p] (p>=1) also needs cq in p-1..p+1, so with cq=p+d the test is
    // wh >= p+1-d-e: thermometer decodes of wh, no carry chain.
    function automatic logic [62:0] query_mask_fast(input logic [7:0] col, w);
        logic [62:0] mask;
        logic [4:0] cq, wh;
        logic [2:0] c3, wl;
        logic [3:0] l;
        logic [1:0] e;
        logic [23:0] rng;
        logic [33:0] ge;                // ge[K+2] = wh>=K, K=-2..31
        logic t;
        int field, byte_id;
        cq=col[7:3]; c3=col[2:0]; wh=w[7:3]; wl=w[2:0];
        l=4'(c3)+4'(wl);
        e=2'(l!=4'd0)+2'(l>=4'd9);
        for (int K=-2;K<32;K++) ge[K+2]=K<=0 ? 1'b1 : wh>=5'(K);
        rng[0]=cq<=5'd1;
        for (int p=1;p<24;p++) begin
            rng[p]=1'b0;
            for (int d=-1;d<=1;d++) begin
                // K = p+1-d-e, K+2 = p+3-d-e
                t=e==2'd0 ? ge[p+3-d] : e==2'd1 ? ge[p+2-d] : ge[p+1-d];
                if (p+d>=0 && p+d<32) rng[p]|=cq==5'(p+d) && t;
            end
        end
        mask='0;
        for (int k=0;k<48;k++) mask[k]=rng[k/2] && {1'b0,w}>9'(4*k);
        for (int i=0;i<15;i++) begin
            logic member;
            member=1'b0;
            for (int p=1;p<24;p++) begin
                field=5*(p-1);
                byte_id=field/8;
                if (byte_id==i || (field%8>3 && byte_id+1==i)) member|=rng[p];
            end
            mask[48+i]=member && {1'b0,w}>9'(8*((8*i+5)/5));
        end
        return mask;
    endfunction
`endif

    // SCE325t form. Start loads the query mask directly into bank lanes
    // (left_b[r][j] = word j of lane r, k=8j+((r+band)&7)); from the next
    // cycle each bank requests its lowest pending word. Flight is kept per
    // bank word. Completion is seen from registered state, then S1 (rank,
    // in-byte prefix counts) and S2 (rank-th set bit, page pick, ancestor).
    // Result values equal the single-cycle form; i_rank_base must hold for
    // the life of a query.
    assign o_query_ready=(state==IDLE || (CHAIN && state==OUT && i_result_ready)) &&
                         !i_rst && !i_cancel;
    assign start_query=i_query_valid && o_query_ready;
`ifdef SCE329_FASTMASK
    assign start_mask=query_mask_fast(i_query_col,i_width);
`else
    assign start_mask=query_mask(i_query_col,i_width);
`endif
    assign o_quiescent=state==IDLE;
    assign o_response_band=band;
    assign o_result_valid=state==OUT && !i_rst && !i_cancel;
    assign issue_band=band;
    assign issue_mask='0;
    assign accepted='0;
    assign returned='0;
    assign flight_next='0;

    logic [7:0] bank_grant, bank_qv;
    logic [9:0] bank_qa [0:7];
    logic [7:0] bank_qd [0:7];
    for (genvar r=0;r<8;r++) begin : G_BANK
        assign bank_grant[r]=i_m_grant[lane_bank(r)];
        assign bank_qv[r]=i_q_valid[lane_bank(r)];
        assign bank_qa[r]=i_q_addr[10*lane_bank(r)+:10];
        assign bank_qd[r]=i_q_data[8*lane_bank(r)+:8];
    end

    // SCE329: address of lane r's lowest pending word, from its isolated
    // lowest bit: j and j-1 are both direct encodings (no decrement).
    function automatic logic [9:0] req_addr(input logic [2:0] bnd, bm1, input logic [7:0] v, input logic brw, input int r);
        logic [7:0] oh;
        logic [2:0] j, jm1;
        logic [5:0] up;
        logic seen;
        seen=1'b0;
        for (int i=0;i<8;i++) begin oh[i]=v[i] && !seen; seen|=v[i]; end
        j=3'd0; jm1=3'd0;
        for (int i=0;i<8;i++) if (oh[i]) j|=3'(i);
        for (int i=1;i<8;i++) if (oh[i]) jm1|=3'(i-1);
        up=!brw ? {bnd,j} : (oh[0] ? {bm1,3'd7} : {bnd,jm1});
        return {up, r<4 ? 4'hf : 4'h7};
    endfunction

    // Bank-lane rotation of a k-space mask.
    function automatic logic [7:0] lane_bits(input logic [62:0] m, input logic [2:0] bnd, input int r);
        logic [2:0] c;
        logic [7:0] v;
        c=3'(r)+bnd;
        for (int j=0;j<8;j++) v[j]=(8*j+int'(c)<63) ? m[8*j+int'(c)] : 1'b0;
        return v;
    endfunction

    function automatic logic [2:0] low_j(input logic [7:0] v);
        logic [2:0] j;
        j=3'd0;
        for (int i=7;i>=0;i--) if (v[i]) j=3'(i);
        return j;
    endfunction

    logic [1:0] rd_age;                 // READ cycles since start, saturating at 3
    logic [7:0] left_b [0:7];
    logic [7:0] flight_b [0:7];
    logic [7:0] req_v;
    logic [2:0] req_j [0:7];
    logic [7:0] d_borrow;               // lane (r+band)&7 < band
    logic [2:0] d_band_m1;
    logic [4:0] first_q;
    for (genvar r=0;r<8;r++) begin : G_OUT
        assign req_v[r]=state==READ && |left_b[r];
        assign req_j[r]=low_j(left_b[r]);
        assign o_m_valid[lane_bank(r)]=req_v[r] && !i_cancel && !i_rst;
        // Raw uses o_m_addr only under o_m_valid, so it is not gated.
        assign o_m_addr[10*lane_bank(r)+:10]=req_addr(band,d_band_m1,left_b[r],d_borrow[r],r);
    end
    for (genvar b=0;b<24;b++) begin : G_IDLE_BANK
        if (!((b>=8 && b<12) || b>=20)) begin : G_Z
            assign o_m_valid[b]=1'b0;
            assign o_m_addr[10*b+:10]=10'd0;
        end
    end

    // Return match per bank word: word j of lane r is {band,j}-borrow.
    logic [7:0] ret_b [0:7];
    logic [7:0] grant_b;
    always_comb begin : returns
        logic lowok, up_eq, up_m1;
        for (int r=0;r<8;r++) begin
            lowok=bank_qa[r][3:0]==(r<4 ? 4'hf : 4'h7);
            up_eq=bank_qa[r][9:7]==band;
            up_m1=bank_qa[r][9:4]=={d_band_m1,3'd7};
            for (int j=0;j<8;j++)
                ret_b[r][j]=flight_b[r][j] && bank_qv[r] && lowok &&
                    (!d_borrow[r] ? up_eq && bank_qa[r][6:4]==3'(j) :
                     j==0 ? up_m1 : up_eq && bank_qa[r][6:4]==3'(j-1));
            grant_b[r]=req_v[r] && bank_grant[r] && !i_cancel && !i_rst;
        end
    end

    // Window slots and per-query decode constants (two register steps from
    // column/width/band/rank base; used from the third READ cycle).
    logic [2:0] slot_r [0:8];
    logic [2:0] slot_j [0:8];
    logic [8:0] slot_ok;
    logic [3:0] d_sh;
    logic d_p0;
    logic [5:0] a_last;
    logic [4:0] p_q [1:2];              // first+1, first+2 (latched at start)
    logic [4:0] fw_q;                   // first field byte - 48 (latched at start)
    logic [7:0] a_lim [0:2];
    logic [2:0] d_act;
    // Rank thresholds (SCE325 v9 form): lr=E-fld with fld in 0..31, so
    // lr>0 iff E>31 or (E>0 and fld<=E-1); lr<=16 iff E<=16 or (E<=47 and
    // fld>=E-16). Only 5-bit residues of E-1 and E-16 are kept.
    logic [4:0] d_em1 [0:2];
    logic [4:0] d_e16 [0:2];
    logic [2:0] d_gt31, d_le0, d_r16ok, d_r16no;
    logic [4:0] d_lr0m1;                // column-rank_base (page 0 when first==0)
    logic d_p0pos, d_p0rok;
    logic [7:0] d_base [0:2];
    logic [7:0] rank_base_q;
    always_ff @(posedge i_clk) begin : derive
        logic [4:0] first;
        logic [5:0] p, k, fw;
        logic [6:0] f0;
        logic [2:0] c;
        first=first_q;
        f0=7'(5*(first-5'd1));
        fw=6'(fw_q);
        d_sh<=first==5'd0 ? 4'd0 : 4'(f0[2:0])+4'd5;
        d_p0<=first==5'd0;
        d_lr0m1<=5'(column-rank_base_q);
        d_p0pos<=11'(column)+11'sd1>11'(rank_base_q);
        d_p0rok<=11'(column)+11'sd1>11'(rank_base_q) && 11'(column)+11'sd1<=11'(rank_base_q)+11'sd16;
        a_last<=last_of(column,width);
        for (int t=0;t<3;t++) begin
            p=t==0 ? 6'(first) : 6'(p_q[t]);
            a_lim[t]<=8'({p,3'b0})<width ? 8'({p,3'b0}) : width;
            d_act[t]<=p<=a_last && p<6'd24;
            d_em1[t]<=5'(11'(column)+11'sd8-11'(a_lim[t]));
            d_e16[t]<=5'(11'(column)-11'sd7-11'(a_lim[t]));
            d_gt31[t]<=11'(column)+11'sd9>11'(a_lim[t])+11'sd31;
            d_le0[t]<=11'(column)+11'sd9<=11'(a_lim[t]);
            d_r16ok[t]<=11'(column)+11'sd9<=11'(a_lim[t])+11'sd16;
            d_r16no[t]<=11'(column)+11'sd9>11'(a_lim[t])+11'sd47;
            d_base[t]<={p[3:0],4'b0}-column;
        end
        for (int i=0;i<9;i++) begin
            k=i<6 ? 6'({first,1'b0})+6'(i) : 6'd48+fw+6'(i-6);
            c=k[2:0];
            slot_r[i]<=c-band;
            slot_j[i]<=k[5:3];
            slot_ok[i]<=i<6 ? k<6'd48 : k<6'd63;
        end
    end

    // SCE329: slot i is word slot_j of lane slot_r, so its return is ret_b
    // there. Page bytes are kept; field bytes go straight into fsh, the
    // 15-bit field window {k8,k7,k6,5'b0}>>d_sh (OR-accumulated: each byte
    // returns once and starts at 0).
    logic [8:0] slot_ret;
    logic [7:0] slot_qd [0:8];
    logic [7:0] kept [0:5];
    logic [14:0] fsh, fsh_add;
    always_comb begin : capture
        logic [28:0] w;
        fsh_add='0;
        for (int i=0;i<9;i++) begin
            slot_qd[i]=bank_qd[slot_r[i]];
            slot_ret[i]=slot_ok[i] && ret_b[slot_r[i]][slot_j[i]];
        end
        for (int i=6;i<9;i++) begin
            w=29'(slot_qd[i])<<(5+8*(i-6));
            if (slot_ret[i]) fsh_add|=15'(w>>d_sh);
        end
    end

    // S1: field, rank-1 (rank_hi = rank - low-byte count), positivity, and
    // in-byte exclusive prefix counts of each page. Bit j of a byte has at
    // most j set bits below it, so only clog2(j+1) count bits are kept.
    logic [2:0] s1_pos, s1_rok;
    logic [4:0] s1_rlo [0:2];
    logic [4:0] s1_rhi [0:2];
    logic [2:0] s1_pre [0:2][0:15];
    always_ff @(posedge i_clk) begin : stage1
        logic [4:0] fld, cnt;
        logic gt, ok16;
        logic [3:0] n;
        for (int t=0;t<3;t++) begin
            fld=fsh[5*t+:5];
            cnt=5'($countones(kept[2*t]));
            if (t==0 && d_p0) begin
                s1_pos[t]<=d_act[t] && d_p0pos;
                s1_rok[t]<=d_p0rok;
                s1_rlo[t]<=d_lr0m1;
                s1_rhi[t]<=d_lr0m1-cnt;
            end else begin
                gt=d_gt31[t] || (!d_le0[t] && fld<=d_em1[t]);
                ok16=d_r16ok[t] || (!d_r16no[t] && fld>=d_e16[t]);
                s1_pos[t]<=d_act[t] && gt;
                s1_rok[t]<=gt && ok16;
                s1_rlo[t]<=d_em1[t]-fld;
                s1_rhi[t]<=d_em1[t]-fld-cnt;
            end
            for (int h=0;h<2;h++) begin
                n=4'd0;
                for (int j=0;j<8;j++) begin
                    s1_pre[t][8*h+j]<=3'(n) & (j>=4 ? 3'd7 : j>=2 ? 3'd3 : j>=1 ? 3'd1 : 3'd0);
                    n=n+4'(kept[2*t+h][j]);
                end
            end
        end
    end

    // S2: last positive page; its rank-th set bit; ancestor = base + bit.
    always_comb begin : decode
        logic [15:0] hit, bits;
        logic [3:0] lo, bnib;
        logic carry;
        ancestor_dec=8'd0-column;
        legal=1'b0;
        for (int t=0;t<3;t++) begin
            bits={kept[2*t+1],kept[2*t]};
            for (int j=0;j<16;j++)
                hit[j]=s1_rok[t] && bits[j] && {2'b0,s1_pre[t][j]}==(j<8 ? s1_rlo[t] : s1_rhi[t]);
            bnib=d_base[t][3:0];
            lo=4'd0;
            carry=1'b0;
            for (int j=0;j<16;j++) if (hit[j]) begin
                lo|=4'(bnib+4'(j));
                carry|=5'(bnib)+5'(j)>5'd15;
            end
            if (s1_pos[t]) begin
                ancestor_dec=|hit ? {d_base[t][7:4]+4'(carry), lo} : d_base[t];
                legal=|hit;
            end
        end
    end

    wire left_empty=(left_b[0]|left_b[1]|left_b[2]|left_b[3]|left_b[4]|left_b[5]|left_b[6]|left_b[7])==8'd0;
    wire flight_empty=(flight_b[0]|flight_b[1]|flight_b[2]|flight_b[3]|flight_b[4]|flight_b[5]|flight_b[6]|flight_b[7])==8'd0;
    wire done=state==READ && rd_age>=2'd2 && left_empty && flight_empty;
    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            state<=IDLE;
            for (int r=0;r<8;r++) begin left_b[r]<=0; flight_b[r]<=0; end
            column<=0;
            width<=0;
            band<=0;
            rank_base_q<=0;
            rd_age<=0;
            o_ancestor<=0;
        end else begin
            for (int r=0;r<8;r++) flight_b[r]<=(flight_b[r] & ~ret_b[r]) |
                (grant_b[r] ? 8'(1)<<req_j[r] : 8'd0);
            for (int i=0;i<6;i++)
                if (slot_ret[i] && !i_cancel && state==READ) kept[i]<=slot_qd[i];
            if (!i_cancel && state==READ) fsh<=fsh|fsh_add;
            if (state==READ && rd_age!=2'd3) rd_age<=rd_age+2'd1;
            if (i_cancel) begin
                for (int r=0;r<8;r++) left_b[r]<=0;
                state<=flight_empty ? IDLE : DRAIN;
            end else if (start_query) begin
                band<=i_query_band;
                column<=i_query_col;
                width<=i_width;
                rank_base_q<=i_rank_base;
                first_q<=first_of(i_query_col);
                p_q[1]<=first_of(i_query_col)+5'd1;
                p_q[2]<=first_of(i_query_col)+5'd2;
                fw_q<=fw_of(first_of(i_query_col));
                d_band_m1<=i_query_band-3'd1;
                for (int r=0;r<8;r++) begin
                    d_borrow[r]<=3'(r)+i_query_band<i_query_band;
                    left_b[r]<=lane_bits(start_mask,i_query_band,r);
                end
                rd_age<=0;
                for (int i=0;i<6;i++) kept[i]<=0;
                fsh<=0;
                state<=READ;
            end else case (state)
                IDLE: begin end
                READ: begin
                    for (int r=0;r<8;r++)
                        if (grant_b[r]) left_b[r]<=left_b[r] & ~(8'(1)<<req_j[r]);
                    if (done) state<=DECODE;    // S1 latches this edge
                end
                DECODE: begin                   // S2
                    o_ancestor<=ancestor_dec;
                    state<=OUT;
                end
                OUT: if (i_result_ready) state<=IDLE;
                DRAIN: if (flight_empty) state<=IDLE;
                default: state<=IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && !i_cancel && !legal && state==DECODE)
            $fatal(1,"compact63 rank outside returned page band=%0d x=%0d",band,column);
        if (!i_rst && (i_m_grant & ~o_m_valid)!='0)
            $fatal(1,"compact63 unsolicited M grant");
        if (!i_rst && !i_cancel && state inside {READ, DECODE} && i_rank_base!==rank_base_q)
            $fatal(1,"compact63 rank base changed inside a query");
    end
`endif
endmodule
