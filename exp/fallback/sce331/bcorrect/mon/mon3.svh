    integer tq3;
    always @(posedge i_clk) if (p == `TRP0 && rdv_d && rdr_d >= 7'd42 && rdr_d <= 7'd46) begin
        $write("RD r=%0d k=%0d th=%0d,%0d,%0d,%0d thq=%0d,%0d,%0d,%0d cq:", rdr_d, rdk_d, th[0], th[1], th[2], th[3], thq[0], thq[1], thq[2], thq[3]);
        for (tq3 = 0; tq3 < 24; tq3 = tq3 + 1) $write(" %0d", cq[tq3]);
        $write(" | fixq: %0d %0d %0d %0d\n", fixq[0], fixq[1], fixq[2], fixq[3]);
    end
    always @(posedge i_clk) if (p == `TRP0 && rotR[0] && ar >= 7'd41 && ar <= 7'd46) $display("ROT ar=%0d tc=%0d,%0d,%0d,%0d thn=%h th=%0d,%0d,%0d,%0d", ar, tc[0], tc[1], tc[2], tc[3], thn, th[0], th[1], th[2], th[3]);
