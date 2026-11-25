// ==================================================================
// 
// [course template lines removed]

`define PAT_NUM 7
`define IMG_NUM 2

// [course template lines removed]

reg [7:0] seam_v; reg [1023:0] in_f, gold_f; integer OUT_PIX_PACK;

// Ports
// [course template lines removed]
reg [DATA_W-1:0] out_img  [0:5759];
reg [DATA_W-1:0] gold_img [0:5759];

// [course template lines removed]
    .i_seam_num  (seam_v   ),
// [course template lines removed]
initial begin
    if (!$value$plusargs("SEAM=%d", seam_v) || !$value$plusargs("IN=%s", in_f) || !$value$plusargs("GOLD=%s", gold_f)) begin
        $display("STB: need +SEAM +IN +GOLD"); $finish; end
    OUT_PIX_PACK = (188 - seam_v) * 128 / 4;
    $readmemh(in_f,   in_img   );
    $readmemh(gold_f, gold_img );
end

// [course template lines removed]

    // Loop
// [course template lines removed]

    // Loop
// [course template lines removed]
        $display("         Number of seams removed: %0d          ", seam_v);
// [course template lines removed]
        $display("         Number of seams removed: %0d          ", seam_v);
// [course template lines removed]
);
    // Clock
// [course template lines removed]

    // Reset
    initial begin
// [course template lines removed]
    end
endmodule
