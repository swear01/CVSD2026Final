// SCE318 fact observer (read-only): checks the access-pattern assumptions of the
// windowed writer on the ORIGINAL compact63 writer at every accepted S3 group.
module w318_fact;
  integer fires=0, bad_align=0, max_f=0, max_x=0, max_w=0, x_ge_w=0, ol_out=0, dmin=999, dmax=-999, pmin=999, pmax=-999;
  integer misal_nonfire=0, bad_p0=0, lanes=0, skip_fires=0, mir_fires=0;
  always @(posedge testbench.clk) if (testbench.rst === 1'b0 && testbench.u_SCE.u_scan.map_write.i_rst === 1'b0) begin : chk
    integer x, f, w, me, d, p0, ol;
    x = testbench.u_SCE.u_scan.map_write.i_s3_x;
    w = testbench.u_SCE.u_scan.map_write.i_width;
    me = testbench.u_SCE.u_scan.map_write.i_me;
    f = testbench.u_SCE.u_scan.map_write.mirror ? testbench.u_SCE.u_scan.map_write.i_mk : 0;
    if (testbench.u_SCE.u_scan.map_write.i_s3_valid === 1'b1 && testbench.u_SCE.u_scan.map_write.o_s3_ready === 1'b1) begin
      fires++;
      if (testbench.u_SCE.u_scan.map_write.i_skip) skip_fires++;
      if (testbench.u_SCE.u_scan.map_write.mirror) mir_fires++;
      if (x < f || (x-f)%24 != 0 || f > 3) bad_align++;
      if (f > max_f) max_f = f; if (x > max_x) max_x = x; if (w > max_w) max_w = w;
      if (x >= w) x_ge_w++;
      ol = (w-1 < x+23) ? w-1 : x+23; if (ol < x) ol_out++;
      for (int lane=0; lane<24; lane++)
        if (x+lane < w && (!testbench.u_SCE.u_scan.map_write.mirror || x+lane < me)) begin
          lanes++;
          d = int'(testbench.u_SCE.u_scan.map_write.tag_next[lane]) - (x+lane);
          p0 = x+lane+int'(testbench.u_SCE.u_scan.map_write.tag_next[lane]);
          if (d < dmin) dmin = d; if (d > dmax) dmax = d;
          if (p0-2*x < pmin) pmin = p0-2*x; if (p0-2*x > pmax) pmax = p0-2*x;
          if (p0 < 0 || p0 > 383) bad_p0++;
        end
    end else if (x < f || (x-f)%24 != 0) misal_nonfire++;
  end
  final $display("W318F fires=%0d skip=%0d mir=%0d lanes=%0d bad_align=%0d max_f=%0d max_x=%0d max_w=%0d x_ge_w=%0d ol_out=%0d dmin=%0d dmax=%0d p0rel=[%0d,%0d] bad_p0=%0d misal_nonfire=%0d",
                 fires, skip_fires, mir_fires, lanes, bad_align, max_f, max_x, max_w, x_ge_w, ol_out, dmin, dmax, pmin, pmax, bad_p0, misal_nonfire);
endmodule
