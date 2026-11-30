    always @(posedge i_clk) if (p == `TRP0 && si >= 50 && si <= 53)
        $display("OV st=%0d si=%0d t=%0d s3v=%0d s3row=%0d s3k=%0d orl=%0d orv=%0d ovrow=%0d go=%0d rd=%0d rdk=%0d hk=%0d wr=%0d wra=%0d wx=%0d fin6=%0d icen2023=%h wrp=%0d nR=%0d nC=%0d", st, si, t, s3v, s3row, s3k, orl, orv, ovrow, ovf_go, img_rd, rd_k, hk, dp_wr, wra[2:0], wx, finR[6], icen_c[23:20], wrp, nR, nC);
