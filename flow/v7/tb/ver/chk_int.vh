// Internal hazard checks. Each block is compiled only if build.sh finds its signals in the RTL (CHK_* defines), a missing one is printed at build time.
`define T u_SCE
`define BAD(txt) begin interr = interr + 1; if (interr <= 5) $display("  INT %s, cycle %0d", txt, cyc); end
`ifdef CHK_Q   // write-back queues: occupancy, reservations
  always @(negedge clk) if (live & !rst) begin
    if (`T.fo > 2 | `T.go > 2) `BAD("queue overflow")
    if ((`T.fo == 0 & `T.fpop) | (`T.go == 0 & `T.gpop)) `BAD("pop of an empty queue")
    if ((`T.fo == 2 & `T.fpush & ~`T.fpop) | (`T.go == 2 & `T.gpush & ~`T.gpop)) `BAD("push into a full queue")
    if ((`T.st != 0) & (`T.fc < `T.fo | `T.gc < `T.go)) `BAD("queue holds more than was reserved")
    if (^{`T.fo, `T.go, `T.fc, `T.gc, `T.st} === 1'bx) `BAD("X in queue counters / state")
    if (`T.fpush & (`T.ipush & ~`T.irow[6]) & `T.wrf | `T.gpush & (`T.ipush & `T.irow[6]) & `T.wrg) `BAD("input and write-back push together")
  end
`endif
`ifdef CHK_W   // wall FIFO (4), edge register
  integer mxw = 0; always @(negedge clk) if (live & !rst & `T.wfn > mxw) mxw = `T.wfn;
  final $display("MAXWFN %0d", mxw);
  always @(negedge clk) if (live & !rst) begin
    if (`T.wfn > 4 | (`T.wfn == 4 & `T.rv & ~`T.wpop)) `BAD("wall FIFO overflow")
    if (`T.ep & ~`T.epop & (`T.iev | `T.ev)) `BAD("edge register overwritten before it was stored")
    if (`T.iev & `T.ev) `BAD("two edge records at once")
  end
`endif
`ifdef CHK_R   // image read of an address whose write is still queued or in the pipeline; wall read likewise
  integer q;
  function automatic bit inq(input [9:0] a); inq = (|`T.fo & `T.fa[`T.frp] == a) | (`T.fo[1] & `T.fa[~`T.frp] == a) | (|`T.go & `T.ga[`T.grp_] == a) | (`T.go[1] & `T.ga[~`T.grp_] == a); endfunction
  function automatic bit inp(input [9:0] a); inp = (`T.shift | `T.st == 0) & ((`T.v0 & {`T.r0, `T.s0} == a) | (`T.v1 & {`T.r1, `T.s1} == a) | (`T.v2 & {`T.r2, `T.s2} == a) | (`T.v3 & {`T.r3, `T.s3} == a) | (`T.v4 & ~`T.join4 & {`T.r4, `T.s4} == a)); endfunction
  always @(negedge clk) if (live & !rst & `T.iss) begin
    if (inq({`T.irw, `T.isl})) `BAD("image read while the write of the same word is queued")
    if (`T.st != 7 & inp({`T.irw, `T.isl})) `BAD("image word read twice within the pipeline")
    if (`T.cold & `T.st == 0 & {1'b0, `T.irw, `T.isl} >= {1'b0, `T.irow, `T.islab} & ~`T.indone) `BAD("row read before it was received")
  end
  always @(negedge clk) if (live & !rst & `T.wrd) begin
    for (q = 0; q < 4; q = q + 1) if (q < `T.wfn && `T.wf[(`T.wfr + q) & 3][33:24] == {`T.r1, `T.wri}) `BAD("wall read while its write is queued")
    if (`T.ep & `T.wri == 0 & `T.era == `T.r1) `BAD("edge read while its write is queued")
  end
`endif
`ifdef CHK_S   // two rows of one half: the same slab may re-enter stage 4 only MINGAP cycles later (new M written at stage 7/8, keys at 9/10)
  integer lastf[16], si; initial for (si = 0; si < 16; si = si + 1) lastf[si] = -100;
  always @(negedge clk) if (!live) for (si = 0; si < 16; si = si + 1) lastf[si] = -100;
    else if (`T.v4 & ~`T.join4 & `T.st != 7) begin
      if (cyc - lastf[{`T.h4, `T.s4}] < `MINGAP) `BAD("rows of one half closer than the DP loop allows")
      lastf[{`T.h4, `T.s4}] = cyc; end
`endif
