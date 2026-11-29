// Replay a diamond row per accepted burst. Keep the previous pixel window
// for the upper taps and the previous cost row for the ACS recurrence.
module sce255_cap128_cone #(
    parameter int CONTEXTS=2
) (
    input  logic          i_clk, i_rst, i_cancel, i_begin,
    input  logic [7:0]    i_width,
    input  logic [2:0]    i_pending,
    input  logic [4095:0] i_cuts,
    input  logic [7:0]    i_band_valid,
    input  logic [71:0]   i_anchors,
    output logic [23:0]   o_r_valid,
    output logic [239:0]  o_r_addr,
    input  logic [23:0]   i_r_ready, i_r_grant,
    input  logic [23:0]   i_q_valid,
    input  logic [239:0]  i_q_addr,
    input  logic [191:0]  i_q_data,
    output logic [7:0]    o_row_valid,
    input  logic [7:0]    i_row_ready,  // G4 accepts each ordered row on arrival.
    output logic [39:0]   o_row_depth,
    output logic [271:0]  o_row_dirs,
    output logic [6:0]    o_reserved,
    output logic [4:0]    o_cells,
    output logic          o_done
);
    import sce255_g4_geometry::*;
    import sce280_wb_layout::*;
    localparam int CELLS=17, PIXELS=CELLS+2;
    typedef struct packed {
        logic       valid, extra, last;
        logic [4:0] depth;
    } beat_t;
    typedef struct packed {
        logic       valid;
        logic [4:0] bank;
        logic [2:0] word_addr;
    } pixel_t;

    logic [7:0] width, pending, finished;
    logic [7:0] unassigned, retiring;
    logic [CONTEXTS-1:0] active, extra;
    logic [2:0] band [0:CONTEXTS-1];
    logic [4:0] issue_depth [0:CONTEXTS-1];
    beat_t issued [0:CONTEXTS-1], pipe [0:CONTEXTS-1][0:2];
    logic [7:0] previous_pixels [0:CONTEXTS-1][0:PIXELS-1];
    logic [7:0] partial_pixels [0:CONTEXTS-1][0:PIXELS-1];
    logic [15:0] previous_cost [0:CONTEXTS-1][0:CELLS-1];
    logic [4:0] publish_depth [0:CONTEXTS-1];
    logic [33:0] publish_dirs [0:CONTEXTS-1];

    int assign_band [0:CONTEXTS-1];
    logic row_complete [0:CONTEXTS-1];
    logic [7:0] row_pixels [0:CONTEXTS-1][0:PIXELS-1];
    logic [7:0] left_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [7:0] right_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [7:0] upper_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [15:0] row_cost [0:CONTEXTS-1][0:CELLS-1];
    logic [33:0] row_dirs [0:CONTEXTS-1];
    logic [CELLS-1:0] cell_valid [0:CONTEXTS-1];
    logic [23:0] return_mask [0:CONTEXTS-1];
    logic [239:0] return_addr [0:CONTEXTS-1];
    int row_left [0:CONTEXTS-1];

    function automatic int min_int(input int a,b);
        return a<b ? a : b;
    endfunction

    function automatic int max_int(input int a,b);
        return a>b ? a : b;
    endfunction

    function automatic int abs_diff(input logic [7:0] a,b);
        return a>b ? int'(a)-int'(b) : int'(b)-int'(a);
    endfunction

    // Offset zero is the left halo. At the image edge only the two actual
    // wrap operands (-1 or width) may alias columns outside this interval.
    function automatic pixel_t pixel_at(
        input int k, a, delta, d, y, s, w,
        input logic [31:0] cuts
    );
        int x, lo, hi, next_lo, next_hi, px;
        pixel_t p;
        lo=a+lower(k,delta,d);
        hi=min_int(w-1,a+upper(k,delta,d));
        next_lo=max_int(0,a+lower(k,delta,d+1));
        next_hi=min_int(w-1,a+upper(k,delta,d+1));
        x=lo-1+s;
        px=x==-1 ? w-1 : x==w ? 0 : x;
        p='0;
        if (x>=-1 && x<=w &&
            ((d!=0 && ((x-1>=max_int(0,lo) && x-1<=hi) ||
                       (x+1>=max_int(0,lo) && x+1<=hi))) ||
             (d<k && x>=next_lo && x<=next_hi))) begin
            // Only the committed cut prefix participates in inverse rank.
            px=stored_column(px,cuts,i_pending);
            p.valid=1;
            p.bank=5'((px+12*(y&1))%24);
            p.word_addr=3'(px/24);
        end
        return p;
    endfunction

    function automatic logic is_wrap(input int k, a, delta, d, s, w);
        int x;
        x=a+lower(k,delta,d)-1+s;
        return x==-1 || x==w;
    endfunction

    function automatic int prior(input int ctx, x, lo, hi, d);
        if (x<0 || x>=int'(width) || x<lo || x>hi) return 65535;
        if (d==1) return 0;
        return int'(previous_cost[ctx][x-lo]);
    endfunction

    always_comb begin : select_band
        unassigned=pending|i_band_valid;
        for (int c=0;c<CONTEXTS;c++) begin
            assign_band[c]=-1;
            if (!active[c] || retiring[band[c]]) begin
                for (int b=0;b<8;b++)
                    if (unassigned[b]) assign_band[c]=b;
                if (assign_band[c]>=0) unassigned[assign_band[c]]=0;
            end
        end
    end

    // Reserve an entire beat before presenting any of its banks. The only
    // intra-row collision can be a circular halo byte; issue it separately.
    always_comb begin : issue_reads
        int b, k, a, delta, d, y;
        pixel_t p, wrap_pixel;
        logic split, chosen_split_tail;
        logic [31:0] cuts;
        logic [23:0] mask;
        logic [239:0] addresses;
        o_r_valid='0;
        o_r_addr='0;
        chosen_split_tail=0;
        a=0;
        delta=0;
        y=0;
        p='0;
        wrap_pixel='0;
        split=0;
        cuts='0;
        mask='0;
        addresses='0;
        for (int c=0;c<CONTEXTS;c++) begin
            issued[c]='0;
            b=int'(band[c]);
            k=band_depth(b);
            d=int'(issue_depth[c]);
            if (!i_rst && !i_cancel && active[c] && d<=k) begin
                a=int'(i_anchors[8*b+:8]);
                delta=int'(i_anchors[8*(b+1)+:8])-a;
                y=16*b+d;
                cuts=i_cuts[32*y+:32];
                mask='0;
                addresses='0;
                wrap_pixel='0;
                for (int s=0;s<PIXELS;s++) begin
                    p=pixel_at(k,a,delta,d,y,s,int'(width),cuts);
                    if (p.valid) begin
                        if (is_wrap(k,a,delta,d,s,int'(width))) wrap_pixel=p;
                        else begin
                            mask[p.bank]=1;
                            addresses[10*p.bank+:10]={7'(y),p.word_addr};
                        end
                    end
                end
                split=wrap_pixel.valid && mask[wrap_pixel.bank];
                if (extra[c]) mask='0;
                if (wrap_pixel.valid && (!split || extra[c])) begin
                    mask[wrap_pixel.bank]=1;
                    addresses[10*wrap_pixel.bank+:10]={7'(y),wrap_pixel.word_addr};
                end
                // A split tail can unlock more ACS cells than its one bank
                // accounts for. Keep that beat alone to bound the cell peak.
                if ((mask & ~(i_r_ready & ~o_r_valid))==0 &&
                    !chosen_split_tail && (!extra[c] || o_r_valid==0)) begin
                    issued[c]='{valid:1'b1, extra:extra[c], last:!split || extra[c], depth:5'(d)};
                    chosen_split_tail=extra[c];
                    for (int j=0;j<24;j++)
                        if (mask[j]) o_r_addr[10*j+:10]=addresses[10*j+:10];
                    o_r_valid|=mask;
                end
            end
        end
    end

    always_comb begin : replay_rows
        int b, k, a, delta, d, y, x, old_lo, old_hi, best, trial;
        pixel_t p;
        logic wrap_slot;
        logic [31:0] cuts;
        o_cells=0;
        o_reserved=0;
        best=0;
        trial=0;
        for (int c=0;c<CONTEXTS;c++) begin
            b=int'(band[c]);
            k=band_depth(b);
            d=int'(pipe[c][2].depth);
            a=int'(i_anchors[8*b+:8]);
            delta=int'(i_anchors[8*(b+1)+:8])-a;
            y=16*b+d;
            cuts=i_cuts[32*y+:32];
            row_left[c]=a+lower(k,delta,d);
            old_lo=a+lower(k,delta,d-1);
            old_hi=a+upper(k,delta,d-1);
            row_complete[c]=pipe[c][2].valid && pipe[c][2].last;
            return_mask[c]='0;
            return_addr[c]='0;
            cell_valid[c]='0;
            row_dirs[c]='0;
            if (active[c]) o_reserved+=7'(2*PIXELS);
            for (int s=0;s<PIXELS;s++) begin
                p=pixel_at(k,a,delta,d,y,s,int'(width),cuts);
                wrap_slot=is_wrap(k,a,delta,d,s,int'(width));
                row_pixels[c][s]=pipe[c][2].extra ? partial_pixels[c][s] : 8'd0;
                if (pipe[c][2].valid && p.valid &&
                    (pipe[c][2].extra ? wrap_slot : (pipe[c][2].last || !wrap_slot))) begin
                    return_mask[c][p.bank]=1;
                    return_addr[c][10*p.bank+:10]={7'(y),p.word_addr};
                    row_pixels[c][s]=i_q_data[8*p.bank+:8];
                end
            end
            for (int j=0;j<CELLS;j++) begin
                x=row_left[c]+j;
                left_pixel[c][j]=row_pixels[c][j];
                right_pixel[c][j]=row_pixels[c][j+2];
                upper_pixel[c][j]=0;
                row_cost[c][j]=0;
                if (row_complete[c] && d!=0 && x>=0 && x<int'(width) && x<=a+upper(k,delta,d)) begin
                    upper_pixel[c][j]=previous_pixels[c][x-old_lo+1];
                    best=prior(c,x,old_lo,old_hi,d);
                    trial=prior(c,x-1,old_lo,old_hi,d)+abs_diff(upper_pixel[c][j],left_pixel[c][j]);
                    if (trial<best) begin
                        best=trial;
                        row_dirs[c][2*j+:2]=1;
                    end
                    trial=prior(c,x+1,old_lo,old_hi,d)+abs_diff(upper_pixel[c][j],right_pixel[c][j]);
                    if (trial<best) begin
                        best=trial;
                        row_dirs[c][2*j+:2]=2;
                    end
                    row_cost[c][j]=16'(best+abs_diff(left_pixel[c][j],right_pixel[c][j]));
                    cell_valid[c][j]=1;
                    o_cells+=1'b1;
                end
            end
        end
    end

    always_comb begin : publish
        o_row_valid='0;
        o_row_depth='0;
        o_row_dirs='0;
        retiring='0;
        for (int c=0;c<CONTEXTS;c++) begin
            if (!i_rst && !i_cancel && active[c] && publish_depth[c]!=0) begin
                o_row_valid[band[c]]=1;
                o_row_depth[5*band[c]+:5]=publish_depth[c];
                o_row_dirs[34*band[c]+:34]=publish_dirs[c];
                if (i_row_ready[band[c]] && int'(publish_depth[c])==band_depth(int'(band[c])))
                    retiring[band[c]]=1;
            end
        end
    end

    assign o_done=(&finished) && !i_rst && !i_cancel;

    always_ff @(posedge i_clk) begin
        if (i_rst || i_cancel || i_begin) begin
            width<=i_width;
            pending<='0;
            finished<='0;
            active<='0;
            extra<='0;
            for (int c=0;c<CONTEXTS;c++) begin
                band[c]<=0;
                issue_depth[c]<=0;
                publish_depth[c]<=0;
                for (int p=0;p<3;p++) pipe[c][p]<='0;
            end
        end else begin
            pending<=unassigned;
            finished<=finished|retiring;
            for (int c=0;c<CONTEXTS;c++) begin
                pipe[c][0]<=issued[c];
                pipe[c][1]<=pipe[c][0];
                pipe[c][2]<=pipe[c][1];
                if (assign_band[c]>=0) begin
                    active[c]<=1;
                    band[c]<=3'(assign_band[c]);
                    issue_depth[c]<=0;
                    extra[c]<=0;
                end else if (active[c] && retiring[band[c]]) active[c]<=0;
                if (issued[c].valid) begin
                    extra[c]<=!issued[c].last;
                    if (issued[c].last) issue_depth[c]<=issue_depth[c]+1'b1;
                end
                if (pipe[c][2].valid && !pipe[c][2].last)
                    for (int s=0;s<PIXELS;s++) partial_pixels[c][s]<=row_pixels[c][s];
                if (row_complete[c]) begin
                    for (int s=0;s<PIXELS;s++) previous_pixels[c][s]<=row_pixels[c][s];
                    for (int j=0;j<CELLS;j++) previous_cost[c][j]<=row_cost[c][j];
                    publish_depth[c]<=pipe[c][2].depth;
                    publish_dirs[c]<=row_dirs[c];
                end else if (i_row_ready[band[c]]) publish_depth[c]<=0;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && !i_cancel && !i_begin) begin
            if (o_r_valid!==i_r_grant || o_reserved>128 || o_cells>24)
                $fatal(1,"cone burst grant or capacity mismatch");
            if ((o_row_valid & ~i_row_ready)!=0)
                $fatal(1,"cone row out of order");
            for (int c=0;c<CONTEXTS;c++) begin
                if ((return_mask[c] & ~i_q_valid)!=0)
                    $fatal(1,"cone missing Q ctx=%0d",c);
                for (int b=0;b<24;b++)
                    if (return_mask[c][b] && i_q_addr[10*b+:10]!==return_addr[c][10*b+:10])
                        $fatal(1,"cone stale Q tag ctx=%0d bank=%0d",c,b);
            end
        end
    end
`endif
endmodule
