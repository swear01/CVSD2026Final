    // SCE331 trace 2: threshold pipeline around the start of passes TRP0..TRP1
    integer tcy; initial tcy = 0;
    always @(posedge i_clk) begin
        if (pa) tcy = 0; else tcy = tcy + 1;
        if (p >= `TRP0 && p <= `TRP1 && tcy < 24)
            $display("TP p=%0d lk=%0d cy=%0d pa=%0d prep_d=%0d xr=%0d rot=%0d ar=%0d t=%0d si=%0d tc=%0d,%0d,%0d,%0d hs2=%h thn=%h thref=%h thfx=%0d th=%0d,%0d", p, lk, tcy, pa, prep_d, xr, rotR[0], ar, t, si,
                tc[0], tc[1], tc[2], tc[3], hs[2], thn, thref, thfx, th[0], th[1]);
    end
