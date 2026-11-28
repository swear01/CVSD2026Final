// Native 24x1024x8 image aperture. A request at t reaches pins at t+1,
// and its Q gathers with the slot/word association after t+2.
module sce94_raw_pins (
    input  wire         clk, rst,
    input  wire         freeze_enter, p0_enable,
    input  wire [39:0]  p0_words,
    output wire [23:0]  p0_registered_read,
    output reg  [39:0]  p0_registered_words,
    input  wire [23:0]  req, write,
    input  wire [239:0] address,
    input  wire [191:0] data,
    input  wire         read_issue,
    input  wire [1:0]   read_slot,
    input  wire [9:0]   read_word,
    output reg          q_valid,
    output reg  [1:0]   q_slot,
    output reg  [9:0]   q_word,
    output reg  [191:0] q_data,
    output wire [3:0]   freeze_cancel,
    output wire         pin_busy
);
    reg [23:0] pins_valid, pins_write;
    reg [239:0] pins_addr;
    reg [191:0] pins_data;
    wire [191:0] macro_q;
    reg [1:0] read_v;
    // An ignored/replayed raw read still occupies a physical pipeline age.
    reg [2:0] any_read_wait;
    reg [1:0] slot_0, slot_1;
    reg [9:0] word_0, word_1;
    assign freeze_cancel =
        (freeze_enter && read_v[1] ? 4'b1 << slot_1 : 4'b0) |
        (freeze_enter && read_v[0] ? 4'b1 << slot_0 : 4'b0);
    assign p0_registered_read = pins_valid & ~pins_write;
    assign pin_busy = |pins_valid || |any_read_wait;

    for (genvar b=0; b<24; b=b+1) begin : G_IMG
        sram_1024x8_t13 u_img (
            .Q(macro_q[8*b+:8]), .CLK(clk), .CEN(rst || !pins_valid[b]),
            .WEN(!pins_write[b]), .A(pins_addr[10*b+:10]), .D(pins_data[8*b+:8])
        );
    end
    always @(posedge clk) begin
        pins_valid <= rst ? 24'd0 : req;
        pins_write <= write;
        if (p0_enable) p0_registered_words <= p0_words;
        pins_addr <= address;
        pins_data <= data;
        any_read_wait <= rst ? 3'd0 : {any_read_wait[1:0], |(req & ~write)};
        read_v <= rst ? 2'd0 : {read_v[0] && !freeze_enter, read_issue};
        q_valid <= !rst && read_v[1] && !freeze_enter;
        slot_0 <= read_slot;
        slot_1 <= slot_0;
        q_slot <= slot_1;
        word_0 <= read_word;
        word_1 <= word_0;
        q_word <= word_1;
        q_data <= macro_q;
    end
endmodule
