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
    input  logic [2:0]          i_s3_word,     // SCE318 B: (i_s3_x - mk')/24, from raw's column
    input  logic [2*LANES-1:0]  i_s3_dirs,
    input  logic                i_skip,
    input  logic [7:0]          i_left_seed,
    input  logic [7:0]          i_anchor_x,
    output wire  [7:0]          o_bottom_ancestor,  // SCE318 B: registered; current when o_bottom_valid
    output logic                o_bottom_valid,
    output logic [23:0]         o_w_valid,
    output logic [239:0]        o_w_addr,
    output logic [191:0]        o_w_data,
    input  logic [23:0]         i_w_grant,
    output logic                o_quiescent,
    output logic                o_busy_next,   // SCE321: the next edge blocks a terminal first group (busy after this edge)
    output logic                o_table_done,
    output logic [2:0]          o_done_band,
    output wire [8*LANES-1:0]   o_s3_tags,     // SCE318 B: tags of the group accepted two edges earlier
    output logic                o_s3_tags_valid,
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
    logic [7:0] old_left;             // sim reference only
    logic [5:0] old_d;                // pre-edge history value of the group's last column
    logic signed [8:0] f_ldl;         // left seed - x (first group)

    // SCE318 B: an accepted group's inputs are registered at fire (F); the group
    // reads and writes history in the next cycle (W). Its tags and live window
    // come one cycle later (S), from the W-stage registers.
    logic       f_v, f_term, f_first;
    logic [6:0] f_row;
    logic [7:0] f_x, f_width, f_left, f_mseed, f_me;
    logic [2*LANES-1:0] f_dirs;
    logic       f_skip, f_wide, f_mir, f_last;
    logic [4:0] f_mk;
    logic [1:0] f_mesel, f_f;
    logic [2:0] f_word;
    logic       in_term, in_first, fire;
    // Word positions i = lane + f (0..26) of the group's word 24*f_word: the W stage
    // works in position space, so neither the history read nor its write shifts by f.
    localparam int NP=LANES+3;
    logic [NP-1:0]   f_pok;           // position i holds a lane in the table: x+l < W (and < E in a mirror pass)
    logic [2*NP-1:0] f_pdir;          // that lane's direction
    logic [NP-1:0]   f_pl0;           // lane 0 (position f)
    logic [NP-1:0]   f_pms;           // the mirror seed lane x+l = E-1
    logic signed [8:0] f_mdel;        // mseed-(E-1)
    logic [NP-1:0] f_lph;             // one-hot old-left position min(W-1,x+23)-x+f
    logic [7:0] f_wh;                 // one-hot f_word
    logic       f_row1;               // f_row[3:0]==1
    logic [7:0] f_lbase;              // min(W-1, x+23)
    logic [7:0] anc_x_r;
    logic signed [5:0] anc_d;
    logic       anc_hist_ok;
    always_comb begin : fire_stage
        in_term=i_s3_row!=0 && i_s3_row[3:0]==0;
        in_first=int'(i_s3_x)==(i_skip ? (wide_boundary ? 120 : 96) : mirror ? int'(i_mk) : 0);
    end
    logic [7:0] tag_next [0:LANES-1];
    logic signed [8:0] d_next [0:LANES-1];    // tag_next-(x+lane)
    // S stage: the W-stage registers of the group accepted two edges earlier.
    logic       s_v, s_term, s_tv, s_first;
    logic [1:0] s_f, s_mesel;
    logic [2:0] s_m;
    logic signed [5:0] s_pd [0:LANES+2];
    logic [LANES+2:0]  s_pok;
    // lane l sits at position l+f: tag = 24*m + (l+f) + d; base, ok and d are rotated to lanes at W
    logic [7:0]        s_tb [0:LANES-1];
    logic signed [5:0] s_ld [0:LANES-1];
    logic [LANES-1:0]  s_lok;
    logic              s_le0, s_le1;      // live window: word m is e, or e-1
    for (genvar lane=0;lane<LANES;lane++) begin : G_TAG
        assign o_s3_tags[8*lane+:8]=s_lok[lane] ? s_tb[lane]+8'(s_ld[lane]) : 8'd0;
    end
    assign o_s3_tags_valid=s_v;
    logic [383:0] bitmap, bitmap_next;
    logic [114:0] prefix_bits;
    logic [62:0] todo, todo_next, granted, init_todo;
    logic [7:0] table_width, disclosed;
    logic [2:0] band;
    logic open, terminal_group, first_group, last_group, capture_group;
    logic skip_table, table_wide;

    // SCE318 (w6) capture pipeline. C0: an accepted group reads/writes history
    // and emits its tags; a terminal capture enters P1 (scatter -> bitmap),
    // P2 (prefix counts) and P3 (table load). The write ports are registered:
    // each cycle computes the next cycle's champions from the next-state table.
    typedef struct packed {
        logic       first;
        logic [7:0] disc, width;
        logic [2:0] band;
        logic       skip, wide, mir;
        logic [7:0] me;
        logic [4:0] mk;
    } meta_t;
    meta_t meta0, s_meta, p2_meta, p3_meta;
    logic  p2_v, pb_v, p3_v;
    meta_t pb_meta;
    logic  [2:0] pb_m;
    logic  [2:0] p2_m;
    logic  pipe_busy;
    assign pipe_busy=(f_v && f_term) || s_tv || p2_v || pb_v || p3_v;

    // SCE318 window: an accepted group starts at x = 24*win_m + win_f with
    // win_f = mirror ? i_mk : 0 (mk <= 3). Every per-lane history access of
    // the group falls in history[x .. x+24] = win[0..24]: an 8:1 word select
    // of 28 entries, then a 4:1 fine shift.
    logic [1:0] win_f;
    logic [2:0] win_m;
    logic signed [5:0] word_win [0:27];
    logic signed [5:0] win [0:24];
    logic       lane_ok [0:LANES-1];
    logic signed [5:0] d_pos [0:LANES+2];
    always_comb begin : window
        logic signed [8:0] dl;
        win_f=f_f;
        win_m=f_word;
        for (int j=0;j<28;j++) begin
            word_win[j]='0;
            for (int t=0;t<8;t++) if (f_wh[t] && 24*t+j<188) word_win[j]|=hist_d[24*t+j];
        end
        // a later group of the row starts at the previous group's last column + 1, so
        // old_left - x = old_d - 1 (assertion below)
        dl=f_first ? f_ldl : 9'(signed'(old_d))-9'sd1;
        for (int i=0;i<NP;i++) begin
            logic [1:0] dir;
            dir=f_pdir[2*i+:2];
            d_pos[i]='0;
            if (f_pok[i]) begin
                if (f_row1)
                    d_pos[i]=dir==1 ? -6'sd1 : dir==2 ? 6'sd1 : 6'sd0;
                else if (dir==1)
                    d_pos[i]=f_pl0[i] ? 6'(dl) : (i>0 ? word_win[i>0 ? i-1 : 0]-6'sd1 : 6'sd0);
                else if (dir==2)
                    d_pos[i]=f_pms[i] ? 6'(f_mdel) : word_win[i+1]+6'sd1;
                else
                    d_pos[i]=word_win[i];
            end
        end
