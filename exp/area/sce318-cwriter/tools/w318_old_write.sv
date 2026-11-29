// 77938b9 compact63 writer, package/module renamed (old_layout / old_compact63_write) for the SCE318 lockstep shadow.
package old_layout;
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
module old_compact63_write #(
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
    import old_layout::*;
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
