// Group-collision monitor (extra top module; hierarchical refs only, RTL untouched).
// Per cycle and per 4-lane word j (0..5): pw reads chunk e if tsR[7e+j] (consumer qualified by fd || S_OUT), the stream
// write-back reads chunk k if wpR[6k+j] (consumer qualified by the write-valid of the SRAM D cycle). Groups: {0-3},{4-5},{6-7}.
// Counters: wv = cycles with a valid write-back read; pv = cycles with a qualified pw read; both = cycles with both;
// col_w = same group in the same word (the case that needs a cycle); col_c = same group anywhere (chunk-granular sharing);
// colU = collision of a valid write with the UNqualified tsR (no qualifier needed on the pw side if 0).
module gc;
  integer wv, pv, both, col_w, col_c, colU, bothU, colF, bothF, j, e, k;
  reg wval_q, wval; reg [5:0] pwg [0:2]; reg [5:0] wdg [0:2]; reg [5:0] pwgU [0:2]; reg [5:0] pwgF [0:2];
  function integer grp(input integer c); grp = (c < 4) ? 0 : (c < 6) ? 1 : 2; endfunction
  initial begin wv = 0; pv = 0; both = 0; col_w = 0; col_c = 0; colU = 0; bothU = 0; colF = 0; bothF = 0; wval_q = 0; end
  always @(posedge testbench.clk) begin
    // write-valid in the SRAM D cycle = (dp_wr && !img_rd && !finR[6]) of the previous cycle (the branch of idat_c / ia_c that selects wdat)
    wval = wval_q;
    wval_q <= testbench.u_SCE.fwr && !testbench.u_SCE.frd && !testbench.u_SCE.finR[6];
    if (testbench.rst === 1'b0) begin
      for (j = 0; j < 3; j = j + 1) begin pwg[j] = 0; wdg[j] = 0; pwgU[j] = 0; pwgF[j] = 0; end
      for (j = 0; j < 6; j = j + 1)
        for (e = 0; e < 8; e = e + 1) begin
          if (testbench.u_SCE.tsR[7*e + j] === 1'b1) pwgU[grp(e)][j] = 1;
          if ((testbench.u_SCE.fv === 1'b1 || testbench.u_SCE.so[5] === 1'b1) && testbench.u_SCE.tsR[7*e + j] === 1'b1) pwgF[grp(e)][j] = 1;
          if ((testbench.u_SCE.fd === 1'b1 || testbench.u_SCE.so[5] === 1'b1) && testbench.u_SCE.tsR[7*e + j] === 1'b1) pwg[grp(e)][j] = 1;
          if (wval === 1'b1 && testbench.u_SCE.wpR[6*e + j] === 1'b1) wdg[grp(e)][j] = 1;
        end
      if (wval === 1'b1) wv = wv + 1;
      if (|{pwg[0], pwg[1], pwg[2]}) pv = pv + 1;
      if (wval === 1'b1 && |{pwg[0], pwg[1], pwg[2]}) both = both + 1;
      if (wval === 1'b1 && |{pwgU[0], pwgU[1], pwgU[2]}) bothU = bothU + 1;
      if (wval === 1'b1 && |{pwgF[0], pwgF[1], pwgF[2]}) bothF = bothF + 1;
      for (k = 0; k < 3; k = k + 1) begin
        if ((pwgF[k] & wdg[k]) != 0) colF = colF + 1;
        if ((pwg[k] & wdg[k]) != 0) col_w = col_w + 1;
        if ((pwgU[k] & wdg[k]) != 0) colU = colU + 1;
        if (|pwg[k] && |wdg[k]) col_c = col_c + 1;
      end
    end
  end
  initial begin
    wait (testbench.out_end === 1'b1);
    $display("GC wv=%0d pv=%0d both=%0d col_word=%0d col_chunk=%0d bothU=%0d colU_word=%0d bothF=%0d colF_word=%0d", wv, pv, both, col_w, col_c, bothU, colU, bothF, colF);
  end
endmodule
