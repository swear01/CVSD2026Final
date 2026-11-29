// Prefetch the physical bytes of each disclosed diamond into a row ring.
// Replay rows in order, retaining the prior pixels and ACS costs.
module sce255_cap128_cone #(
    parameter int CONTEXTS=4,
    parameter int WINDOW=4,
    parameter bit SHARE_CK=0,
    parameter bit SHARE_COLLAR=0
) (
    input  logic          i_clk, i_rst, i_cancel, i_begin,
    input  logic [7:0]    i_width,
    input  logic [2:0]    i_pending,
    input  logic [sce280_wb_layout::HIST_W-1:0] i_cuts,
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
    output logic [9:0]    o_reserved,
    output logic [4:0]    o_cells,
    output logic          o_done,
    input  wire           i_rewind,
    input  logic          i_ck_write,
    input  logic [6:0]    i_ck_row,
    input  logic [15:0]   i_ck_data,
    output wire [2031:0]  o_ck_snapshot,
    input  logic [63:0]   i_frontier_mask, i_frontier_data,
    input  logic [9:0]    i_frontier_summary,
    output wire [581:0]   o_frontier_snapshot,
    input  wire [202:0]   i_collar_write,
    input  wire [1623:0]  i_collar_data,
    output wire [1623:0]  o_collar_live
);
    import sce255_g4_geometry::*;
    import sce280_wb_layout::*;
    localparam int CELLS=17, PIXELS=CELLS+2;
    localparam int CTX_BITS=CONTEXTS>1 ? $clog2(CONTEXTS) : 1;
    localparam int SLOT_BITS=WINDOW>1 ? $clog2(WINDOW) : 1;
    typedef struct packed {
        logic valid;
        logic [CTX_BITS-1:0] ctx;
        logic [SLOT_BITS-1:0] slot;
        logic [4:0] pixel;
    } read_t;
    typedef struct packed {
        logic       valid;
        logic [4:0] bank;
        logic [2:0] word_addr;
    } pixel_t;

    logic [7:0] width, pending, finished;
    logic [7:0] unassigned, retiring;
    logic [CONTEXTS-1:0] active;
    logic [2:0] band [0:CONTEXTS-1];
    logic [4:0] depth [0:CONTEXTS-1];
    logic [CTX_BITS-1:0] priority_head;
    logic [PIXELS-1:0] sent [0:CONTEXTS-1][0:WINDOW-1];
    logic inflight [0:CONTEXTS-1][0:WINDOW-1];
    logic [PIXELS-1:0] needed [0:CONTEXTS-1][0:WINDOW-1];
    logic [PIXELS-1:0] issue_slots [0:CONTEXTS-1][0:WINDOW-1];
    logic [PIXELS-1:0] arrivals [0:CONTEXTS-1][0:WINDOW-1];
    pixel_t reads [0:CONTEXTS-1][0:WINDOW-1][0:PIXELS-1];
    read_t issued [0:23], pipe [0:2][0:23];
    logic [7:0] payload [0:CONTEXTS-1][0:WINDOW-1][0:PIXELS-1];
    // During a full forward scan these CAP response slots have no reader.
    // On i_begin the scan consumes all 127 CK words before CAP starts a
    // new generation. Connections are static; only the CK row is decoded.
    for (genvar byte_id=0;byte_id<254;byte_id++) begin : G_CK_SNAPSHOT
        localparam int C=byte_id/(WINDOW*PIXELS), N=(byte_id/PIXELS)%WINDOW;
        if (!SHARE_CK) assign o_ck_snapshot[8*byte_id+:8]=8'd0;
        else if (C<CONTEXTS)
            assign o_ck_snapshot[8*byte_id+:8]=payload[C][N][byte_id%PIXELS];
        else begin : G_SPILL
            // A smaller stand-alone CAP configuration may have fewer than
            // 254 payload bytes. Keep exactly the unavailable bytes here.
            logic [7:0] data;
            always_ff @(posedge i_clk)
                if (i_ck_write && i_ck_row==7'(byte_id/2+1))
                    data<=i_ck_data[8*(byte_id%2)+:8];
            assign o_ck_snapshot[8*byte_id+:8]=data;
        end
    end
    logic [7:0] arrival_data [0:CONTEXTS-1][0:WINDOW-1][0:PIXELS-1];
    logic [7:0] previous_pixels [0:CONTEXTS-1][0:PIXELS-1];
    // Each context initializes previous_pixels at depth zero before any
    // nonzero replay depth reads them. FULL may stage F95/S/D until begin.
    wire [583:0] frontier_mask, frontier_data;
    wire [7:0] frontier_byte_mask [0:CONTEXTS-1][0:PIXELS-1];
    wire [7:0] frontier_byte_data [0:CONTEXTS-1][0:PIXELS-1];
    for (genvar band_id=0;band_id<8;band_id++) begin : G_FRONTIER_FIELDS
        wire band_write=i_ck_write && i_ck_row>16*band_id && i_ck_row<=16*(band_id+1);
        assign frontier_mask[64*band_id+:64]=band_write ? i_frontier_mask : 64'd0;
        assign frontier_data[64*band_id+:64]=i_frontier_data;
        if (band_id<7) begin
            assign frontier_mask[512+10*band_id+:10]={10{i_ck_write && i_ck_row==16*(band_id+1)}};
            assign frontier_data[512+10*band_id+:10]=i_frontier_summary;
        end
    end
    assign frontier_mask[583:582]=0;
    assign frontier_data[583:582]=0;
    for (genvar c=0;c<CONTEXTS;c++) begin : G_FRONTIER_CTX
        for (genvar j=0;j<PIXELS;j++) begin : G_FRONTIER_PIXEL
            localparam int B=c*PIXELS+j;
            if (SHARE_CK && B<73) begin
                assign frontier_byte_mask[c][j]=frontier_mask[8*B+:8];
                assign frontier_byte_data[c][j]=frontier_data[8*B+:8];
            end else begin
                assign frontier_byte_mask[c][j]=0;
                assign frontier_byte_data[c][j]=0;
            end
        end
    end
    for (genvar bit_id=0;bit_id<582;bit_id++) begin : G_FRONTIER_SNAPSHOT
        localparam int C=bit_id/(8*PIXELS), J=(bit_id/8)%PIXELS;
        if (!SHARE_CK) assign o_frontier_snapshot[bit_id]=1'b0;
        else if (C<CONTEXTS)
            assign o_frontier_snapshot[bit_id]=previous_pixels[C][J][bit_id%8];
        else begin : G_SPILL
            logic data;
            always_ff @(posedge i_clk)
                if (frontier_mask[bit_id]) data<=frontier_data[bit_id];
            assign o_frontier_snapshot[bit_id]=data;
        end
    end
    logic [15:0] previous_cost [0:CONTEXTS-1][0:CELLS-1];
    logic [4:0] publish_depth [0:CONTEXTS-1];
    logic [33:0] publish_dirs [0:CONTEXTS-1];
    // The 203 CAP bytes are disjoint from the full CK and frontier staging.
    // Smaller experimental contexts/window sizes spill missing bits only.
    for (genvar i=0;i<1624;i++) begin : G_COLLAR_CAP
        localparam int N=i/8;
        localparam int P=254+N-136;
        localparam int D=i-8*186;
        if (!SHARE_COLLAR) assign o_collar_live[i]=0;
        else if (N<136 && N/(2*CELLS)<CONTEXTS)
            assign o_collar_live[i]=previous_cost[N/(2*CELLS)][(N/2)%CELLS][i%16];
        else if (N>=136 && N<186 && P/(WINDOW*PIXELS)<CONTEXTS)
            assign o_collar_live[i]=payload[P/(WINDOW*PIXELS)][(P/PIXELS)%WINDOW][P%PIXELS][i%8];
        else if (N>=186 && D/34<CONTEXTS)
            assign o_collar_live[i]=publish_dirs[D/34][D%34];
        else begin : G_SPILL
            logic saved;
            always_ff @(posedge i_clk) if (i_collar_write[N]) saved<=i_collar_data[i];
            assign o_collar_live[i]=saved;
        end
    end

    int assign_band [0:CONTEXTS-1];
    logic row_complete [0:CONTEXTS-1];
    logic [7:0] row_pixels [0:CONTEXTS-1][0:PIXELS-1];
    logic [7:0] left_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [7:0] right_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [7:0] upper_pixel [0:CONTEXTS-1][0:CELLS-1];
    logic [15:0] row_cost [0:CONTEXTS-1][0:CELLS-1];
    logic [33:0] row_dirs [0:CONTEXTS-1];
    logic [CELLS-1:0] cell_valid [0:CONTEXTS-1];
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
            // Stored columns are 0..191 (8 words x 24 banks), so the rank
            // and the constant /24, %24 run on 8 bits (SCE317).
            p.valid=1;
            {p.word_addr,p.bank}=bank_word(stored8(8'(px),cuts,i_pending),y[0]);
`ifndef SYNTHESIS
            px=stored_column(px,cuts,i_pending);
            if (px<0 || px>191 || p.bank!==5'((px+12*(y&1))%24) || p.word_addr!==3'(px/24))
                $fatal(1,"SCE317 cap q/r mismatch px=%0d y=%0d",px,y);
`endif
        end
        return p;
    endfunction

    // stored_column on 8 bits: exact while the stored rank stays <= 255.
    function automatic logic [7:0] stored8(
        input logic [7:0] visible, input logic [31:0] cuts, input logic [2:0] pending
    );
        logic [7:0] rank;
        rank=visible;
        for (int j=3;j>=0;j--)
            if (j<int'(pending) && rank>=cuts[8*j+:8]) rank=rank+8'd1;
        return rank;
    endfunction

    // {px/24, (px+12*odd)%24} for px <= 255: a 32-entry {t/3, t%3} table
    // on t=px[7:3] (smallest mapped form at 1.78 ns), then the odd-row rotation.
    function automatic logic [7:0] bank_word(input logic [7:0] px, input logic odd);
        logic [4:0] l, r;
        case (px[7:3])
            5'd0: l=5'b00000;
            5'd1: l=5'b00001;
            5'd2: l=5'b00010;
            5'd3: l=5'b00100;
            5'd4: l=5'b00101;
            5'd5: l=5'b00110;
            5'd6: l=5'b01000;
            5'd7: l=5'b01001;
            5'd8: l=5'b01010;
            5'd9: l=5'b01100;
            5'd10: l=5'b01101;
            5'd11: l=5'b01110;
            5'd12: l=5'b10000;
            5'd13: l=5'b10001;
            5'd14: l=5'b10010;
            5'd15: l=5'b10100;
            5'd16: l=5'b10101;
            5'd17: l=5'b10110;
            5'd18: l=5'b11000;
            5'd19: l=5'b11001;
            5'd20: l=5'b11010;
            5'd21: l=5'b11100;
            5'd22: l=5'b11101;
            5'd23: l=5'b11110;
            5'd24: l=5'b100000;
            5'd25: l=5'b100001;
            5'd26: l=5'b100010;
            5'd27: l=5'b100100;
            5'd28: l=5'b100101;
            5'd29: l=5'b100110;
            5'd30: l=5'b101000;
            5'd31: l=5'b101001;
        endcase
        r={l[1:0],px[2:0]};
        if (odd) r=r>=5'd12 ? r-5'd12 : r+5'd12;
        return {l[4:2],r};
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

    // Index every ring slot by a constant: slot s holds depth+n with
    // n=(s-depth)%WINDOW. Constant indices keep this block free of latches.
    always_comb begin : read_window
        int b, k, a, delta, d, y, slot;
        logic [31:0] cuts;
        logic [4*HIST_BAND-1:0] history;
        a=0;
        delta=0;
        y=0;
        cuts=0;
        for (int c=0;c<CONTEXTS;c++) begin
            b=int'(band[c]);
            k=band_depth(b);
            history=band_history(i_cuts,b);
            for (int n=0;n<WINDOW;n++) begin
                slot=n;
                d=int'(depth[c])+(n-int'(depth[c])%WINDOW+WINDOW)%WINDOW;
                needed[c][slot]='0;
                for (int j=0;j<PIXELS;j++) reads[c][slot][j]='0;
                if (active[c] && d<=k) begin
                    a=int'(i_anchors[8*b+:8]);
                    delta=int'(i_anchors[8*(b+1)+:8])-a;
                    y=16*b+d;
                    cuts=band_cuts(history,d);
                    for (int j=0;j<PIXELS;j++) begin
                        reads[c][slot][j]=pixel_at(k,a,delta,d,y,j,int'(width),cuts);
                        needed[c][slot][j]=reads[c][slot][j].valid;
                    end
                end
            end
        end
    end

    // Visit the oldest unfinished read of each context before filling
    // otherwise idle banks with its later rows.
    always_comb begin : issue_reads
        int c, d, y, slot;
        int head [0:CONTEXTS-1];
        pixel_t p;
        o_r_valid='0;
        o_r_addr='0;
        d=0;
        y=0;
        p='0;
        for (int j=0;j<24;j++) issued[j]='0;
        for (int u=0;u<CONTEXTS;u++) begin
            head[u]=int'(depth[u])+WINDOW;
            for (int n=WINDOW-1;n>=0;n--) begin
                slot=(int'(depth[u])+n)%WINDOW;
                if ((needed[u][slot] & ~sent[u][slot])!='0) head[u]=int'(depth[u])+n;
                issue_slots[u][n]='0;
            end
        end
        for (int n=0;n<WINDOW;n++) begin
            for (int u=0;u<CONTEXTS;u++) begin
                c=(int'(priority_head)+u)%CONTEXTS;
                d=head[c]+n;
                slot=d%WINDOW;
                if (!i_rst && !i_cancel && !i_rewind && active[c] && d<int'(depth[c])+WINDOW &&
                    d<=band_depth(int'(band[c]))) begin
                    y=16*int'(band[c])+d;
                    for (int j=0;j<PIXELS;j++) begin
                        p=reads[c][slot][j];
                        if (p.valid && !sent[c][slot][j] &&
                            i_r_ready[p.bank] && !o_r_valid[p.bank]) begin
                            issue_slots[c][slot][j]=1;
                            o_r_valid[p.bank]=1;
                            o_r_addr[10*p.bank+:10]={7'(y),p.word_addr};
                            issued[p.bank]='{valid:1'b1,ctx:CTX_BITS'(c),slot:SLOT_BITS'(slot),pixel:5'(j)};
                        end
                    end
                end
            end
        end
    end

    always_comb begin : collect_q
        int c, slot, pixel;
        c=0;
        slot=0;
        pixel=0;
        for (int u=0;u<CONTEXTS;u++) begin
            for (int n=0;n<WINDOW;n++) begin
                arrivals[u][n]='0;
                inflight[u][n]=0;
                for (int j=0;j<PIXELS;j++) arrival_data[u][n][j]=payload[u][n][j];
            end
        end
        for (int j=0;j<24;j++) begin
            for (int p=0;p<2;p++)
                if (pipe[p][j].valid)
                    inflight[pipe[p][j].ctx][pipe[p][j].slot]=1;
            if (pipe[2][j].valid && i_q_valid[j]) begin
                c=int'(pipe[2][j].ctx);
                slot=int'(pipe[2][j].slot);
                pixel=int'(pipe[2][j].pixel);
                arrivals[c][slot][pixel]=1;
                arrival_data[c][slot][pixel]=i_q_data[8*j+:8];
            end
        end
    end

    always_comb begin : replay_rows
        int b, k, a, delta, d, x, old_lo, old_hi, best, trial, slot, cells_left, cells;
        o_cells=0;
        o_reserved=0;
        best=0;
        trial=0;
        cells_left=24;
        for (int c=0;c<CONTEXTS;c++) begin
            b=int'(band[c]);
            d=int'(depth[c]);
            k=band_depth(b);
            slot=d%WINDOW;
            a=int'(i_anchors[8*b+:8]);
            delta=int'(i_anchors[8*(b+1)+:8])-a;
            row_left[c]=a+lower(k,delta,d);
            old_lo=a+lower(k,delta,d-1);
            old_hi=a+upper(k,delta,d-1);
            cells=d==0 ? 0 : min_int(int'(width)-1,a+upper(k,delta,d)) -
                              max_int(0,row_left[c])+1;
            // All dispatched bytes have returned once only the Q stage
            // remains. Its arriving bytes bypass the row buffer into ACS.
            row_complete[c]=active[c] && d<=k && sent[c][slot]==needed[c][slot] &&
                            !inflight[c][slot] && cells<=cells_left;
            if (row_complete[c]) cells_left-=cells;
            cell_valid[c]='0;
            row_dirs[c]='0;
            if (active[c]) begin
                o_reserved+=10'(PIXELS);
                for (int n=0;n<WINDOW;n++) o_reserved+=10'($countones(sent[c][n]));
            end
            for (int j=0;j<PIXELS;j++) row_pixels[c][j]=arrival_data[c][slot][j];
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
        if (i_rst || i_cancel || i_begin || i_rewind) begin
            width<=i_width;
            pending<='0;
            // A rewind coincides with real bottom-band retirement. All
            // other work is provisional and all its return slots are dropped.
            finished<=i_rewind && !i_rst && !i_cancel ? 8'h80 : 8'h00;
            // Band 7's two bounds are already registered at begin.
            active<=CONTEXTS'(i_begin && !i_rst && !i_cancel && i_band_valid[7]);
            priority_head<='0;
            for (int j=0;j<24;j++)
                for (int p=0;p<3;p++) pipe[p][j]<='0;
            for (int c=0;c<CONTEXTS;c++) begin
                band[c]<=c==0 && i_begin && i_band_valid[7] ? 3'd7 : 3'd0;
                depth[c]<=0;
                publish_depth[c]<=0;
                for (int n=0;n<WINDOW;n++) sent[c][n]<='0;
            end
        end else begin
            pending<=unassigned;
            finished<=finished|retiring;
            priority_head<=CTX_BITS'((int'(priority_head)+1)%CONTEXTS);
            for (int j=0;j<24;j++) begin
                pipe[0][j]<=issued[j];
                pipe[1][j]<=pipe[0][j];
                pipe[2][j]<=pipe[1][j];
            end
            for (int c=0;c<CONTEXTS;c++) begin
                if (assign_band[c]>=0) begin
                    active[c]<=1;
                    band[c]<=3'(assign_band[c]);
                    depth[c]<=0;
                end else if (active[c] && retiring[band[c]]) active[c]<=0;
                for (int n=0;n<WINDOW;n++) begin
                    if (assign_band[c]>=0 || (row_complete[c] && n==int'(depth[c])%WINDOW))
                        sent[c][n]<='0;
                    else sent[c][n]<=sent[c][n]|issue_slots[c][n];
                    for (int j=0;j<PIXELS;j++) begin
                        int ck_byte;
                        ck_byte=(c*WINDOW+n)*PIXELS+j;
                        if (SHARE_CK && ck_byte<254 && i_ck_write &&
                            int'(i_ck_row)==ck_byte/2+1)
                            payload[c][n][j]<=i_ck_data[8*(ck_byte%2)+:8];
                        else if (SHARE_COLLAR && ck_byte>=254 && ck_byte<304 &&
                                 i_collar_write[136+ck_byte-254])
                            payload[c][n][j]<=i_collar_data[8*(136+ck_byte-254)+:8];
                        else if (arrivals[c][n][j]) payload[c][n][j]<=arrival_data[c][n][j];
                    end
                end
                for (int j=0;j<PIXELS;j++) begin
                    if (row_complete[c]) previous_pixels[c][j]<=row_pixels[c][j];
                    else if (|frontier_byte_mask[c][j])
                        previous_pixels[c][j]<=(previous_pixels[c][j] & ~frontier_byte_mask[c][j]) |
                                               (frontier_byte_data[c][j] & frontier_byte_mask[c][j]);
                end
                if (SHARE_COLLAR && c<4) begin
                    for (int j=0;j<CELLS;j++)
                        for (int half=0;half<2;half++)
                            if (i_collar_write[2*(CELLS*c+j)+half])
                                previous_cost[c][j][8*half+:8]<=i_collar_data[8*(2*(CELLS*c+j)+half)+:8];
                    for (int b=0;b<34;b++)
                        if (i_collar_write[186+(34*c+b)/8])
                            publish_dirs[c][b]<=i_collar_data[8*186+34*c+b];
                end
                if (row_complete[c]) begin
                    for (int j=0;j<CELLS;j++) previous_cost[c][j]<=row_cost[c][j];
                    publish_depth[c]<=depth[c];
                    publish_dirs[c]<=row_dirs[c];
                    depth[c]<=depth[c]+1'b1;
                end else if (i_row_ready[band[c]]) publish_depth[c]<=0;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin : check_returns
        int c, d, wr, pixel;
        if (!i_rst && !i_cancel && !i_begin) begin
            if (o_r_valid!==i_r_grant || o_cells>24)
                $fatal(1,"cone grant or cell capacity mismatch");
            if ((o_row_valid & ~i_row_ready)!=0)
                $fatal(1,"cone row out of order");
            for (int j=0;j<24;j++) begin
                if (pipe[2][j].valid) begin
                    c=int'(pipe[2][j].ctx);
                    wr=int'(pipe[2][j].slot);
                    d=int'(depth[c])+(wr+WINDOW-int'(depth[c])%WINDOW)%WINDOW;
                    pixel=int'(pipe[2][j].pixel);
                    if (!i_q_valid[j] || !active[c] || !sent[c][wr][pixel] ||
                        !reads[c][wr][pixel].valid || int'(reads[c][wr][pixel].bank)!=j ||
                        i_q_addr[10*j+:10]!=={7'(16*int'(band[c])+d),reads[c][wr][pixel].word_addr})
                        $fatal(1,"cone missing or stale Q ctx=%0d depth=%0d bank=%0d",c,d,j);
                end
            end
        end
    end
`endif
endmodule
