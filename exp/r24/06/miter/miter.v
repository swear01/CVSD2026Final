module miter;
    `include "tab.vh"
    `include "fn.vh"
    integer x, bad;
    initial begin
        bad = 0;
        for (x = 0; x < 32; x = x + 1) if (r3(x) != x % 3 || r9(x) != x % 9) begin bad = bad + 1; $display("MISMATCH x=%0d r3=%0d r9=%0d", x, r3(x), r9(x)); end
        $display("MITER %s bad=%0d", bad ? "FAIL" : "PASS", bad);
        $finish;
    end
endmodule
