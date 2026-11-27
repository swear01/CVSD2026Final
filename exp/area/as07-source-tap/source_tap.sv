module as07_source_tap #(parameter EARLY=0) (
    input wire clk, join_mode,
    input wire [3:0] source, shift,
    input wire [311:0] frontier, prev,
    input wire [51:0] halo,
    output wire [363:0] aligned
);
    function automatic [12:0] tap(
        input [311:0] bus_data, input integer index, limit
    );
        if (index < 0 || index >= limit) tap = 13'b0;
        else tap = bus_data[13*index+:13];
    endfunction

    // Physical indices refer to {halo,prev,frontier}, low end first.
    function automatic integer select_position(
        input integer g, a, cell_index,
        input [607:0] masks
    );
        reg [31:0] mask;
        integer code, p, q, src, physical_tap;
        begin
            mask = 0;
            for (code=0; code<32; code=code+1) begin
                src = (code >> 2) & 3;
                p = a;
                if ((code & 3) == 3) p = a - 1;
                if ((code & 3) == 1) p = a + 1;
                q = p + (((code & 16) != 0) ? 12*g : 0);

                physical_tap = -1;
                if ((code & 3) != 2) begin
                    case (src)
                        0: begin
                            if ((code & 16) != 0) begin
                                if (q >= 0 && q < 24) physical_tap = 24 + q;
                            end else begin
                                if (p >= 0 && p < 12) physical_tap = 24 + 12*g + p;
                                if (p >= 12 && p < 14) physical_tap = 48 + 2*g + p - 12;
                            end
                        end
                        1,2: if (q >= 0 && q < 12) physical_tap = 12*(src-1) + q;
                        3: if (q >= 0 && q < 24) physical_tap = q;
                        default: ;
                    endcase
                end
                if (physical_tap == cell_index) mask[code] = 1'b1;
            end
            select_position = -1;
            if (mask != 0)
                for (integer k=0; k<19; k=k+1)
                    if (masks[32*k+:32] == mask) select_position = k;
        end
    endfunction

    if (!EARLY) begin : g_original
        reg w_join;
        reg [3:0] w_source, w_shift;
        always @(posedge clk) begin
            w_join <= join_mode;
            w_source <= source;
            w_shift <= shift;
        end
        for (genvar g=0; g<2; g=g+1) begin : g_half
            wire [1:0] src = w_source[2*g+:2];
            wire [1:0] sh = w_shift[2*g+:2];
            wire [12:0] prior [-2:13];
            for (genvar p=-2; p<14; p=p+1) begin : g_prior
                localparam P = p;
                wire [311:0] ext_local = {130'b0,halo[26*g+:26],prev[156*g+:156]};
                wire [311:0] lo_local = {156'b0,frontier[155:0]};
                wire [311:0] hi_local = {156'b0,frontier[311:156]};
                wire [12:0] external_tap = w_join ? tap(prev, P+12*g, 24) : tap(ext_local, P, 14);
                wire [12:0] low_tap = w_join ? tap(lo_local, P+12*g, 12) : tap(lo_local, P, 12);
                wire [12:0] high_tap = w_join ? tap(hi_local, P+12*g, 12) : tap(hi_local, P, 12);
                wire [12:0] joined_tap = w_join ? tap(frontier, P+12*g, 24) : tap(frontier, P, 24);
                assign prior[p] = ({13{src==0}} & external_tap) | ({13{src==1}} & low_tap) |
                                  ({13{src==2}} & high_tap) | ({13{src==3}} & joined_tap);
            end
            for (genvar a=-1; a<13; a=a+1) begin : g_align
                assign aligned[13*(14*g+a+1)+:13] =
                    ({13{sh==2'b11}} & prior[a-1]) |
                    ({13{sh==2'b00}} & prior[a]) |
                    ({13{sh==2'b01}} & prior[a+1]);
            end
        end
    end else begin : g_early
        wire [675:0] cells = {halo,prev,frontier};
        for (genvar g=0; g<2; g=g+1) begin : g_half
            // Each mask is a set of {join,source,shift} codes selecting one physical word.
            // Enumerating the nonzero masks once shares the same enable across tap positions.
            localparam N = g==0 ? 15 : 19;
            localparam [32*N-1:0] MASKS = g==0
                ? {32'h00000001,32'h00000002,32'h00010000,32'h00010001,32'h00020000,
                   32'h00020002,32'h00080008,32'h01000100,32'h02000200,32'h08000800,
                   32'h10001000,32'h10101010,32'h20002000,32'h20202020,32'h80808080}
                : {32'h00000001,32'h00000002,32'h00001000,32'h00001010,32'h00002000,
                   32'h00002020,32'h00008080,32'h00010000,32'h00010001,32'h00020002,
                   32'h00080000,32'h00080008,32'h01000000,32'h08000000,32'h10000100,
                   32'h10100000,32'h20000200,32'h80000800,32'h80800000};
            wire [31:0] code_onehot = 32'b1 << {join_mode,source[2*g+:2],shift[2*g+:2]};
            reg [N-1:0] selected;
            for (genvar k=0; k<N; k=k+1) begin : g_select
                always @(posedge clk) selected[k] <= |(MASKS[32*k+:32] & code_onehot);
            end

            for (genvar a=-1; a<13; a=a+1) begin : g_align
                wire [12:0] gated [51:0];
                for (genvar p=0; p<52; p=p+1) begin : g_word
                    localparam K = select_position(g, a, p, MASKS);
                    if (K>=0) assign gated[p] = {13{selected[K]}} & cells[13*p+:13];
                    else assign gated[p] = 13'b0;
                end
                for (genvar b=0; b<13; b=b+1) begin : g_bit
                    wire [51:0] terms;
                    for (genvar p=0; p<52; p=p+1)
                        assign terms[p] = gated[p][b];
                    assign aligned[13*(14*g+a+1)+b] = |terms;
                end
            end
        end
    end
endmodule