`ifndef SYNTHESIS
        for (int i=0;i<25;i++) win[i]=word_win[i+int'(win_f)];
`endif
    end

    always_comb begin : group_inputs
        terminal_group=f_term;
        first_group=f_first;
        o_s3_ready=!i_rst && !i_cancel && !(in_term && in_first && (open || todo!='0 || pipe_busy));
        fire=i_s3_valid && o_s3_ready;
        capture_group=f_v && f_term;
`ifndef SYNTHESIS
        // SIM reference: the lane-space form of the W stage (checked against the S-stage tags).
        for (int lane=0;lane<LANES;lane++) begin
            int x;
            logic [1:0] direction;
            x=int'(f_x)+lane;
            direction=f_dirs[2*lane+:2];
            tag_next[lane]='0;
            d_next[lane]='0;
            lane_ok[lane]=f_pok[lane+int'(f_f)];
            if (lane_ok[lane]) begin
                logic is_abs;
                logic [7:0] abs_tag;
                is_abs=1'b0;
                abs_tag='0;
                if (f_row[3:0]==1)
                    d_next[lane]=direction==1 ? -9'sd1 : direction==2 ? 9'sd1 : 9'sd0;
                else if (direction==1) begin
                    if (lane==0) begin
                        is_abs=1'b1;
                        abs_tag=f_first ? f_left : old_left;
                    end else
                        d_next[lane]=9'(win[lane==0 ? 0 : lane-1])-9'sd1;
                end else if (direction==2) begin
                    if (f_mir && x==int'(f_me)-1) begin
                        is_abs=1'b1;
                        abs_tag=f_mseed;
                    end else
                        d_next[lane]=9'(win[lane+1])+9'sd1;
                end else
                    d_next[lane]=9'(win[lane]);
                if (is_abs) d_next[lane]=9'(abs_tag)-9'(x);
                tag_next[lane]=is_abs ? abs_tag : 8'(x)+8'(d_next[lane]);
            end
        end
`endif
        meta0.first=f_first;
        meta0.disc=8'(f_last ? int'(f_width)-1 : min_value(int'(f_width)-1,int'(f_x)+LANES-1));
        meta0.width=f_width;
        meta0.band=f_row[6:4]-3'd1;
        meta0.skip=f_skip;
        meta0.wide=f_wide;
        meta0.mir=f_mir;
        meta0.me=f_me;
        meta0.mk=f_mk;
    end

    localparam int TAG_LO=-16, TAG_HI=16;
    localparam int GW=2*(LANES-1)+TAG_HI-TAG_LO+1;

    // SCE318 live window o_live32 = map bits [2E-16, 2E+16), read when the group
    // at column E (word e=E/24) fires. Only words e-1 and e reach it, so the
    // capture cycle keeps their 32-bit contribution in live_reg (a table's
    // groups share one E).

    // C0 scatter (placed into the map at P1): lane l of a group at x sets bit x+l+tag = 2x+2l+d,
    // d=tag-(x+l) in [TAG_LO,TAG_HI]. The OR of the lanes is a window that lands
    // at 2x+TAG_LO = 48*m + 2*f + TAG_LO.
    logic [GW+5:0] group_fine;
    logic [383:0]  group_bits;
    logic [31:0]   live_reg, live_now;
    logic [2:0]    e_live;
    always_comb begin : scatter
        logic [8:0] d;
        // position i of word m sets map bit 2*(24m+i)+d: group_fine bit 2i+d-TAG_LO
        group_fine='0;
        for (int i=0;i<NP;i++) begin
            logic [TAG_HI-TAG_LO:0] hot;
            d=9'(s_pd[i])-9'(TAG_LO);
            hot=s_pok[i] && d<=9'(TAG_HI-TAG_LO) ? (TAG_HI-TAG_LO+1)'(1)<<d[5:0] : '0;
            group_fine[2*i+:TAG_HI-TAG_LO+1]|=hot;
        end
        // live window bits of this group (group_fine bit 0 = map bit 48m-16): word e from bit 0, word e-1 from bit 48
        live_now=s_le0 ? group_fine[0+:32] : s_le1 ? group_fine[48+:32] : 32'd0;
        group_bits='0;
        for (int b=0;b<384;b++)
            for (int t=0;t<8;t++)
                if (b-48*t-TAG_LO>=0 && b-48*t-TAG_LO<GW+6 && s_m==3'(t)) group_bits[b]=group_fine[b-48*t-TAG_LO];
        bitmap_next=(s_meta.first ? '0 : bitmap) | group_bits;
    end
    // A table's terminal groups share one E; live_reg keeps their words e-1, e
    // (not cleared by a cancel: a group accepted before it still reports).
    assign o_live32=(s_first ? 32'd0 : live_reg) | live_now;

    // in_width(k,w) is monotone in w: it holds iff w >= width_floor(k).
    function automatic int width_floor(input int k);
        int t48 [0:14];
        t48='{9,17,33,41,57,73,81,97,105,121,137,145,161,169,185};
        return k<48 ? 4*k+1 : t48[k-48];
    endfunction

    // Page p's prefix field is its count plus a per-table offset (counted from
    // the table's base column, minus min(8p,W), plus 8); a first group seeds it.
    function automatic logic [4:0] pfx_c0(input int p, input meta_t m);
        return (m.skip ? (m.wide ? 5'(120) : 5'(96)) : m.mir ? m.mk : 5'd0)-5'(min_value(p*8,int'(m.width)))+5'd8;
    endfunction

    // P2 incremental prefix counts: pre_reg[p] = pfx_c0(p) + popcount(bitmap[0 +: 16p]) mod 32.
    // A captured group adds only its new bits. Its window starts at page 3m-1
    // (group_fine bit 0), spans six pages, and can overlap only the previous
    // group's window (37 bits, kept in prev_hi) within the same terminal row.
    logic [84:0] p2_fine;
    logic [4:0]  pre_reg [1:23];
    logic [4:0]  pre_wg [1:23];
    logic [36:0] prev_hi;
    logic [2:0]  prev_m;
    // P2a: running chunk sums of the fresh bits (registered in pb_part); PB: select + add.
    // P2a registers chunks 0, 2, 4 and the pair sums; PB adds at most three of them.
    logic [4:0] p2_chunk [0:5];
    logic [4:0] pb_c [0:2];            // chunks 0, 2, 4
    logic [4:0] pb_q [0:2];            // chunk pairs 0+1, 2+3, 4+5
    always_comb
        for (int i=0;i<6;i++) p2_chunk[i]=5'($countones(p2_fine[16*i+:16]));   // masked at S
    // page pg counts chunks i < k = pg-(3m-1): pair h whole if 2h+2 <= k, its first chunk if k == 2h+1
    always_comb begin : prefix_delta
        for (int pg=1;pg<24;pg++) begin
            logic [4:0] o [0:2];
            for (int h=0;h<3;h++) begin
                o[h]='0;
                for (int t=0;t<8;t++)
                    if (pb_m==3'(t)) begin
                        if (pg-(3*t-1)>=2*h+2) o[h]=pb_q[h];
                        else if (pg-(3*t-1)==2*h+1) o[h]=pb_c[h];
                    end
            end
            pre_wg[pg]=(pb_meta.first ? pfx_c0(pg,pb_meta) : pre_reg[pg])+o[0]+o[1]+o[2];
        end
    end

    function automatic int key_cut(input int k);
        int cutoff;
        cutoff = k<48 ? 8*(k+1) : 16*(min_value(22,(8*(k-48)+7)/5)+1);
        return (cutoff+16)/2;
    endfunction

    // P2 -> P3 precomputes from a capture's width/disclosure (one width per table):
    // key k is due iff min(W-1, C[k]) <= disclosed; a prefix key k>=48 can beat
    // a bitmap key only if floor(C[k]/LANES) < floor((W-1)/LANES).
    function automatic logic [62:0] due_of(input meta_t m);
        logic [62:0] d;
        for (int k=0;k<63;k++) d[k]=int'(m.width)-1<=int'(m.disc) || key_cut(k)<=int'(m.disc);
        return d;
    endfunction
    function automatic logic [14:0] wgl_of(input meta_t m);
        logic [14:0] l;
        int wg;
        wg=0;
        for (int t=1;t<=255/LANES;t++) if (int'(m.width)-1>=LANES*t) wg=t;
        for (int k=48;k<63;k++) l[k-48]=key_cut(k)/LANES<wg;
        return l;
    endfunction
    logic [62:0] p3_due, due_r, due_n;
    logic [14:0] p3_wgl, wgl_r, wgl_n;

    // P3 table load: a first group's initial key set (registered from PB).
    function automatic logic [62:0] init_of(input meta_t m);
        logic [62:0] t;
        for (int k=0;k<63;k++)
            t[k]=int'(m.width)>=width_floor(k) && (m.mir ?
                 (k<int'(m.me)/4-2 || (k>=48 && k<=48+(5*(int'(m.me)/8-1)+4)/8)) :
                 (!m.skip || (k>=(m.wide ? 32 : 26) && k<48) || k>=(m.wide ? 58 : 56)));
        return t;
    endfunction

    // SCE318: slot 63*band+k sits in bank residue r=(k-band)&7, so each key
    // group g=k%8 owns one bank per band. Each group picks its own champion
    // with the original (floor(deadline/LANES), k) priority, then the band
    // rotates the eight champions onto banks 8..11/20..23.

    // registered champions (this cycle's requests) and the next cycle's
    logic       grp_v_r [0:7];
    logic [2:0] grp_j_r [0:7];
    logic       grp_v_n [0:7];
    logic [2:0] grp_j_n [0:7];
    logic [7:0] grp_d_n [0:7];
    // Per key group registered request (word address, byte); zero when the group has no champion.
    // The band rotation onto banks follows the registers (band is registered with them).
    logic [5:0] grp_a_n [0:7];
    logic [5:0] grp_a_r [0:7];
    logic [7:0] grp_d_r [0:7];
    logic [23:0]  w_valid_r;
    logic [239:0] w_addr_r;
    logic [191:0] w_data_r;
    logic [7:0] width_n, disc_n;
    logic [2:0] band_n;
    logic       skip_n, wide_n, open_n, load, load_first;
    assign o_w_valid=w_valid_r & {24{!i_rst && !i_cancel}};
    assign o_w_addr=w_addr_r;
    assign o_w_data=w_data_r;

    // one-hot champion of key group g among eligible keys el (slot 8j+g)
    function automatic logic [7:0] champ(input logic [7:0] el, input int g, input logic [14:0] wgl);
        logic va, vb, bwin;
        logic [7:0] fa, fb;
        fa='0; fb='0; va=1'b0; vb=1'b0;
        for (int j=0;j<8;j++)
            if (8*j+g<63 && el[j]) begin
                if (8*j+g<48) begin if (!va) fa[j]=1'b1; va=1'b1; end
                else begin if (!vb) fb[j]=1'b1; vb=1'b1; end
            end
        bwin=1'b0;
        for (int ja=0;ja<8;ja++)
            for (int jb=0;jb<8;jb++)
                if (8*ja+g<48 && 8*jb+g>=48 && 8*jb+g<63 && key_cut(8*jb+g)/LANES<key_cut(8*ja+g)/LANES)
                    if (fa[ja] && fb[jb] && wgl[8*jb+g-48]) bwin=1'b1;
        return (vb && (!va || bwin)) ? fb : fa;
    endfunction
    always_comb begin : write_next
        logic [2:0] r_g;
        int wsel;
        logic [7:0] grp_sel_n [0:7];
        // grants of this cycle's requests (group g faces bank residue (g-band)&7)
        granted='0;
        for (int g=0;g<8;g++) begin
            r_g=3'(g)-band;
            for (int j=0;j<8;j++)
                if (8*j+g<63 && grp_v_r[g] && grp_j_r[g]==3'(j) && i_w_grant[r_g<4 ? 8+r_g : 16+r_g]) granted[8*j+g]=1'b1;
        end
        o_table_done=open && int'(disclosed)==int'(table_width)-1 && (todo & ~granted)=='0 && !i_cancel;
        o_done_band=band;
        o_quiescent=!open && todo=='0 && !pipe_busy;

        load=p3_v;
        load_first=p3_v && p3_meta.first;
        todo_next=(load_first ? init_todo : todo) & ~granted;
        width_n=load_first ? p3_meta.width : table_width;
        band_n=load_first ? p3_meta.band : band;
        skip_n=load_first ? p3_meta.skip : skip_table;
        wide_n=load_first ? p3_meta.wide : table_wide;
        disc_n=load ? p3_meta.disc : disclosed;
        open_n=(load_first || open) && !o_table_done;
        due_n=load ? p3_due : due_r;
        wgl_n=load_first ? p3_wgl : wgl_r;
        // Prefix fields of the next cycle's table (pages final once disclosed).
        for (int p=1;p<24;p++) begin
            // Mirror: page E/8 also counts the epoch's right bits below 2E;
            // page E/8+1 equals the epoch's own field (m2), shared bytes keep it.
            if (mirror && (p==4 || p==7 || p==10) && p==int'(i_me)/8+1)
                prefix_bits[5*(p-1)+:5]=i_mcount[10*int'(band_n)+5+:5];
            else
                prefix_bits[5*(p-1)+:5]=pre_reg[p]+
                    (mirror && (p==3 || p==6 || p==9) && p==int'(i_me)/8 ? i_mcount[10*int'(band_n)+:5] : 5'd0);
        end
        // Within group g, C[k] rises along the bitmap keys (j<6) and along the
        // prefix keys (j>=6), so each run's first eligible key holds that run's
        // lowest score with the lowest k; the prefix run's champion takes the
        // group only with a strictly lower score min(width_group,C/LANES).
        // The grant arrives late: each group's champion, byte and word are built both
        // with its current request granted (key removed) and not, and the grant picks.
        for (int g=0;g<8;g++) begin
            logic [7:0] el_ng, cur, sel [0:1];
            logic [7:0] d [0:1];
            logic [5:0] a [0:1];
            logic       gg;
            r_g=3'(g)-band;
            gg=grp_v_r[g] && i_w_grant[r_g<4 ? 8+r_g : 16+r_g];
            el_ng='0; cur='0;
            for (int j=0;j<8;j++) if (8*j+g<63) begin
                el_ng[j]=(load_first ? init_todo[8*j+g] : todo[8*j+g]) && due_n[8*j+g];
                cur[j]=grp_v_r[g] && grp_j_r[g]==3'(j);
            end
            sel[0]=champ(el_ng, g, wgl_n);
            sel[1]=champ(el_ng & ~cur, g, wgl_n);
            for (int v=0;v<2;v++) begin
                d[v]='0; a[v]='0;
                for (int j=0;j<8;j++)
                    if (8*j+g<63 && sel[v][j]) begin
                        // Eligible keys' bytes are final, so the current bitmap/pre_reg hold them.
                        d[v]|=8*j+g<48 ? bitmap[8*(8*j+g)+:8] : 8'(prefix_bits >> (8*(8*j+g-48)));
                        a[v]|=6'((63*int'(band_n)+g+8*j)>>3);
                    end
            end
            grp_sel_n[g]=gg ? sel[1] : sel[0];
            grp_v_n[g]=grp_sel_n[g]!='0;
            grp_d_n[g]=gg ? d[1] : d[0];
            grp_a_n[g]=gg ? a[1] : a[0];
            grp_j_n[g]='0;
            for (int j=0;j<8;j++) if (grp_sel_n[g][j]) grp_j_n[g]=3'(j);
        end
        // pipe_busy after this edge: F <- fire&&terminal, S <- F, P2 <- S, PB <- P2, P3 <- PB.
        o_busy_next=!i_rst && !i_cancel && (open_n || todo_next!='0 || (fire && in_term) || (f_v && f_term) || s_tv || p2_v || pb_v);
    end
    always_comb begin : write_ports
        w_valid_r='0;
        w_addr_r='0;
        w_data_r='0;
        for (int r=0;r<8;r++) begin
            logic [2:0] bg;
            int wsel;
            bg=3'(r)+band;
            wsel=r<4 ? 8+r : 16+r;
            w_addr_r[10*wsel+:4]=r<4 ? 4'd15 : 4'd7;
            w_addr_r[10*wsel+4+:6]=grp_a_r[bg];
            w_valid_r[wsel]=grp_v_r[bg];
            w_data_r[8*wsel+:8]=grp_d_r[bg];
        end
    end

    // Lanes rotated by win_f onto word positions, and the old-left pick
    // min(W-1,x+23)-x (an accepted group always has x<W).
    // F and history: not cleared by a cancel (a group accepted before it completes as today).
    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            f_v<=1'b0;
            s_v<=1'b0;
        end else begin
            f_v<=fire;
            s_v<=f_v;
        end
        if (fire) begin
            f_term<=in_term;
            f_first<=in_first;
            f_row<=i_s3_row;
            f_x<=i_s3_x;
            f_width<=i_width;
            f_dirs<=i_s3_dirs;
            f_left<=i_left_seed;
            f_mseed<=i_mseed;
            f_me<=i_me;
            f_skip<=i_skip;
            f_wide<=wide_boundary;
            f_mir<=mirror;
            f_last<=s3_last;
            f_mk<=i_mk[4:0];
            f_mesel<=i_mesel;
            f_f<=mirror ? i_mk[1:0] : 2'd0;
            f_word<=i_s3_word;
            begin
                logic [1:0] f;
                logic [7:0] dw;
                logic signed [8:0] dm;
                f=mirror ? i_mk[1:0] : 2'd0;
                // lane l: x+l < W iff l <= dw;  x+l < E iff l <= dm;  x+l == E-1 iff l == dm
                dw=i_width-8'd1-i_s3_x;
                dm=9'(i_me)-9'sd1-9'(i_s3_x);
                for (int i=0;i<NP;i++) begin
                    f_pok[i]<=1'b0; f_pdir[2*i+:2]<=2'd0; f_pl0[i]<=1'b0; f_pms[i]<=1'b0;
                    for (int ff=0;ff<4;ff++)
                        if (f==2'(ff) && i-ff>=0 && i-ff<LANES) begin
                            f_pok[i]<=8'(i-ff)<=dw && (!mirror || 9'sd0+9'(i-ff)<=dm);
                            f_pdir[2*i+:2]<=i_s3_dirs[2*(i-ff)+:2];
                            f_pl0[i]<=i==ff;
                            f_pms[i]<=mirror && 9'(i-ff)==dm;
                        end
                end
                f_mdel<=9'(i_mseed)-9'(i_me)+9'sd1;
                f_ldl<=9'(i_left_seed)-9'(i_s3_x);
                // old-left pick min(W-1,x+23)-x (an accepted group has x<W)
                for (int i=0;i<NP;i++) begin
                    f_lph[i]<=1'b0;
                    for (int ff=0;ff<4;ff++)
                        if (f==2'(ff) && i-ff>=0 && i-ff<LANES)
                            f_lph[i]<=i-ff<LANES-1 ? dw==8'(i-ff) : dw>=8'(LANES-1);
                end
                for (int w=0;w<8;w++) f_wh[w]<=i_s3_word==3'(w);
                f_row1<=i_s3_row[3:0]==4'd1;
                f_lbase<=dw>=8'(LANES-1) ? i_s3_x+8'(LANES-1) : i_width-8'd1;
            end
        end
        if (f_v && f_row!=0) begin
            // old left: the pre-edge tag of the group's last column
            begin
                logic [5:0] ol;
                ol='0;
                for (int i=0;i<NP;i++) if (f_lph[i]) ol|=word_win[i];
                old_d<=ol;
`ifndef SYNTHESIS
                old_left<=8'(f_lbase+8'(signed'(ol)));
`endif
            end
            // Entry 24w+i takes position i of a group in word w (i<27).
            for (int w=0;w<8;w++)
                for (int i=0;i<NP;i++)
                    if (24*w+i<188 && f_wh[w] && f_pok[i])
                        hist_d[24*w+i]<=d_pos[i];
        end
        // W -> S (tags, live window): every accepted group
        if (f_v) begin
            s_term<=f_term;
            s_first<=f_first;
            s_f<=f_f;
            s_m<=f_word;
            s_mesel<=f_mesel;
            s_meta<=meta0;
            for (int i=0;i<NP;i++) begin
                s_pd[i]<=d_pos[i];
                s_pok[i]<=f_pok[i];
            end
            for (int lane=0;lane<LANES;lane++) begin
                s_tb[lane]<=8'(24*int'(f_word)+lane+int'(f_f));
                s_lok[lane]<=1'b0; s_ld[lane]<='0;
                for (int ff=0;ff<4;ff++)
                    if (f_f==2'(ff)) begin s_lok[lane]<=f_pok[lane+ff]; s_ld[lane]<=d_pos[lane+ff]; end
            end
            begin
                logic [2:0] el;
                el=f_mesel==2'd0 ? 3'd1 : f_mesel==2'd1 ? 3'd2 : 3'd3;
                s_le0<=f_word==el;
                s_le1<=f_word==el-3'd1;
            end
        end
        if (s_v && s_term) live_reg<=o_live32;
        // Bottom ancestor: a registered history read. It is current when the anchor
        // has not changed and no history write landed at the edge that registered it.
        anc_d<=hist_d[i_anchor_x];
        anc_x_r<=i_anchor_x;
        // stale only if this edge's history write covers the anchor column (lanes x..x+23)
        anc_hist_ok<=!(f_v && f_row!=0 && i_anchor_x>=f_x && int'(i_anchor_x)<int'(f_x)+LANES);
    end
    assign o_bottom_valid=anc_hist_ok && anc_x_r==i_anchor_x;
    assign o_bottom_ancestor=8'(anc_x_r+8'(anc_d));

    always_ff @(posedge i_clk) begin
        if (i_rst || i_cancel) begin
            bitmap<='0;
            for (int pg=1;pg<24;pg++) pre_reg[pg]<='0;
            todo<='0;
            due_r<='0;
            open<=1'b0;
            band<=0;
            table_width<=0;
            disclosed<=0;
            skip_table<=1'b0;
            table_wide<=1'b0;
            s_tv<=1'b0;
            p2_v<=1'b0;
            pb_v<=1'b0;
            p3_v<=1'b0;
            for (int g=0;g<8;g++) grp_v_r[g]<=1'b0;
        end else begin
            // W -> S (table pipeline): terminal captures
            s_tv<=capture_group;
            // S -> P2
            p2_v<=s_tv;
            if (s_tv) begin
                p2_meta<=s_meta;
                p2_m<=s_m;
                p2_fine<=group_fine & ~(85'(!s_meta.first && prev_m+3'd1==s_m ? prev_hi : 37'd0));
                prev_hi<=group_fine[48+:37];
                prev_m<=s_m;
                bitmap<=bitmap_next;
            end
            // P2 -> PB
            pb_v<=p2_v;
            if (p2_v) begin
                pb_meta<=p2_meta;
                pb_m<=p2_m;
                for (int h=0;h<3;h++) begin pb_c[h]<=p2_chunk[2*h]; pb_q[h]<=p2_chunk[2*h]+p2_chunk[2*h+1]; end
            end
            // PB -> P3
            p3_v<=pb_v;
            if (pb_v) begin
                p3_meta<=pb_meta;
                p3_due<=due_of(pb_meta);
                init_todo<=init_of(pb_meta);
                p3_wgl<=wgl_of(pb_meta);
                for (int pg=1;pg<24;pg++) pre_reg[pg]<=pre_wg[pg];
            end
            // P3: table state and the next cycle's requests
            todo<=todo_next;
            table_width<=width_n;
            band<=band_n;
            skip_table<=skip_n;
            table_wide<=wide_n;
            disclosed<=disc_n;
            due_r<=due_n;
            wgl_r<=wgl_n;
            open<=open_n;
            for (int g=0;g<8;g++) grp_v_r[g]<=grp_v_n[g];
        end
    end
    // request payloads need no reset (qualified by w_valid_r / grp_v_r)
    always_ff @(posedge i_clk) begin
        for (int g=0;g<8;g++) grp_j_r[g]<=grp_j_n[g];
        for (int g=0;g<8;g++) begin grp_a_r[g]<=grp_a_n[g]; grp_d_r[g]<=grp_d_n[g]; end
    end

`ifndef SYNTHESIS
    // SCE318: a non-first group's left neighbour column is the previous group's last column x-1
    // (71-run probe: 237,359 uses, 0 misses), so dl = old_d - 1.
    logic [7:0] sce318_olb;
    always @(posedge i_clk) if (f_v && f_row!=0) sce318_olb<=f_lbase;
    always @(posedge i_clk)
        if (f_v && f_row!=0 && !f_first && f_pok[f_f] && f_row[3:0]!=1 && f_pdir[2*f_f+:2]==2'd1 && sce318_olb!==f_x-8'd1)
            $fatal(1,"compact63 SCE318 old_d: previous last column %0d, x %0d",sce318_olb,f_x);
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
            if (24*int'(i_s3_word)!=int'(i_s3_x)-(mirror ? int'(i_mk) : 0))
                $fatal(1,"compact63 SCE318 B: i_s3_word=%0d for x=%0d mk=%0d",i_s3_word,i_s3_x,i_mk);
        end
    end
    // W stage: each live lane's tag within +-16 of its column (checked on every group, cancel or not).
    always @(posedge i_clk)
        if (!i_rst && f_v)
            for (int lane=0;lane<LANES;lane++)
                if (lane_ok[lane] && (int'(tag_next[lane])-(int'(f_x)+lane)<TAG_LO ||
                                      int'(tag_next[lane])-(int'(f_x)+lane)>TAG_HI ||
                                      int'(f_x)+lane+int'(tag_next[lane])>383))
                    $fatal(1,"compact63 SCE318 window: x=%0d lane=%0d tag=%0d",f_x,lane,tag_next[lane]);
    // B: the S-stage tag rebuild x+lane+d equals the W-stage tag.
    logic [8*LANES-1:0] sce318_wtags;
    always @(posedge i_clk) begin
        if (f_v) for (int lane=0;lane<LANES;lane++) sce318_wtags[8*lane+:8]<=tag_next[lane];
        if (!i_rst && s_v && o_s3_tags!==sce318_wtags)
            $fatal(1,"compact63 SCE318 B: S-stage tags differ from W-stage tags");
    end
    // SCE318 incremental prefix: at P2 the bitmap holds exactly the groups up to
    // P2's, so each running count equals a direct popcount.
    meta_t sce318_tm;
    logic [383:0] sce318_bm;            // bitmap as of P2 (groups up to P2's), carried to PB
    always @(posedge i_clk) if (p2_v) sce318_bm<=bitmap;
    always @(posedge i_clk)
        if (!i_rst && !i_cancel && pb_v) begin
            meta_t m;
            m=pb_meta.first ? pb_meta : sce318_tm;
            if (pb_meta.first) sce318_tm<=pb_meta;
            else if (pb_meta.width!==sce318_tm.width || pb_meta.mir!==sce318_tm.mir ||
                     (pb_meta.mir && pb_meta.mk!==sce318_tm.mk))
                $fatal(1,"compact63 SCE318: width/mirror/mk changed within a table");
            for (int pg=1;pg<24;pg++)
                if (pre_wg[pg]-pfx_c0(pg,m)!==5'($countones(sce318_bm & ((384'(1)<<(16*pg))-384'(1)))))
                    $fatal(1,"compact63 SCE318 prefix: page %0d count %0d",pg,pre_wg[pg]);
        end
    // SCE318 live window: a table's captures share one epoch E (live_reg keeps words e-1, e).
    logic [1:0] sce318_mesel;
    always @(posedge i_clk)
        if (!i_rst && capture_group) begin
            if (!first_group && f_mir && f_mesel!==sce318_mesel)
                $fatal(1,"compact63 SCE318 live window: mesel %0d changed within a table (was %0d)",f_mesel,sce318_mesel);
            sce318_mesel<=f_mesel;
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
    assign start_mask=query_mask(i_query_col,i_width);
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

    function automatic logic [9:0] word_addr(input logic [2:0] bnd, bm1, j, input logic brw, input int r);
        logic [5:0] up;
        up=!brw ? {bnd,j} : (j==3'd0 ? {bm1,3'd7} : {bnd,3'(j-3'd1)});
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
        assign o_m_addr[10*lane_bank(r)+:10]=req_v[r] ? word_addr(band,d_band_m1,req_j[r],d_borrow[r],r) : 10'd0;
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
    logic [9:0] slot_word [0:8];
    logic [8:0] slot_ok;
    logic [3:0] d_sh;
    logic d_p0;
    logic [5:0] a_last, a_p [0:2];
    logic [7:0] a_lim [0:2];
    logic [2:0] d_act;
    logic signed [10:0] d_e [0:2];
    logic signed [10:0] d_lr0;
    logic [7:0] d_base [0:2];
    logic [7:0] rank_base_q;
    always_ff @(posedge i_clk) begin : derive
        logic [4:0] first;
        logic [5:0] p, k, fw;
        logic [6:0] f0;
        logic [2:0] c;
        first=first_q;
        f0=7'(5*(first-5'd1));
        fw=first==5'd0 ? 6'd0 : 6'(f0>>3);
        d_sh<=first==5'd0 ? 4'd0 : 4'(f0[2:0])+4'd5;
        d_p0<=first==5'd0;
        d_lr0<=11'(column)+11'sd1-11'(rank_base_q);
        a_last<=last_of(column,width);
        for (int t=0;t<3;t++) begin
            p=6'(first)+6'(t);
            a_p[t]<=p;
            a_lim[t]<=8'({p,3'b0})<width ? 8'({p,3'b0}) : width;
            d_act[t]<=a_p[t]<=a_last && a_p[t]<6'd24;
            d_e[t]<=11'(column)+11'sd9-11'(a_lim[t]);
            d_base[t]<={a_p[t][3:0],4'b0}-column;
        end
        for (int i=0;i<9;i++) begin
            k=i<6 ? 6'({first,1'b0})+6'(i) : 6'd48+fw+6'(i-6);
            c=k[2:0];
            slot_r[i]<=c-band;
            slot_j[i]<=k[5:3];
            slot_word[i]<={6'({band,k[5:3]})-6'(c<band), (c-band)<3'd4 ? 4'hf : 4'h7};
            slot_ok[i]<=i<6 ? k<6'd48 : k<6'd63;
        end
    end

    logic [8:0] slot_ret;
    logic [7:0] slot_qd [0:8];
    logic [7:0] kept [0:8];
    logic [3:0] lo_cnt [0:2];           // popcount of page t's low byte
    always_comb begin : capture
        logic fl;
        for (int i=0;i<9;i++) begin
            fl=flight_b[slot_r[i]][slot_j[i]];
            slot_qd[i]=bank_qd[slot_r[i]];
            slot_ret[i]=slot_ok[i] && fl && bank_qv[slot_r[i]] && bank_qa[slot_r[i]]==slot_word[i];
        end
    end

    // S1: field, rank (rank_hi = rank - low-byte count), positivity, and
    // in-byte prefix counts of each page.
    logic [2:0] s1_pos, s1_rok;
    logic [4:0] s1_rlo [0:2];
    logic [4:0] s1_rhi [0:2];
    logic [3:0] s1_pre [0:2][0:15];
    always_ff @(posedge i_clk) begin : stage1
        logic [28:0] fbits;
        logic signed [10:0] lr, eb, eh;
        logic [3:0] n;
        fbits={kept[8],kept[7],kept[6],5'b0}>>d_sh;
        for (int t=0;t<3;t++) begin
            eb=t==0 && d_p0 ? d_lr0 : d_e[t];
            eh=eb-11'(lo_cnt[t]);
            lr=t==0 && d_p0 ? d_lr0 : d_e[t]-11'(fbits[5*t+:5]);
            s1_pos[t]<=d_act[t] && lr>11'sd0;
            s1_rok[t]<=lr>11'sd0 && lr<=11'sd16;
            s1_rlo[t]<=lr[4:0];
            s1_rhi[t]<=t==0 && d_p0 ? 5'(eh) : 5'(eh-11'(fbits[5*t+:5]));
            for (int h=0;h<2;h++) begin
                n=4'd0;
                for (int j=0;j<8;j++) begin
                    n=n+4'(kept[2*t+h][j]);
                    s1_pre[t][8*h+j]<=n;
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
                hit[j]=s1_rok[t] && bits[j] && {1'b0,s1_pre[t][j]}==(j<8 ? s1_rlo[t] : s1_rhi[t]);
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
            for (int i=0;i<9;i++)
                if (slot_ret[i] && !i_cancel && state==READ) kept[i]<=slot_qd[i];
            for (int t=0;t<3;t++)
                if (slot_ret[2*t] && !i_cancel && state==READ) lo_cnt[t]<=4'($countones(slot_qd[2*t]));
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
                d_band_m1<=i_query_band-3'd1;
                for (int r=0;r<8;r++) begin
                    d_borrow[r]<=3'(r)+i_query_band<i_query_band;
                    left_b[r]<=lane_bits(start_mask,i_query_band,r);
                end
                rd_age<=0;
                for (int i=0;i<9;i++) kept[i]<=0;
                for (int t=0;t<3;t++) lo_cnt[t]<=0;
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
