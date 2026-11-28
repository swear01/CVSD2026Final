// Row j stores the trits from j to j+1, in chronological deletion order.
// Traceback pushes from bottom to top, four rows at an edge. The forward
// rotor advances by one row only after its threshold descriptor is accepted.
module sce92_raw_history #(
    parameter integer N = 7,
    parameter integer TW = N == 4 ? 7 : 12
) (
    input  wire                clk, rst,
    input  wire                frame, bulk_retired,
    input  wire [5:0]          seam_count,
    input  wire                bt_push,
    input  wire [7:0]          bt_steps,
    input  wire [7:0]          bt_head_x,
    input  wire                scan_start, row_take,
    output wire                row_valid,
    output reg  [6:0]          row_id,
    output wire [8*N-1:0]      row_threshold,
    output reg  [5:0]          pass_id,
    output reg  [2:0]          pending_n,
    output reg  [7:0]          stored_width,
    output wire [7:0]          visible_width,
    output reg                 wrp,
    output wire                pp_wrn,
    output wire [3:0]          read_words,
    output wire [3:0]          visible_words
);
    reg [5:0] target;
    (* keep *) reg [TW-1:0] trits [0:127];
    reg [4:0] bt_group;
    reg [8*N-1:0] anchors, columns, building;
    reg [2:0] insert_index, use_n;
    reg scan, sorting;

    function automatic fixed_wb(input [5:0] p);
        if (N == 4)
            fixed_wb = p != 0 && p[1:0] == 0;
        else
            case (p)
                4, 8, 13, 20, 27: fixed_wb = 1;
                default: fixed_wb = 0;
            endcase
    endfunction

    function automatic [3:0] words_for(input [7:0] w);
        words_for = w > 168 ? 8 : w > 144 ? 7 : 6;
    endfunction

    assign pp_wrn = fixed_wb(pass_id+6'd1) && pass_id+6'd1 < target;
    assign visible_width = 8'd188 - {2'b00, pass_id};
    assign read_words = words_for(stored_width);
    assign visible_words = words_for(visible_width);
    assign row_valid = scan && !sorting;
    assign row_threshold = building;

    function automatic [4:0] rem9(input [4:0] v);
        rem9 = v >= 18 ? v-18 : v >= 9 ? v-9 : v;
    endfunction

    function automatic [1:0] rem3(input [4:0] v);
        case (v)
            0,3,6,9,12,15,18,21,24: rem3 = 0;
            1,4,7,10,13,16,19,22,25: rem3 = 1;
            default: rem3 = 2;
        endcase
    endfunction

    function automatic [1:0] pick_trit(input [TW-1:0] value, input integer i);
        reg [4:0] v, r;
        begin
            v = 5'(value >> (5*(i/3)));
            r = rem9(v);
            case (i%3)
                0: pick_trit = rem3(v);
                1: pick_trit = r >= 6 ? 2 : r >= 3 ? 1 : 0;
                default: pick_trit = v >= 18 ? 2 : v >= 9 ? 1 : 0;
            endcase
        end
    endfunction

    function automatic [TW-1:0] append_trit(
        input [TW-1:0] previous, input [2:0] age, input [1:0] step
    );
        begin
            append_trit = '0;
            case (age)
                0: append_trit = TW'(step);
                1: append_trit = TW'(5'(rem3(5'(previous))) + 5'd3*5'(step));
                2: append_trit = TW'(rem9(5'(previous)) + 5'd9*5'(step));
                3: append_trit = (TW'(step)<<5) | TW'(5'(previous));
                4: append_trit = (TW'(5'(rem3(5'(previous>>5)))+5'd3*5'(step))<<5)
                                 | TW'(5'(previous));
                5: append_trit = (TW'(rem9(5'(previous>>5))+5'd9*5'(step))<<5)
                                 | TW'(5'(previous));
                6: append_trit = (TW'(step)<<10) | TW'(10'(previous));
                default: append_trit = '0;
            endcase
        end
    endfunction

    function automatic [7:0] stepped(input [7:0] old, input [1:0] trit);
        stepped = trit == 1 ? old+8'd1 : trit == 2 ? old-8'd1 : old;
    endfunction

    // Threshold rank i encodes deleted stored column threshold[i]+i.
    // A new seam's compact cut x inserts after old thresholds <= x.
    wire [7:0] next_cut = columns[8*insert_index+:8];
    wire [N-1:0] lte;
    wire [8*N-1:0] inserted;
    wire [8*N-1:0] next_columns;
    for (genvar i=0; i<N; i=i+1) begin : per_trit
        wire [7:0] t = building[8*i+:8];
        assign lte[i] = t <= next_cut;
        if (i==0)
            assign inserted[7:0] = lte[0] ? t : next_cut;
        else
            assign inserted[8*i+:8] = lte[i] ? t : lte[i-1] ? next_cut : building[8*(i-1)+:8]-8'd1;
        assign next_columns[8*i+:8] = stepped(columns[8*i+:8], pick_trit(trits[0], i));
    end

    // Capacities are fixed, and the unused age positions are masked on read.
    for (genvar row=0; row<128; row=row+1) begin : t_store
        wire [TW-1:0] pushed;
        if (row<4) assign pushed = append_trit(trits[124+row], pending_n, bt_steps[2*row+:2]);
        else assign pushed = trits[row-4];
        always @(posedge clk) begin
            if (bt_push) trits[row] <= pushed;
            else if (row_take && row_valid) trits[row] <= trits[(row+1)%128];
        end
    end

    // One insertion per edge. The first threshold is seeded on row advance,
    // so six edges suffice before accepting another full-seven descriptor.
    always @(posedge clk) begin
        if (rst || frame) begin
            target <= seam_count;
            pass_id <= 0;
            pending_n <= 0;
            stored_width <= 188;
            wrp <= 0;
            bt_group <= 0;
            scan <= 0;
            sorting <= 0;
            row_id <= 0;
        end else begin
            if (bulk_retired && wrp) begin
                stored_width <= visible_width;
                pending_n <= 0;
            end
            if (bt_push) begin
                bt_group <= bt_group + 1'b1;
                if (bt_group == 31) begin
                    anchors[8*pending_n+:8] <= bt_head_x;
                    pending_n <= pending_n + 1'b1;
                    wrp <= pp_wrn;
                    pass_id <= pass_id + 1'b1;
                end
            end
            if (scan_start || row_take && row_valid) begin
                if (!scan_start && row_id==127) begin
                    scan <= 0;
                    sorting <= 0;
                    row_id <= 0;
                end else begin
                    scan <= 1;
                    row_id <= scan_start ? 7'd0 : row_id+1'b1;
                    use_n <= pending_n;
                    columns <= scan_start ? anchors : next_columns;
                    building <= {8*N{1'b1}};
                    if (pending_n != 0)
                        building[7:0] <= scan_start ? anchors[7:0] : next_columns[7:0];
                    insert_index <= 1;
                    sorting <= pending_n > 1;
                end
            end else if (sorting) begin
                for (integer j=0; j<N; j++)
                    building[8*j+:8] <= j <= insert_index ? inserted[8*j+:8] : 8'd255;
                if (insert_index+1 == use_n)
                    sorting <= 0;
                else
                    insert_index <= insert_index + 1'b1;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) if (!rst) begin
        if (bt_push && (scan || pending_n >= N || pass_id >= target))
            $fatal(1, "T append lifetime pass=%0d pending=%0d scan=%0d", pass_id, pending_n, scan);
        if (scan_start && (scan || bt_group!=0))
            $fatal(1, "T scan while rotating");
        if (bulk_retired && scan)
            $fatal(1, "bulk retirement before row cursor drained");
    end
`endif
endmodule
