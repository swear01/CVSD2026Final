// A finite live gather implementation. Eight band contexts each own one
// four-cell DP group. The twelve byte positions are reserved before R and
// held until the group retires. No cache entry is selected by image value.
module sce255_cap128_cone (
    input  logic          i_clk, i_rst, i_cancel, i_begin,
    input  logic [7:0]    i_width,
    input  logic [2:0]    i_pending,
    input  logic [4095:0] i_cuts,
    input  logic [7:0]    i_band_valid,
    input  logic [71:0]   i_anchors,
    output logic [23:0]   o_r_valid,
    output logic [239:0]  o_r_addr,
    input  logic [23:0]   i_r_grant,
    input  logic [23:0]   i_q_valid,
    input  logic [239:0]  i_q_addr,
    input  logic [191:0]  i_q_data,
    output logic [7:0]    o_row_valid,
    input  logic [7:0]    i_row_ready,
    output logic [39:0]   o_row_depth,
    output logic [271:0]  o_row_dirs,
    output logic [6:0]    o_reserved,
    output logic [4:0]    o_cells,
    output logic          o_done
);
    import sce255_g4_geometry::*;
    import sce280_wb_layout::*;
    localparam int TAPS=12;
    localparam int GROUPS=6;
    typedef enum logic [2:0] {IDLE, GATHER, DP_WAIT, PUBLISH, FINISHED} phase_t;
    typedef struct packed {
        logic valid;
        logic [2:0] band;
        logic [63:0] cost;
        logic [7:0] dir;
    } completion_t;

    phase_t phase [0:7];
    logic [7:0] width, first_x [0:7], last_x [0:7];
    logic [4:0] depth [0:7], group_offset [0:7];
    logic [1:0] prep [0:7], flight [0:7][0:TAPS-1];
    logic [7:0] tap_byte [0:7][0:TAPS-1];
    logic [TAPS-1:0] got [0:7], usable [0:7], captured [0:7];
    logic [7:0] effective_byte [0:7][0:TAPS-1];
    logic [33:0] row_dirs [0:7];
    logic [15:0] previous_cost [0:7][0:16], next_cost [0:7][0:16];
    logic [7:0] selected_band;
    logic [2:0] cells [0:7];
    logic [4:0] tap_bank [0:7][0:TAPS-1];
    logic [9:0] tap_addr [0:7][0:TAPS-1];
    int first_col [0:7], end_col [0:7], old_lo [0:7], old_hi [0:7];
    int span_lo [0:7], span_hi [0:7];
    int choice [0:GROUPS-1];
    completion_t launch [0:GROUPS-1], stage0 [0:GROUPS-1], stage1 [0:GROUPS-1];

    function automatic int abs_diff(input logic [7:0] a,b);
        return a>b ? int'(a)-int'(b) : int'(b)-int'(a);
    endfunction

    function automatic int prior(input int b,x);
        if (x<0 || x>=int'(width) || x<old_lo[b] || x>old_hi[b]) return 65535;
        if (depth[b]==1) return 0;
        return int'(previous_cost[b][x-old_lo[b]]);
    endfunction

    always_comb begin : geometry_and_q
        int k, delta, d, x, px, py, y, bphys;
        int reserved;
        reserved=0;
        for (int b=0;b<8;b++) begin
            k=band_depth(b);
            delta=int'(last_x[b])-int'(first_x[b]);
            d=int'(depth[b]);
            span_lo[b]=int'(first_x[b])+lower(k,delta,d);
            span_hi[b]=int'(first_x[b])+upper(k,delta,d);
            if (span_hi[b]>=int'(width)) span_hi[b]=int'(width)-1;
            old_lo[b]=int'(first_x[b])+lower(k,delta,d-1);
            old_hi[b]=int'(first_x[b])+upper(k,delta,d-1);
            first_col[b]=(span_lo[b]<0 ? 0 : span_lo[b])+int'(group_offset[b]);
            end_col[b]=first_col[b]+3;
            if (end_col[b]>span_hi[b]) end_col[b]=span_hi[b];
            cells[b]=phase[b]==GATHER ? 3'(end_col[b]-first_col[b]+1) : 0;
            y=16*b+d;
            captured[b]='0;
            usable[b]='0;
            for (int s=0;s<TAPS;s++) begin
                x=first_col[b]+s%4;
                py=s>=8 ? y-1 : y;
                if (s<4) px=x==0 ? int'(width)-1 : x-1;
                else if (s<8) px=x==int'(width)-1 ? 0 : x+1;
                else px=x;
                if (py>=0 && py<128 && px>=0 && px<int'(width))
                    px=stored_column(px,i_cuts[32*py+:32],i_pending);
                bphys=(px+12*(py&1))%24;
                tap_bank[b][s]=5'(bphys);
                tap_addr[b][s]=10'(8*py+px/24);
                effective_byte[b][s]=tap_byte[b][s];
                if (phase[b]==GATHER && s%4<int'(cells[b])) begin
                    reserved++;
                    captured[b][s]=flight[b][s]==3 && i_q_valid[bphys] &&
                                      i_q_addr[10*bphys+:10]==tap_addr[b][s];
                    if (captured[b][s]) effective_byte[b][s]=i_q_data[8*bphys+:8];
                    usable[b][s]=got[b][s] || captured[b][s];
                end
            end
        end
        // All active/issued gathers own their byte positions. The fixed
        // DP_WAIT book has at most one group per band as well.
        for (int b=0;b<8;b++)
            if (phase[b]==DP_WAIT) reserved+=TAPS;
        o_reserved=7'(reserved);
    end

    // Choose the lowest band/lane needing a new command on each bank.
    // A bank command can fill multiple positions with the same address.
    always_comb begin : physical_reads
        int bank;
        o_r_valid='0;
        o_r_addr='0;
        if (!i_rst && !i_cancel) begin
            for (int b=0;b<8;b++) begin
                if (phase[b]==GATHER && prep[b]==0) begin
                    for (int s=0;s<TAPS;s++) begin
                        bank=int'(tap_bank[b][s]);
                        if (s%4<int'(cells[b]) && !usable[b][s] && flight[b][s]==0 &&
                            !o_r_valid[bank]) begin
                            o_r_valid[bank]=1;
                            o_r_addr[10*bank+:10]=tap_addr[b][s];
                        end
                    end
                end
            end
        end
    end

    // Six shared four-cell units. A context cannot issue until every tap
    // genuinely arrived. A shorter group uses only its valid lane count.
    always_comb begin : dp_select
        int best, x, used, value, trial;
        logic want;
        logic [1:0] dir;
        logic [7:0] l,u,r;
        used=0;
        selected_band=0;
        o_cells=0;
        for (int g=0;g<GROUPS;g++) begin
            best=-1;
            launch[g]='0;
            for (int b=0;b<8;b++) begin
                want=phase[b]==GATHER && !selected_band[b] && !i_rst && !i_cancel;
                for (int t=0;t<TAPS;t++)
                    if (t%4<int'(cells[b])) want &= usable[b][t];
                if (want && (best<0 || depth[b]>depth[best])) best=b;
            end
            choice[g]=best;
            if (best>=0) begin
                selected_band[best]=1;
                used+=int'(cells[best]);
                launch[g].valid=1;
                launch[g].band=3'(best);
                for (int j=0;j<4;j++) begin
                    if (j<int'(cells[best])) begin
                        x=first_col[best]+j;
                        l=effective_byte[best][j];
                        r=effective_byte[best][j+4];
                        u=effective_byte[best][j+8];
                        value=prior(best,x);
                        dir=0;
                        trial=prior(best,x-1)+abs_diff(u,l);
                        if (trial<value) begin
                            value=trial;
                            dir=1;
                        end
                        trial=prior(best,x+1)+abs_diff(u,r);
                        if (trial<value) begin
                            value=trial;
                            dir=2;
                        end
                        launch[g].cost[16*j+:16]=16'(value+abs_diff(l,r));
                        launch[g].dir[2*j+:2]=dir;
                    end
                end
            end
        end
        o_cells=5'(used);
    end

    always_comb begin : row_publication
        o_done=!i_rst && !i_cancel;
        for (int b=0;b<8;b++) begin
            o_done &= phase[b]==FINISHED;
            o_row_valid[b]=phase[b]==PUBLISH && !i_rst && !i_cancel;
            o_row_depth[5*b+:5]=depth[b];
            o_row_dirs[34*b+:34]=row_dirs[b];
        end
    end

    always_ff @(posedge i_clk) begin : update
        int b, c, addr_slot;
        if (i_rst || i_cancel || i_begin) begin
            width<=i_width;
            for (int j=0;j<8;j++) begin
                phase[j]<=IDLE;
                depth[j]<=0;
                group_offset[j]<=0;
                prep[j]<=0;
                first_x[j]<=0;
                last_x[j]<=0;
                got[j]<=0;
                row_dirs[j]<=0;
                for (int s=0;s<TAPS;s++) flight[j][s]<=0;
            end
            for (int g=0;g<GROUPS;g++) begin
                stage0[g]<='0;
                stage1[g]<='0;
            end
        end else begin
            for (int j=0;j<8;j++) begin
                if (i_band_valid[j] && phase[j]==IDLE) begin
                    phase[j]<=GATHER;
                    depth[j]<=1;
                    group_offset[j]<=0;
                    prep[j]<=3;
                    first_x[j]<=i_anchors[8*j+:8];
                    last_x[j]<=i_anchors[8*(j+1)+:8];
                end
                if (phase[j]==GATHER) begin
                    if (prep[j]!=0) prep[j]<=prep[j]-1'b1;
                    if (selected_band[j]) phase[j]<=DP_WAIT;
                    for (int s=0;s<TAPS;s++) begin
                        if (flight[j][s]!=0 && flight[j][s]!=3)
                            flight[j][s]<=flight[j][s]+1'b1;
                        if (captured[j][s]) begin
                            flight[j][s]<=0;
                            got[j][s]<=1;
                            tap_byte[j][s]<=effective_byte[j][s];
                        end
                        if (s%4<int'(cells[j]) && prep[j]==0 && flight[j][s]==0 &&
                            !usable[j][s] && i_r_grant[tap_bank[j][s]] &&
                            o_r_addr[10*tap_bank[j][s]+:10]==tap_addr[j][s])
                            flight[j][s]<=1;
                    end
                end
                if (o_row_valid[j] && i_row_ready[j]) begin
                    if (int'(depth[j])==band_depth(j)) phase[j]<=FINISHED;
                    else begin
                        phase[j]<=GATHER;
                        depth[j]<=depth[j]+1'b1;
                        group_offset[j]<=0;
                        prep[j]<=3;
                        row_dirs[j]<=0;
                        for (int x=0;x<17;x++) previous_cost[j][x]<=next_cost[j][x];
                    end
                end
            end

            for (int g=0;g<GROUPS;g++) begin
                stage0[g]<=launch[g];
                stage1[g]<=stage0[g];
                if (stage1[g].valid) begin
                    b=int'(stage1[g].band);
                    c=end_col[b]-first_col[b]+1;
                    for (int j=0;j<4;j++) begin
                        if (j<c) begin
                            addr_slot=first_col[b]-span_lo[b]+j;
                            next_cost[b][addr_slot]<=stage1[g].cost[16*j+:16];
                            row_dirs[b][2*addr_slot+:2]<=stage1[g].dir[2*j+:2];
                        end
                    end
                    got[b]<=0;
                    for (int s=0;s<TAPS;s++) flight[b][s]<=0;
                    if (end_col[b]==span_hi[b]) phase[b]<=PUBLISH;
                    else begin
                        phase[b]<=GATHER;
                        group_offset[b]<=group_offset[b]+5'd4;
                        prep[b]<=3;
                    end
                end
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && !i_cancel) begin
            if ((i_r_grant & ~o_r_valid)!=0 || o_reserved>7'd96 || o_cells>5'd24)
                $fatal(1,"CAP128 reservation/grant/cell violation");
            for (int b=0;b<8;b++) begin
                if (i_band_valid[b] && phase[b]!=IDLE)
                    $fatal(1,"CAP128 multiply disclosed band %0d",b);
                for (int s=0;s<TAPS;s++)
                    if (phase[b]==GATHER && flight[b][s]==3 && !captured[b][s])
                        $fatal(1,"CAP128 Q deadline missed band=%0d lane=%0d",b,s);
            end
        end
    end
`endif
endmodule
