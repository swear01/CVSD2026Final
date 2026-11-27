module forward_encoder (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_step,
    input  wire        i_valid,
    input  wire [7:0]  i_width,
    input  wire [2:0]  i_chunk,
    input  wire        i_band_first,
    input  wire        i_band_last,
    input  wire [47:0] i_parent,
    output reg         o_publish,
    output wire        o_release,
    output wire [63:0] o_data,
    output wire [7:0]  o_keep,
    output wire [5:0]  o_offset
);
    localparam [1:0] LEFT = 2'd1, RIGHT = 2'd2;

    wire seven_chunks = i_width <= 8'd168;
    wire last_chunk = seven_chunks ? i_chunk == 3'd6 : i_chunk == 3'd7;
    wire step = i_rst_n && i_step;
    wire advance = step && i_valid;
    wire capture = advance && i_band_last;

    // The head is the old current chunk. The tail holds the just-computed chunk
    // for the following edge's bitmap expansion. Both belong to the same frontier.
    reg  [143:0] frontier [0:7];
    reg  [5:0] left_halo;
    wire [143:0] updated;
    genvar lane, bank;
    generate
        for (lane = 0; lane < 24; lane = lane + 1) begin : g_ancestry
            wire [5:0] old_u = frontier[0][6*lane +: 6];
            wire [5:0] old_l;
            wire [5:0] old_r;
            if (lane == 0) begin : g_left_edge
                assign old_l = left_halo;
            end else begin : g_left_lane
                assign old_l = frontier[0][6*(lane-1) +: 6];
            end
            if (lane == 23) begin : g_right_edge
                assign old_r = frontier[1][5:0];
            end else begin : g_right_lane
                assign old_r = frontier[0][6*(lane+1) +: 6];
            end
            wire choose_left  = i_parent[2*lane +: 2] == LEFT;
            wire choose_right = i_parent[2*lane +: 2] == RIGHT;
            wire choose_up = !(choose_left || choose_right);
            wire [5:0] seed = {{5{choose_left}}, choose_left || choose_right};
            assign updated[6*lane +: 6] = i_band_first ? seed :
                ({6{choose_up}}    & old_u)            |
                ({6{choose_left}}  & (old_l - 6'd1))   |
                ({6{choose_right}} & (old_r + 6'd1));
        end
        for (bank = 0; bank < 5; bank = bank + 1) begin : g_frontier
            always @(posedge i_clk)
                if (advance)
                    frontier[bank] <= frontier[bank+1];
        end
    endgenerate

    always @(posedge i_clk) begin
        if (advance) begin
            frontier[5] <= seven_chunks ? frontier[7] : frontier[6];
            frontier[6] <= frontier[7];
            frontier[7] <= updated;
            left_halo   <= frontier[0][143:138];
        end
    end

    reg [7:0] bitmap_chunk;
    reg       bitmap_final;
    reg [7:0] record_width;
    reg [7:0] chunk_column;
    wire [7:0] write_chunk = bitmap_chunk & {8{step}};
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            bitmap_chunk <= 8'd0;
            bitmap_final <= 1'b0;
        end else if (i_step) begin
            bitmap_chunk <= capture ? (8'b1 << i_chunk) : 8'b0;
            bitmap_final <= capture && last_chunk;
        end
        if (capture) begin
            chunk_column <= {1'b0, i_chunk, 4'b0} + {2'b0, i_chunk, 3'b0};
            if (i_chunk == 0)
                record_width <= i_width;
        end
    end

    // In chunk coordinates, every set bit lies at 2*lane+relative_ancestor.
    // A chunk may contribute to its own 48 bits and either immediate neighbor.
    wire [23:0] live_lane;
    wire [78:0] chunk_bitmap;
    genvar pos;
    generate
        for (lane = 0; lane < 24; lane = lane + 1) begin : g_live_lane
            if (lane == 0) begin : g_always
                assign live_lane[lane] = 1'b1;
            end else begin : g_tail
                localparam [7:0] COL6 = 144 + lane, COL7 = 168 + lane;
                assign live_lane[lane] =
                    !(lane >= 13 && bitmap_chunk[6] && record_width <= COL6) &&
                    !(bitmap_chunk[7] && record_width <= COL7);
            end
        end
        for (pos = 0; pos < 79; pos = pos + 1) begin : g_chunk_bit
            wire [23:0] hit;
            for (lane = 0; lane < 24; lane = lane + 1) begin : g_hit
                localparam integer DELTA = pos - 16 - 2*lane;
                if (DELTA >= -16 && DELTA <= 16) begin : g_reachable
                    localparam [5:0] ENCODED = DELTA;
                    assign hit[lane] = live_lane[lane] &&
                        frontier[7][6*lane +: 6] == ENCODED;
                end else begin : g_unreachable
                    assign hit[lane] = 1'b0;
                end
            end
            assign chunk_bitmap[pos] = |hit;
        end
    endgenerate

    reg [127:0] directory;
    reg [375:0] bitmap;
    wire [7:0] dir0_tag = {{2{frontier[7][5]}}, frontier[7][5:0]};
    wire [7:0] dir1_tag = {{2{frontier[7][77]}}, frontier[7][77:72]};
    wire [7:0] dir0 = chunk_column + dir0_tag;
    wire [7:0] dir1 = chunk_column + 8'd12 + dir1_tag;
    generate
        for (bank = 0; bank < 8; bank = bank + 1) begin : g_directory
            always @(posedge i_clk) begin
                if (write_chunk[bank])
                    directory[bank*16 +: 16] <= {dir1, dir0};
            end
        end
        for (pos = 0; pos < 376; pos = pos + 1) begin : g_snapshot_bit
            localparam integer OWNER = pos / 48, IN_WORD = pos % 48;
            wire own_bit = chunk_bitmap[16+IN_WORD];
            // The first contribution overwrites the old snapshot, even if zero.
            if (IN_WORD < 15 && OWNER > 0) begin : g_from_previous
                always @(posedge i_clk) begin
                    if (write_chunk[OWNER-1])
                        bitmap[pos] <= chunk_bitmap[64+IN_WORD];
                    else if (write_chunk[OWNER])
                        bitmap[pos] <= bitmap[pos] | own_bit;
                end
            end else if (IN_WORD >= 32 && OWNER < 7) begin : g_from_next
                always @(posedge i_clk) begin
                    if (write_chunk[OWNER])
                        bitmap[pos] <= own_bit;
                    else if (write_chunk[OWNER+1])
                        bitmap[pos] <= bitmap[pos] | chunk_bitmap[IN_WORD-32];
                end
            end else begin : g_from_owner
                always @(posedge i_clk) begin
                    if (write_chunk[OWNER])
                        bitmap[pos] <= own_bit;
                end
            end
        end
    endgenerate

    reg       release_pending;
    reg       emitting;
    reg [2:0] beat;
    wire short_record = record_width <= 8'd168;
    wire mid_directory = record_width > 8'd168 && record_width <= 8'd180;
    wire last_beat = short_record ? beat == 3'd6 : beat == 3'd7;
    reg [7:0] final_keep;
    always @* begin
        if      (record_width <= 8'd160) final_keep = 8'h3f;
        else if (record_width <= 8'd164) final_keep = 8'h7f;
        else if (record_width <= 8'd168) final_keep = 8'hff;
        else if (record_width <= 8'd172) final_keep = 8'h03;
        else if (record_width <= 8'd176) final_keep = 8'h07;
        else if (record_width <= 8'd180) final_keep = 8'h0f;
        else if (record_width <= 8'd184) final_keep = 8'h3f;
        else                          final_keep = 8'h7f;
    end

    always @(posedge i_clk) begin
        o_publish <= capture && last_chunk;
        if (!i_rst_n) begin
            release_pending <= 1'b0;
            emitting        <= 1'b0;
            beat            <= 3'd0;
        end else if (i_step) begin
            // The last snapshot write finishes one step before the writer samples beat 0.
            release_pending <= bitmap_final;
            if (o_release) begin
                emitting <= !last_beat;
                beat     <= last_beat ? 3'd0 : beat + 3'd1;
            end
        end
    end

    // The writer consumes a beat only on a step. Hold presents the same ready beat.
    assign o_release = release_pending || emitting;
    assign o_keep   = o_release ? (last_beat ? final_keep : 8'hff) : 8'h00;
    assign o_offset = {beat, 3'b0};

    // Directory and bitmap share the snapshot. Shorter directories remove
    // one or two bytes from the second beat and all subsequent beat windows.
    wire [527:0] snapshot = {24'b0, bitmap, directory};
    wire [79:0] window;
    generate
        for (pos = 0; pos < 80; pos = pos + 1) begin : g_window
            wire [7:0] source;
            for (bank = 0; bank < 8; bank = bank + 1) begin : g_beat
                assign source[bank] = (beat == bank) && snapshot[64*bank+pos];
            end
            assign window[pos] = |source;
        end
        for (lane = 0; lane < 8; lane = lane + 1) begin : g_output_byte
            wire skip_one = mid_directory && (beat >= 2 || (beat == 1 && lane == 7));
            wire skip_two = short_record && (beat >= 2 || (beat == 1 && lane >= 6));
            assign o_data[8*lane +: 8] = skip_two ? window[8*(lane+2) +: 8] :
                                        skip_one ? window[8*(lane+1) +: 8] :
                                                   window[8*lane +: 8];
        end
    endgenerate
endmodule
