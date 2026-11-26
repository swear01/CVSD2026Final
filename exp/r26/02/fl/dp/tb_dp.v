module tb_dp;
    function [8:0] sgx;  input [8:0] d; sgx = {d[8], d[7:0] ^ {8{d[8]}}}; endfunction
    function [8:0] sgx4; input [7:0] a; input [7:0] b; reg [4:0] dl; reg [3:0] h0, h1; reg sg;   // sgx({0,a}-{0,b}) with 4-bit halves
        begin
            dl = {1'b0, a[3:0]} - {1'b0, b[3:0]};
            h0 = a[7:4] - b[7:4];  h1 = a[7:4] - b[7:4] - 4'd1;
            sg = (a[7:4] < b[7:4]) | ((a[7:4] == b[7:4]) & dl[4]);
            sgx4 = {sg, {(dl[4] ? h1 : h0), dl[3:0]} ^ {8{sg}}};
        end
    endfunction
    function [14:0] lsum; input [14:0] m; input [7:0] q; input s; reg [8:0] lo;   // m + q + s (mod 2^15), 8-bit low sum selects m_hi / m_hi + 1
        begin
            lo = {1'b0, m[7:0]} + {1'b0, q} + {8'd0, s};
            lsum = {(lo[8] ? m[14:8] + 7'd1 : m[14:8]), lo[7:0]};
        end
    endfunction
    integer x, y, s, ea, eb; reg [14:0] m; reg [7:0] q; reg [8:0] r1, r2; reg [14:0] l1, l2;
    initial begin
        ea = 0; eb = 0;
        for (x = 0; x < 256; x = x + 1) for (y = 0; y < 256; y = y + 1) begin
            r1 = sgx({1'b0, x[7:0]} - {1'b0, y[7:0]}); r2 = sgx4(x[7:0], y[7:0]);
            if (r1 !== r2) begin ea = ea + 1; if (ea < 10) $display("A MISMATCH %0d %0d %h %h", x, y, r1, r2); end
        end
        $display("DPA sgx pairs 65536 mismatches %0d", ea);
        for (x = 0; x < 32768; x = x + 1) for (y = 0; y < 256; y = y + 1) for (s = 0; s < 2; s = s + 1) begin
            m = x[14:0]; q = y[7:0];
            l1 = m + {7'd0, q} + {14'd0, s[0]}; l2 = lsum(m, q, s[0]);
            if (l1 !== l2) begin eb = eb + 1; if (eb < 10) $display("B MISMATCH %0d %0d %0d %h %h", x, y, s, l1, l2); end
        end
        $display("DPB lsum cases 16777216 (incl. 15-bit wrap) mismatches %0d", eb);
        $finish;
    end
endmodule
