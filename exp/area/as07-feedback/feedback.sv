module as07_weight (
    input wire clk, en,
    input wire [2:0] pred,
    input wire [7:0] l, r, u,
    output reg [7:0] q, wl, wr
);
    function automatic [7:0] absdiff(input [7:0] a, b);
        reg [8:0] d;
        begin
            d = {1'b0,a} - {1'b0,b};
            absdiff = d[8] ? -d[7:0] : d[7:0];
        end
    endfunction

    always @(posedge clk) begin
        if (en && |pred) q <= absdiff(l, r);
        if (en && pred[1]) wl <= absdiff(u, l);
        if (en && pred[2]) wr <= absdiff(u, r);
    end
endmodule

module as07_dp_lane (
    input wire clk, issue, select_valid,
    input wire [2:0] pred,
    input wire [12:0] up, left, right,
    input wire [7:0] q, wl, wr,
    input wire [3:0] width,
    output wire [12:0] cost,
    output reg [1:0] digit, field_width
);
    reg [13:0] a_u, a_l, a_r;
    reg [7:0] a_q, b_q;
    reg [3:0] a_width, b_width;
    reg [2:0] a_pred;
    reg [13:0] best;

    always @(posedge clk) begin
        if (issue) begin
            a_u <= {1'b0, up};
            a_l <= {1'b0, left} + {6'b0, wl};
            a_r <= {1'b0, right} + {6'b0, wr};
            a_q <= q;
            a_pred <= pred;
            a_width <= width;
        end
    end

    wire u_l = a_u <= a_l;
    wire u_r = a_u <= a_r;
    wire l_r = a_l <= a_r;
    wire take_u = a_pred[0] && (!a_pred[1] || u_l) && (!a_pred[2] || u_r);
    wire take_l = a_pred[1] && (!a_pred[0] || !u_l) && (!a_pred[2] || l_r);
    wire take_r = a_pred[2] && (!a_pred[0] || !u_r) && (!a_pred[1] || !l_r);
    wire [1:0] rank_r = {1'b0,a_pred[0]} + {1'b0,a_pred[1]};

    always @(posedge clk) begin
        if (select_valid) begin
            best <= ({14{take_u}} & a_u) | ({14{take_l}} & a_l) | ({14{take_r}} & a_r);
            b_q <= (|a_pred) ? a_q : 8'b0;
            b_width <= a_width;
            digit <= ({2{take_l}} & {1'b0,a_pred[0]}) | ({2{take_r}} & rank_r);
            field_width <= {( &a_pred), !(&a_pred) && (a_pred[0] && a_pred[1] ||
                                             a_pred[0] && a_pred[2] ||
                                             a_pred[1] && a_pred[2])};
        end
    end

    wire [13:0] sum = best + {6'b0,b_q};
    for (genvar b=0; b<13; b=b+1) begin : g_width
        if (b<9) assign cost[b] = sum[b];
        else assign cost[b] = sum[b] && (b_width > b);
    end
endmodule

module as07_frontier (
    input wire clk, en,
    input wire [12:0] cost,
    output reg [12:0] cell_cost
);
    always @(posedge clk)
        if (en) cell_cost <= cost;
endmodule

module as07_parent_word #(parameter N=12) (
    input wire [2*N-1:0] digits, widths,
    output wire [2*N-1:0] packed_word,
    output wire [5:0] bit_count
);
    // In contiguous corridors only the first two lanes can have short fields
    // followed by another nonzero field. At the right edge all further digits are zero.
    wire [2:0] head_width = {1'b0,widths[1:0]} + {1'b0,widths[3:2]};
    wire [3:0] head = {2'b0,digits[1:0]} | ({2'b0,digits[3:2]} << widths[1:0]);
    assign packed_word = {{(2*N-4){1'b0}},head} |
                         ({{4{1'b0}},digits[2*N-1:4]} << head_width);

    wire [5:0] totals [0:N/3-1];
    for (genvar g=0; g<N/3; g=g+1) begin : g_count
        assign totals[g] = {4'b0,widths[6*g+:2]} + {4'b0,widths[6*g+2+:2]} +
                           {4'b0,widths[6*g+4+:2]};
    end
    assign bit_count = (totals[0]+totals[1]) + (totals[2]+totals[3]);
endmodule

module as07_feedback (
    input wire i_clk, i_rst_n,
    input wire [1:0] i_valid,
    input wire i_join,
    input wire [191:0] i_left, i_right, i_upper,
    input wire [71:0] i_pred_valid,
    input wire [7:0] i_width,
    input wire [311:0] i_prev,
    input wire [51:0] i_halo,
    input wire [3:0] i_shift, i_source,
    output reg [1:0] o_valid,
    output reg o_join,
    output wire [311:0] o_cost,
    output reg [311:0] o_frontier,
    output reg [47:0] o_parent,
    output reg [11:0] o_parent_bits
);
    reg [1:0] w_valid, a_valid, b_valid;
    reg w_join, a_join, b_join;
    reg [3:0] w_shift, w_source;
    reg [7:0] w_width, a_width, b_width;
    reg [71:0] w_pred;
    reg [311:0] w_prev;
    reg [51:0] w_halo;
    wire [311:0] cost;
    wire [47:0] digit, field_width;

    always @(posedge i_clk) begin
        w_valid <= i_rst_n ? i_valid : 2'b0;
        a_valid <= i_rst_n ? w_valid : 2'b0;
        b_valid <= i_rst_n ? a_valid : 2'b0;
        o_valid <= i_rst_n ? b_valid : 2'b0;
        w_join <= i_join;
        a_join <= w_join;
        b_join <= a_join;
        o_join <= b_join;
        w_shift <= i_shift;
        w_source <= i_source;
        w_width <= i_width;
        a_width <= w_width;
        b_width <= a_width;
        w_pred <= i_pred_valid;
        if (i_valid[0] && !i_source[1] && !i_source[0]) begin
            w_prev[155:0] <= i_prev[155:0];
            w_halo[25:0] <= i_halo[25:0];
        end
        if (i_valid[1] && !i_source[3] && !i_source[2]) begin
            w_prev[311:156] <= i_prev[311:156];
            w_halo[51:26] <= i_halo[51:26];
        end
    end

    function automatic [12:0] tap(
        input [311:0] bus_data, input integer index, limit
    );
        if (index < 0 || index >= limit) tap = 13'b0;
        else tap = bus_data[13*index+:13];
    endfunction

    // Share the selected row across the neighbouring lanes of each half.
    for (genvar g=0; g<2; g=g+1) begin : g_half
        wire [1:0] source = w_source[2*g+:2];
        wire [1:0] shift = w_shift[2*g+:2];
        wire [12:0] prior [-2:13];
        for (genvar p=-2; p<14; p=p+1) begin : g_prior
            localparam P = p;
            wire [311:0] ext_local = {130'b0,w_halo[26*g+:26],w_prev[156*g+:156]};
            wire [311:0] lo_local = {156'b0,o_cost[155:0]};
            wire [311:0] hi_local = {156'b0,o_cost[311:156]};
            wire [12:0] external_tap = w_join ? tap(w_prev, P+12*g, 24) : tap(ext_local, P, 14);
            wire [12:0] low_tap = w_join ? tap(lo_local, P+12*g, 12) : tap(lo_local, P, 12);
            wire [12:0] high_tap = w_join ? tap(hi_local, P+12*g, 12) : tap(hi_local, P, 12);
            wire [12:0] joined_tap = w_join ? tap(o_cost, P+12*g, 24) : tap(o_cost, P, 24);
            assign prior[p] = ({13{source==0}} & external_tap) | ({13{source==1}} & low_tap) |
                              ({13{source==2}} & high_tap) | ({13{source==3}} & joined_tap);
        end
        wire [12:0] aligned [-1:12];
        for (genvar a=-1; a<13; a=a+1) begin : g_align
            assign aligned[a] = ({13{shift==2'b11}} & prior[a-1]) |
                                ({13{shift==2'b00}} & prior[a]) |
                                ({13{shift==2'b01}} & prior[a+1]);
        end
        for (genvar p=0; p<12; p=p+1) begin : g_lane
            localparam X = g*12+p;
            wire [7:0] q, wl, wr;
            as07_weight u_weight (
                i_clk, i_valid[g], i_pred_valid[3*X+:3],
                i_left[8*X+:8], i_right[8*X+:8], i_upper[8*X+:8], q, wl, wr
            );
            as07_dp_lane u_dp (
                i_clk, w_valid[g], a_valid[g], w_pred[3*X+:3],
                aligned[p], aligned[p-1], aligned[p+1], q, wl, wr,
                w_width[4*g+:4], cost[13*X+:13], digit[2*X+:2], field_width[2*X+:2]
            );
            as07_frontier u_frontier (i_clk, b_valid[g], cost[13*X+:13], o_cost[13*X+:13]);
        end
    end

    wire [23:0] low_word, high_word;
    wire [5:0] low_bits, high_bits;
    as07_parent_word u_parent_l (digit[23:0], field_width[23:0], low_word, low_bits);
    as07_parent_word u_parent_r (digit[47:24], field_width[47:24], high_word, high_bits);
    wire [2:0] joined_head_width = {1'b0,field_width[1:0]} + {1'b0,field_width[3:2]};
    wire [47:0] joined_parent = {24'b0,low_word} |
                               ({4'b0,digit[47:24],20'b0} << joined_head_width);

    function automatic [155:0] pack_half(input [155:0] cells, input [3:0] width);
        begin
            pack_half = 0;
            for (integer n=0; n<12; n=n+1) begin
                case (width)
                    4'd9:  pack_half[ 9*n+:9]  = cells[13*n+:9];
                    4'd10: pack_half[10*n+:10] = cells[13*n+:10];
                    4'd11: pack_half[11*n+:11] = cells[13*n+:11];
                    4'd12: pack_half[12*n+:12] = cells[13*n+:12];
                    4'd13: pack_half[13*n+:13] = cells[13*n+:13];
                    default: ;
                endcase
            end
        end
    endfunction

    wire [155:0] packed_l = pack_half(cost[155:0], b_width[3:0]);
    wire [155:0] packed_r = pack_half(cost[311:156], b_width[7:4]);
    function automatic [311:0] join_cost(input [155:0] lo, hi, input [3:0] width);
        case (width)
            4'd9:  join_cost = {96'b0,hi[107:0],lo[107:0]};
            4'd10: join_cost = {72'b0,hi[119:0],lo[119:0]};
            4'd11: join_cost = {48'b0,hi[131:0],lo[131:0]};
            4'd12: join_cost = {24'b0,hi[143:0],lo[143:0]};
            default: join_cost = {hi,lo};
        endcase
    endfunction

    always @(posedge i_clk) begin
        if (|b_valid) begin
            o_frontier <= b_join ? join_cost(packed_l, packed_r, b_width[3:0])
                                : {packed_r,packed_l};
            o_parent <= b_join ? joined_parent : {high_word,low_word};
            o_parent_bits <= b_join ? {6'b0,6'(low_bits+high_bits)} : {high_bits,low_bits};
        end
    end
endmodule
