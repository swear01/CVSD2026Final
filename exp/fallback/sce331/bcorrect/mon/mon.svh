    // SCE331 trace: every stage-3 DP result (M and direction per lane) for passes TRP0..TRP1
    integer tq;
    always @(posedge i_clk) if (s3v && p >= `TRP0 && p <= `TRP1) begin
        $write("TR p=%0d lk=%0d wrp=%0d r=%0d k=%0d", p, lk, wrp, s3row, s3k);
        for (tq = 0; tq < 24; tq = tq + 1) $write(" %0d/%0d", bs2[tq], dirr[2*tq +: 2]);
        $write("\n");
    end
