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
    // SCE318: entry e holds the offset hist_d[e]=tag(e)-e (6-bit two's complement);
    // every stored tag lies within +-16 of its column (asserted below).
    logic signed [5:0] hist_d [0:187];
    // An omitted selector preserves the B96 standalone writer interface.
    logic wide_boundary;
    always_comb begin
        case (i_wide_boundary)
            1'b1: wide_boundary=1;
            default: wide_boundary=0;
        endcase
    end
    assign o_prev_f96=wide_boundary ? 8'(8'd120+8'(hist_d[120])) : 8'(8'd96+8'(hist_d[96]));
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
    assign o_mhist=i_mesel==2'd0 ? 8'(8'd23+8'(hist_d[23])) : i_mesel==2'd1 ? 8'(8'd47+8'(hist_d[47])) :
                                    8'(8'd71+8'(hist_d[71]));
    logic [7:0] old_left;
    logic [7:0] tag_next [0:LANES-1];
    logic signed [8:0] d_next [0:LANES-1];    // tag_next-(x+lane)
    for (genvar lane=0;lane<LANES;lane++) assign o_s3_tags[8*lane+:8]=tag_next[lane];
    logic [383:0] bitmap, bitmap_with_group;
    logic [114:0] prefix_bits;
    logic [62:0] todo, work_todo, after_grants, granted;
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
    logic signed [5:0] word_win [0:27];
    logic signed [5:0] win [0:24];
    logic       lane_ok [0:LANES-1];
    always_comb begin : window
        logic [7:0] xb;
        win_f=mirror ? i_mk[1:0] : 2'd0;
        xb=i_s3_x-8'(win_f);
        win_m='0;
        for (int t=1;t<8;t++) if (xb>=8'(24*t)) win_m=3'(t);
        for (int j=0;j<28;j++) begin
            word_win[j]='0;
            for (int t=0;t<8;t++) if (win_m==3'(t) && 24*t+j<188) word_win[j]=hist_d[24*t+j];
        end
        for (int i=0;i<25;i++) win[i]=word_win[i+int'(win_f)];
    end

    always_comb begin : group_inputs
        terminal_group=i_s3_row!=0 && i_s3_row[3:0]==0;
        first_group=int'(i_s3_x)==(i_skip ? (wide_boundary ? 120 : 96) : mirror ? int'(i_mk) : 0);
        last_group=int'(i_s3_x)+LANES>=int'(i_width) || s3_last;
        o_s3_ready=!i_rst && !i_cancel && !(terminal_group && first_group && (open || todo!='0));
        capture_group=i_s3_valid && o_s3_ready && terminal_group;
        o_bottom_ancestor=8'(i_anchor_x+8'(hist_d[i_anchor_x]));
        for (int lane=0;lane<LANES;lane++) begin
            int x;
            logic [1:0] direction;
            x=int'(i_s3_x)+lane;
            direction=i_s3_dirs[2*lane+:2];
            tag_next[lane]='0;
            d_next[lane]='0;
            lane_ok[lane]=x<int'(i_width) && (!mirror || x<int'(i_me));
            if (lane_ok[lane]) begin
                logic is_abs;
                logic [7:0] abs_tag;
                is_abs=1'b0;
                abs_tag='0;
                if (i_s3_row[3:0]==1)
                    d_next[lane]=direction==1 ? -9'sd1 : direction==2 ? 9'sd1 : 9'sd0;
                else if (direction==1) begin
                    if (lane==0) begin
                        is_abs=1'b1;
                        abs_tag=first_group ? i_left_seed : old_left;
                    end else
                        d_next[lane]=9'(win[lane==0 ? 0 : lane-1])-9'sd1;
                end else if (direction==2) begin
                    if (mirror && x==int'(i_me)-1) begin
                        is_abs=1'b1;
                        abs_tag=i_mseed;
                    end else
                        d_next[lane]=9'(win[lane+1])+9'sd1;
                end else
                    d_next[lane]=9'(win[lane]);
                if (is_abs) d_next[lane]=9'(abs_tag)-9'(x);
                tag_next[lane]=is_abs ? abs_tag : 8'(x)+8'(d_next[lane]);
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
            logic [TAG_HI-TAG_LO:0] hot;
            d=9'(d_next[lane])-9'(TAG_LO);
            hot=lane_ok[lane] && d<=9'(TAG_HI-TAG_LO) ? (TAG_HI-TAG_LO+1)'(1)<<d[5:0] : '0;
            group_win[2*lane+:TAG_HI-TAG_LO+1]|=hot;
        end
        group_fine=(GW+6)'(group_win)<<(2*win_f);
        group_bits='0;
        for (int b=0;b<384;b++)
            for (int t=0;t<8;t++)
                if (b-48*t-TAG_LO>=0 && b-48*t-TAG_LO<GW+6 && win_m==3'(t)) group_bits[b]=group_fine[b-48*t-TAG_LO];
    end

    // in_width(k,w) is monotone in w: it holds iff w >= width_floor(k).
    function automatic int width_floor(input int k);
        int t48 [0:14];
        t48='{9,17,33,41,57,73,81,97,105,121,137,145,161,169,185};
        return k<48 ? 4*k+1 : t48[k-48];
    endfunction

    // SCE318 incremental prefix counts: pre_reg[p] = popcount(bitmap[0 +: 16p]) mod 32.
    // A captured group adds only its new bits. Its window starts at page 3m-1
    // (group_fine bit 0), spans six pages, and can overlap only the previous
    // group's window (37 bits, kept in prev_hi) within the same terminal row.
    logic [4:0]  pre_reg [1:23];
    logic [4:0]  pre_wg [1:23];
    logic [36:0] prev_hi;
    logic [2:0]  prev_m;
    always_comb begin : prefix_delta
        logic [84:0] fresh;
        logic [4:0] chunk [0:5];
        logic [4:0] part [0:6];
        fresh=group_fine;
        if (!first_group && prev_m+3'd1==win_m) fresh[36:0]=group_fine[36:0] & ~prev_hi;
        for (int i=0;i<6;i++) chunk[i]=5'($countones(fresh[16*i+:16]));
        part[0]='0;
        for (int i=0;i<6;i++) part[i+1]=part[i]+chunk[i];
        for (int pg=1;pg<24;pg++) begin
            pre_wg[pg]=pre_reg[pg];
            if (capture_group) begin
                logic [4:0] add;
                add='0;
                for (int t=0;t<8;t++)
                    if (win_m==3'(t)) add=pg-(3*t-1)<=0 ? 5'd0 : pg-(3*t-1)>=6 ? part[6] : part[pg-(3*t-1)>=0 ? pg-(3*t-1) : 0];
                pre_wg[pg]=(first_group ? 5'd0 : pre_reg[pg])+add;
            end
        end
    end

    always_comb begin : table_data
        int max_disc;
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
                    work_todo[k]=work_width>=width_floor(k) && (mirror ?
                                 (k<int'(i_me)/4-2 || (k>=48 && k<=48+(5*(int'(i_me)/8-1)+4)/8)) :
                                 (!i_skip || (k>=(work_wide ? 32 : 26) && k<48) || k>=(work_wide ? 58 : 56)));
            end
            bitmap_with_group|=group_bits;
        end
    end

    // SCE318 (A): the table is written from registered state only; a capture's
    // keys are requested from the next cycle. Prefix counts come from pre_reg.
    always_comb begin : table_prefix
        logic [4:0] cnt;
        prefix_bits='0;
        for (int p=1;p<24;p++) begin
            cnt=(skip_table ? (table_wide ? 5'(120) : 5'(96)) : mirror ? 5'(i_mk) : 5'd0)+pre_reg[p];
            begin
                // Mirror: page E/8 also counts the epoch's right bits below 2E;
                // page E/8+1 equals the epoch's own field (m2), shared bytes keep it.
                if (mirror && (p==4 || p==7 || p==10) && p==int'(i_me)/8+1)
                    prefix_bits[5*(p-1)+:5]=i_mcount[10*int'(band)+5+:5];
                else
                    prefix_bits[5*(p-1)+:5]=cnt-5'(min_value(p*8,int'(table_width)))+5'd8+
                        (mirror && (p==3 || p==6 || p==9) && p==int'(i_me)/8 ? i_mcount[10*int'(band)+:5] : 5'd0);
            end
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
        logic [8:0] slot;
        // deadline = min(w-1, C[k]); deadline<=disclosed iff either term is,
        // and floor(min(w-1,C)/LANES) = min(floor((w-1)/LANES), floor(C/LANES)).
        width_due=int'(table_width)-1<=int'(disclosed);
        width_group=0;
        for (int t=1;t<=255/LANES;t++)
            if (int'(table_width)-1>=LANES*t) width_group=t;
        o_w_valid='0;
        o_w_addr='0;
        o_w_data='0;
        after_grants=work_todo;
        granted='0;
        // Within group g, C[k] rises along the bitmap keys (j<6) and along the
        // prefix keys (j>=6), so each run's first eligible key holds that run's
        // lowest score with the lowest k; the prefix run's champion takes the
        // group only with a strictly lower score min(width_group,C/LANES).
        for (int g=0;g<8;g++) begin
            logic va, vb;
            logic [2:0] ja, jb;
            logic [3:0] ca, cb;
            va=1'b0; vb=1'b0; ja='0; jb='0; ca='0; cb='0;
            for (int j=7;j>=0;j--) begin
                if (8*j+g<63 && !i_rst && !i_cancel && todo[8*j+g] &&
                    (width_due || key_cut(8*j+g)<=int'(disclosed))) begin
                    if (8*j+g<48) begin
                        va=1'b1; ja=3'(j); ca=4'(key_cut(8*j+g)/LANES);
                    end else begin
                        vb=1'b1; jb=3'(j); cb=4'(key_cut(8*j+g)/LANES);
                    end
                end
            end
            grp_valid[g]=va || vb;
            grp_j[g]=vb && (!va || (cb<ca && int'(cb)<width_group)) ? jb : ja;
            grp_data[g]='0;
            for (int j=0;j<8;j++)
                if (8*j+g<63 && grp_j[g]==3'(j))
                    grp_data[g]=8*j+g<48 ? bitmap[8*(8*j+g)+:8] : 8'(prefix_bits >> (8*(8*j+g-48)));
        end
        for (int r=0;r<8;r++) begin
            bank_g[r]=3'(r)+band;
            wsel=r<4 ? 8+r : 16+r;
            slot=9'(63*int'(band))+9'(bank_g[r])+9'(8*int'(grp_j[bank_g[r]]));
            if (grp_valid[bank_g[r]]) begin
                o_w_valid[wsel]=1'b1;
                o_w_addr[10*wsel+:10]={slot[8:3],r<4 ? 4'd15 : 4'd7};
                o_w_data[8*wsel+:8]=grp_data[bank_g[r]];
            end
        end
        // Inverse rotation: group g faces bank residue (g-band)&7.
        for (int g=0;g<8;g++) begin
            grp_r[g]=3'(g)-band;
            grp_grant[g]=grp_valid[g] && i_w_grant[grp_r[g]<4 ? 8+grp_r[g] : 16+grp_r[g]];
            for (int j=0;j<8;j++)
                if (8*j+g<63 && grp_grant[g] && grp_j[g]==3'(j)) granted[8*j+g]=1'b1;
        end
        after_grants=work_todo & ~granted;
        o_quiescent=!open && todo=='0;
        o_done_band=band;
        o_table_done=open && int'(disclosed)==int'(table_width)-1 && (todo & ~granted)=='0 && !i_cancel;
    end

    // Lanes rotated by win_f onto word positions, and the old-left pick
    // min(W-1,x+23)-x (an accepted group always has x<W).
    logic signed [5:0] rot_d [0:26];
    logic       rot_ok [0:26];
    logic [4:0] left_pick;
    always_comb begin : write_align
        for (int i=0;i<27;i++) begin
            rot_d[i]='0;
            rot_ok[i]=1'b0;
            for (int f=0;f<4;f++)
                if (win_f==2'(f) && i-f>=0 && i-f<LANES) begin
                    rot_d[i]=6'(d_next[i-f]);
                    rot_ok[i]=lane_ok[i-f];
                end
        end
        left_pick=5'(LANES-1);
        for (int l=0;l<LANES-1;l++) if (int'(i_width)-1==int'(i_s3_x)+l) left_pick=5'(l);
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || i_cancel) begin
            bitmap<='0;
            for (int pg=1;pg<24;pg++) pre_reg[pg]<='0;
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
                old_left<=8'(i_s3_x+8'(left_pick)+8'(win[left_pick]));
                // Entry 24w+j takes lane j-win_f of a group in word w, or (j<3)
                // lane j+24-win_f of a group in word w-1.
                for (int w=0;w<8;w++)
                    for (int j=0;j<24;j++)
                        if (24*w+j<188) begin
                            if (win_m==3'(w) && rot_ok[j])
                                hist_d[24*w+j]<=rot_d[j];
                            else if (j<3 && w>0 && win_m==3'(w-1) && rot_ok[24+j])
                                hist_d[24*w+j]<=rot_d[24+j];
                        end
            end
            if (capture_group) begin
                table_width<=8'(work_width);
                disclosed<=8'(work_disclosed);
                band<=work_band;
                skip_table<=work_skip;
                table_wide<=work_wide;
                bitmap<=bitmap_with_group;
                for (int pg=1;pg<24;pg++) pre_reg[pg]<=pre_wg[pg];
                prev_hi<=group_fine[48+:37];
                prev_m<=win_m;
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
    // SCE318 incremental prefix: each running count equals a direct popcount.
    always @(posedge i_clk)
        if (!i_rst && !i_cancel)
            for (int pg=1;pg<24;pg++)
                if (pre_wg[pg]!==5'($countones(bitmap_with_group & ((384'(1)<<(16*pg))-384'(1)))))
                    $fatal(1,"compact63 SCE318 prefix: page %0d count %0d",pg,pre_wg[pg]);
`endif
endmodule

// A query is created only by the pre-grant guard's accepted request. The
// query tracks each accepted physical M until its address-matched Q arrives.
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
    import sce255_compact63_layout::*;
    typedef enum logic [2:0] {IDLE, READ, DECODE, OUT, DRAIN} state_t;
    state_t state;
    logic [7:0] column, width;
    logic [2:0] band;
    logic [62:0] left_mask, flight_q, accepted, returned, flight_next;
    logic [7:0] bytes [0:62];
    logic [7:0] ancestor_dec;
    logic legal;
    int selected [0:23];
    logic start_query;
    logic [2:0] issue_band;
    logic [62:0] issue_mask;
    logic [7:0] decode_bytes [0:62];

    assign o_query_ready=(state==IDLE || (CHAIN && state==OUT && i_result_ready)) &&
                         !i_rst && !i_cancel;
    assign start_query=i_query_valid && o_query_ready;
    assign issue_band=CHAIN && start_query ? i_query_band : band;
    assign issue_mask=CHAIN && start_query ? query_bytes(int'(i_query_col),int'(i_width)) :
                      state==READ ? left_mask : 63'b0;
    assign o_quiescent=state==IDLE;
    assign o_response_band=band;
    assign o_result_valid=state==OUT && !i_rst && !i_cancel;

    always_comb begin : memory_commands
        int b, slot;
        o_m_valid='0;
        o_m_addr='0;
        for (int u=0;u<24;u++) selected[u]=-1;
        accepted='0;
        returned='0;
        for (int k=0;k<63;k++) begin
            slot=map_slot(int'(issue_band),k);
            b=map_bank(slot);
            if (!i_cancel && !i_rst && issue_mask[k] && selected[b]<0) begin
                selected[b]=k;
                o_m_valid[b]=1'b1;
                o_m_addr[10*b+:10]=map_addr(slot);
                accepted[k]=i_m_grant[b];
            end
            if (flight_q[k] && i_q_valid[b] && i_q_addr[10*b+:10]==map_addr(slot))
                returned[k]=1'b1;
        end
        flight_next=(flight_q|accepted)&~returned;
    end

    // A final registered Q can feed the rank decoder on its arrival cycle.
    for (genvar k=0;k<63;k++) begin : G_DECODE_BYTE
        assign decode_bytes[k]=CHAIN && returned[k] ?
            i_q_data[8*map_bank(map_slot(int'(band),k))+:8] : bytes[k];
    end

    always_comb begin : decode
        int start_page, end_page, page, rank, local_rank, field, idx, count, bit_id;
        int col, enc;
        logic [15:0] page_bits;
        col=int'(column);
        start_page=first_page(col);
        end_page=last_page(col,int'(width));
        page=0;
        rank=0;
        for (int p=0;p<24;p++) begin
            if (p>=start_page && p<=end_page) begin
                if (p==0) local_rank=col+1-int'(i_rank_base);
                else begin
                    field=5*(p-1);
                    idx=48+field/8;
                    enc=(int'(decode_bytes[idx]) | ((field%8>3 ? int'(decode_bytes[idx+1]) : 0)<<8));
                    local_rank=col+9-min_value(8*p,int'(width))-((enc>>(field%8))&31);
                end
                if (local_rank>0) begin
                    page=p;
                    rank=local_rank;
                end
            end
        end
        page_bits={decode_bytes[2*page+1],decode_bytes[2*page]};
        count=0;
        bit_id=0;
        legal=1'b0;
        for (int j=0;j<16;j++) begin
            if (page_bits[j]) begin
                count++;
                if (count==rank) begin
                    bit_id=j;
                    legal=1'b1;
                end
            end
        end
        ancestor_dec=8'(16*page+bit_id-col);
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
            for (int k=0;k<63;k++)
                if (returned[k] && !i_cancel && state==READ)
                    bytes[k]<=i_q_data[8*map_bank(map_slot(int'(band),k))+:8];
            if (i_cancel) begin
                left_mask<=0;
                state<=flight_next=='0 ? IDLE : DRAIN;
            end else if (start_query) begin
                band<=i_query_band;
                column<=i_query_col;
                width<=i_width;
                left_mask<=query_bytes(int'(i_query_col),int'(i_width))&~accepted;
                for (int k=0;k<63;k++) bytes[k]<=0;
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
