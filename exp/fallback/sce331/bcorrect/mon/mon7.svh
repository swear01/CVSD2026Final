    integer c7 = 0;
    always @(posedge i_clk) if ((orp || orl || ovf_go) && c7 < 60 && $time > 64'd`T7) begin c7 = c7 + 1;
        $display("O7 p=%0d si=%0d t=%0d s3row=%0d s3k=%0d pwr=%0d orl=%0d orv=%0d orp=%0d go=%0d ovrow=%0d ovrow2=%0d rd=%0d rdk=%0d hk=%0d wr=%0d wra=%0d wx=%0d dmM=%0d icen=%h st=%0d @%0t", p, si, t, s3row, s3k, pwr, orl, orv, orp, ovf_go, ovrow, ovrow2, img_rd, rd_k, hk, dp_wr, wra[2:0], wx, dmM, icen_c[23:20], st, $time); end
