// Internal hazard checks. Each block is compiled only if build.sh finds its signals in the RTL (CHK_* defines), a missing one is printed at build time.
`define T u_SCE
`ifdef HASNODP
 `define NODP `T.nodp
`else
 `define NODP 1'b0
`endif
`ifdef HASFWD   // forward DP in the first pass; its overflow asks for a replay without a wall violation. No false violations there: its scan is never repeated by half
 `define FWDP `T.fwd
 `define OVF `T.ovf
`else
 `define FWDP 1'b0
 `define OVF 1'b0
`endif
`ifdef HASNPP   // first burst of a row that takes two: invisible for the DP
 `define PVX (`T.`PV & ~`T.npp)
`else
 `define PVX `T.`PV
`endif
`define BAD(txt) begin interr = interr + 1; if (interr <= 5) $display("  INT %s, cycle %0d", txt, cyc); end
`ifdef HASJQ   // join reads on their own port request (shared pixel store): slab jqs of row 63 (jqo) or row 64
 `define IRD (`T.iss | `T.jq)
 `define IRA (`T.jq ? {~`T.jqo, {6{`T.jqo}}, `T.jqs} : {`T.irw, `T.isl})
  integer njq = 0; final $display("EVT join_reads_checked %0d", njq);
  always @(negedge clk) if (live & !rst) begin if (`T.jq === 1'b1) njq = njq + 1; if (`T.jq & `T.iss) `BAD("join read and scan read together") if (`T.jq === 1'bx) `BAD("X in jq") end
`else
 `define IRD `T.iss
 `define IRA {`T.irw, `T.isl}
`endif
`ifdef CHK_Q
 `ifdef FLAGQ
  wire [1:0] qf = {`T.fo2, `T.fo1 & ~`T.fo2}, qg = {`T.go2, `T.go1 & ~`T.go2}; wire lf = `T.fpq, lg = `T.gpq;   // fc, gc count a pop one cycle late
 `else
  wire [1:0] qf = `T.fo, qg = `T.go; wire lf = 1'b0, lg = 1'b0;
 `endif
`endif
`ifdef CHK_Q
 `ifdef POPLATE   // a pop beside a read takes its data in the same cycle, any other pop one cycle later
  wire nowf = `T.flt, nowg = `T.glt;
  always @(negedge clk) if (live & !rst) begin
    if (`T.flt & |(`T.rb & `T.fm[`T.frp]) | `T.glt & |(`T.rb & `T.ggr)) `BAD("write beside a read uses a bank of that read")
    if (`T.flt & `T.glt & `T.clash) `BAD("two writes into one bank")
  end
 `else
  wire nowf = `POPNOW, nowg = `POPNOW;
 `endif
`endif
`ifdef CHK_Q   // write-back queues: occupancy, reservations
  always @(negedge clk) if (live & !rst) begin
    if (qf > 2 | qg > 2) `BAD("queue overflow")
    if ((qf == 0 & `T.fpop) | (qg == 0 & `T.gpop)) `BAD("pop of an empty queue")
    if ((qf == 2 & `T.fpush & ~`T.fpop) | (qg == 2 & `T.gpush & ~`T.gpop)) `BAD("push into a full queue")
    if ((`T.st != 0) & ({1'b0, `T.fc} < {1'b0, qf} + {2'd0, lf} | {1'b0, `T.gc} < {1'b0, qg} + {2'd0, lg})) `BAD("queue holds more than was reserved")
    if (`T.inv & (`T.irow[6] ? qg == 2 & ~(`T.gpop & nowg) : qf == 2 & ~(`T.fpop & nowf))) `BAD("input word written into an occupied slot of the queue")
    if (~`T.out & ((qf == 2 & `T.wrf & ~(`T.fpop & nowf)) | (qg == 2 & `T.wrg & ~(`T.gpop & nowg)))) `BAD("slot written while its popped data is still being read")
    if (^{qf, qg, `T.fc, `T.gc, `T.st} === 1'bx) `BAD("X in queue counters / state")
    if (`T.fpush & (`T.ipush & ~`T.irow[6]) & `T.wrf | `T.gpush & (`T.ipush & `T.irow[6]) & `T.wrg) `BAD("input and write-back push together")
  end
`endif
`ifdef CHK_P   // shared queue of 6 entries, written group by group
  integer pe; reg [5:0] pbz;
  always @(negedge clk) if (live & !rst) begin
    if (^{`T.av, `T.busy, `T.alo, `T.st, `T.act} === 1'bx) `BAD("X in queue counters / state")
    for (pe = 0; pe < 6; pe = pe + 1) begin pbz[pe] = |`T.pend[pe]; if (pbz[pe] & ~`T.busy[pe]) `BAD("queue entry with data is marked free")
      if (`T.tpu & `T.alo[pe] & |(`T.left[pe])) `BAD("queue entry overwritten before it was stored")
      if (`IRD & ~`T.out & pbz[pe] & |`T.left[pe] & `T.qa[pe] == `IRA) `BAD("image read while the write of the same word is queued") end
    if (`T.tpu & ~|`T.alo) `BAD("push without a free queue entry")
    if (`T.shift & ~`T.out & (`T.av == 7 ? -1 : int'(`T.av)) + $countones(`T.busy) + $countones(`T.relq) + `T.rlq > 6)   // av may be -1 for a short time: an entry is lent out that becomes free in the next cycle
      `BAD("queue holds more than was reserved")
  end
`endif
`ifdef CHK_W   // wall FIFO (4), edge register
  integer mxw = 0;   // the fill limit is the depth of wf
  always @(negedge clk) if (live & !rst & `T.wfn > mxw) mxw = `T.wfn;
  final $display("MAXWFN %0d", mxw);
  always @(negedge clk) if (live & !rst) begin
    if (`T.wfn > $size(`T.wf) | (`T.wfn == $size(`T.wf) & `T.rv & ~`T.wpop)) `BAD("wall FIFO overflow")
`ifdef EP2     // one waiting edge word per half
    if ((`T.ev & `T.ep[`T.erow[6]] & ~(`T.epop & `T.eh == `T.erow[6])) | (`T.iev & `T.ep[`T.irow[6]] & ~(`T.epop & `T.eh == `T.irow[6]))) `BAD("edge word overwritten before it was stored")
    if (`T.iev & `T.ev & `T.erow[6] == `T.irow[6]) `BAD("two edge records at once")
`else
    if (`T.ep & ~`T.epop & (`T.iev | `T.ev)) `BAD("edge register overwritten before it was stored")
    if (`T.iev & `T.ev & ~`T.cold) `BAD("two edge records at once")
`endif
  end
`endif
`ifdef CHK_R   // image read of an address whose write is still queued or in the pipeline; wall read likewise
  integer q;
  function automatic bit inq(input [9:0] a); inq = (qf != 0 & ~(`T.fpop & nowf) & `T.fa[`T.frp] == a) | (qf[1] & `T.fa[~`T.frp] == a) | (qg != 0 & ~(`T.gpop & nowg) & `T.ga[`T.grp_] == a) | (qg[1] & `T.ga[~`T.grp_] == a); endfunction
  function automatic bit inp(input [9:0] a); inp = (`T.shift | `T.st == 0) & ((`T.v0 & {`T.r0, `T.s0} == a) | (`T.v1 & {`T.r1, `T.s1} == a) | (`T.v2 & {`T.r2, `T.s2} == a) | (`T.v3 & {`T.r3, `T.s3} == a) | (`PVX & ~`T.`PJ & {`T.`PR, `T.`PS} == a)); endfunction
  always @(negedge clk) if (live & !rst & `IRD) begin
    if (inq(`IRA)) `BAD("image read while the write of the same word is queued")
    if (`T.st != 7 & inp(`IRA)) `BAD("image word read twice within the pipeline")
    if (`T.cold & `T.st == 0 & {1'b0, `T.irw, `T.isl} >= {1'b0, `T.irow, `T.islab} & ~`T.indone) `BAD("row read before it was received")
  end
`endif
`ifdef CHK_I   // image SRAM port itself: every read that a macro performs (CEN low, WEN high; scan, join, output pass, whatever asked for it) against every write that is accepted but not yet at the macro
  // per bank: a write counts only for the banks of its mask. Write entries: in the queues, or popped (fpr / gpr: at the macro one edge later). In the output pass the F queue holds read data, no writes
  integer ig; reg [9:0] iaa; integer nprd = 0;
  wire ipf = ~`T.out;
  always @(negedge clk) if (live & !rst) begin
    if (^`T.icen === 1'bx) `BAD("X at CEN of the image SRAM")
    if (~&`T.icen) nprd = nprd + 1;
    for (ig = 0; ig < 24; ig = ig + 1) if (`T.icen[ig / 3] === 1'b0 && `T.iwen[ig / 3] !== 1'b0) begin iaa = `T.ia[ig / 3];
      if (`T.iwen[ig / 3] === 1'bx || ^iaa === 1'bx) `BAD("X at WEN or address of an active image SRAM")
      if (ipf & ((qf != 0 & `T.fm[`T.frp][ig / 3] & `T.fa[`T.frp] == iaa) | (qf[1] & `T.fm[~`T.frp][ig / 3] & `T.fa[~`T.frp] == iaa) | (`T.fpr & `T.fm[`T.frr][ig / 3] & `T.fa[`T.frr] == iaa)
        | (qg != 0 & `T.gm[`T.grp_][ig / 3] & `T.ga[`T.grp_] == iaa) | (qg[1] & `T.gm[~`T.grp_][ig / 3] & `T.ga[~`T.grp_] == iaa) | (`T.gpr & `T.gm[`T.grr][ig / 3] & `T.ga[`T.grr] == iaa)))
        `BAD($sformatf("PORT READ bank %0d row %0d slab %0d while its write is waiting", ig, iaa[9:3], iaa[2:0])) end end
  final $display("PORTRD %0d", nprd);
`endif
`ifdef CHK_W8   // wall memories (U): every accepted write goes into a shadow at once, by the table in top.v (byte places); every read of a macro must find the shadow content already there
  reg [7:0] wsh[3][1024]; bit wsv[3][1024]; integer wg, wb0, wpl, nwr8 = 0, nws8 = 0, neg8 = 0; reg [1:0] iedge = 0; reg [6:0] ierow[2];
  task automatic wput(input integer m, input [9:0] a, input [7:0] d); wsh[m][a] = d; wsv[m][a] = 1; nws8 = nws8 + 1; endtask
  task automatic wrec(input integer k, input [5:0] r, input [15:0] d); integer b; for (b = 2 * k; b < 2 * k + 2; b = b + 1) wput(b % 3, {1'b0, r, 3'(b / 3)}, b[0] ? d[15:8] : d[7:0]); endtask
  always @(negedge clk) if (!live | rst) begin iedge = 0; for (wg = 0; wg < 3; wg = wg + 1) for (wb0 = 0; wb0 < 1024; wb0 = wb0 + 1) wsv[wg][wb0] = 0; end
    else begin
      // reads first: a word is legal if its last accepted write is in the memory
      for (wg = 0; wg < 3; wg = wg + 1) if (`T.wcen[wg] === 1'b0 && `T.wwen[wg] !== 1'b0) begin nwr8 = nwr8 + 1;
        if (^`T.wa[wg] === 1'bx || `T.wwen[wg] === 1'bx) `BAD("X at an active wall SRAM")
        else if (wsv[wg][`T.wa[wg]] && w8mem(wg, `T.wa[wg]) !== wsh[wg][`T.wa[wg]]) `BAD($sformatf("wall macro %0d word %0d read before its write (or a wrong write): %h want %h", wg, `T.wa[wg], w8mem(wg, `T.wa[wg]), wsh[wg][`T.wa[wg]])) end
      // edge words: data register one cycle after the request
      for (wb0 = 0; wb0 < 2; wb0 = wb0 + 1) if (iedge[wb0]) begin for (wg = 0; wg < 3; wg = wg + 1) wput(wg, {1'b1, ierow[wb0][5:0], wb0 ? 3'd0 : 3'd7}, `T.erd[wb0][8*wg +: 8]); end
      iedge = 0; if (`T.iev) begin iedge[`T.irow[6]] = 1; ierow[`T.irow[6]] = `T.irow; end if (`T.ev) begin iedge[`T.erow[6]] = 1; ierow[`T.erow[6]] = `T.erow; end
      if ((`T.ev & `T.ep[`T.erow[6]] & ~(`T.epop & `T.eh == `T.erow[6])) | (`T.iev & `T.ep[`T.irow[6]] & ~(`T.epop & `T.eh == `T.irow[6]))) `BAD("edge word overwritten before it was stored")
      if (`T.iev & `T.ev & `T.erow[6] == `T.irow[6]) `BAD("two edge records at once")
      if (^`T.rv === 1'bx) `BAD("X in the write request of the wall records")
      if (|`T.rv) begin
        if (`T.rh !== `T.rrow[6]) `BAD("wall record: half and row do not agree")
        if (`T.rh) for (wg = 0; wg < 3; wg = wg + 1) wput(wg, {1'b1, `T.rrow[5:0], `T.rsl[0] ? 3'(4 + `T.rsl / 2) : 3'(`T.rsl / 2)}, `T.rec[8*wg +: 8]);
        else begin if (`T.rv[0]) wrec(`T.rsl - 1, `T.rrow[5:0], `T.rec[15:0]); if (`T.rv[1]) wrec(6 + 3 * ((`T.rsl - 1) / 3) + `T.rsl % 3, `T.rrow[5:0], `T.rec[31:16]); end end
    end
  function automatic [7:0] w8mem(input integer m, input [9:0] a); case (m) 0: w8mem = `T.WAL[0].u_wal.mem[a]; 1: w8mem = `T.WAL[1].u_wal.mem[a]; default: w8mem = `T.WAL[2].u_wal.mem[a]; endcase endfunction
  final $display("WALL8 macro reads checked %0d, bytes accepted %0d", nwr8, nws8);
`endif
`ifdef CHK_J   // join reads (pixel store): own request signals jq / jqs / jqo
  wire [9:0] jad = {~`T.jqo, {6{`T.jqo}}, `T.jqs}; integer njr = 0, njs = 0, njf = 0;
  always @(negedge clk) if (live & !rst & `T.jq) begin njr = njr + 1;
    if (inq(jad)) `BAD("join read while the write of the same word is queued")
    if (inp(jad)) `BAD("join read of a word that is still in the pipeline")
    if (`T.seq) begin njs = njs + 1;   // F then G: row 63 of the F window is read again, so every F write must have left the queue before the first join read
      if (qf != 0) `BAD("LAST F WRITES: a forward write is still queued at a join read after F-then-G") end
    else if (qf != 0) njf = njf + 1; end
  final $display("JOINRD %0d, after F-then-G %0d, with a waiting F write to another word %0d", njr, njs, njf);
`endif
`ifdef CHK_S   // two rows of one half: the same slab may re-enter stage 4 only MINGAP cycles later (new M written at stage 7/8, keys at 9/10)
  integer lastf[16], si; initial for (si = 0; si < 16; si = si + 1) lastf[si] = -100;
  always @(negedge clk) if (!live) for (si = 0; si < 16; si = si + 1) lastf[si] = -100;
    else if (`PVX & ~`T.`PJ & `T.st != 7) begin
      if (cyc - lastf[{`T.`PH, `T.`PS}] < `MINGAP) `BAD("rows of one half closer than the DP loop allows")
      lastf[{`T.`PH, `T.`PS}] = cyc; end
`endif

`ifdef CHK_V   // violations: none may be lost, none may come from rows that are still in the pipeline when a replay or the backtrace starts. Statistics: EVT lines
  integer evt[string]; string ek; integer nrep = 0; reg [2:0] pst = 0, pjs = 0; reg pso = 0; reg [3:0] pvi = 0;
  function automatic void hitev(input string k); if (evt.exists(k)) evt[k] = evt[k] + 1; else evt[k] = 1; endfunction
  wire scanrow = (`PVX & ~`T.joinp & ~`T.out) | (`T.u_dp.v4 & ~`T.u_dp.join4) | (`T.u_dp.v5 & ~`T.u_dp.j5) | (`T.u_dp.v6 & ~`T.u_dp.j6) | (`T.u_dp.v7 & ~`T.u_dp.j7) | `T.u_dp.v8 | `T.u_dp.v9 | `T.u_dp.v10 | `T.u_dp.v11;
  integer vb, npass = 0, lastp[4], rrep = 0, rsame = 0, ropp = 0, rfull = 0, rboth = 0, rclash = 0; reg plive = 0; string rim; integer rse;
  function automatic integer kk(input integer k); kk = k > 5 ? 6 : k; endfunction
  always @(negedge clk) begin   // +PEREV: one line of counts per run, to pick images
    if (!live) begin if (plive & $test$plusargs("PEREV")) $display("REV %s %0d replays %0d same %0d other %0d onefull %0d bothfull %0d clash %0d", rim, rse, rrep, rsame, ropp, rfull, rboth, rclash);
      npass = 0; for (vb = 0; vb < 4; vb = vb + 1) lastp[vb] = -1; rrep = 0; rsame = 0; ropp = 0; rfull = 0; rboth = 0; rclash = 0; end
    `ifdef CHK_Q
    else if (`T.st == 1) begin
      if (qf == 2 ^ qg == 2) rfull = rfull + 1; if (qf == 2 & qg == 2) begin rboth = rboth + 1; hitev("both_write_queues_full"); end
      `ifdef CHK_C
      if (qf != 0 & qg != 0 & `T.clash) begin rclash = rclash + 1; hitev(qf == 2 & qg == 2 ? "bank_conflict_both_full" : qf == 2 | qg == 2 ? "bank_conflict_one_full" : "bank_conflict"); end
      `endif
    end
    `endif
    if (live) begin rim = img; rse = seams; end plive = live; end
  always @(negedge clk) begin
    if (live & !rst) begin
      if (`T.st == 5 & pst != 5) npass = npass + 1;
      if (`T.u_dp.v11 & `T.u_dp.bad & `T.clrv) `BAD("wall violation lost (viol is being cleared)")
      if (`T.st == 5 & pst != 5) begin nrep = 0; if (scanrow | `T.viol != 0) `BAD("backtrace starts before all wall checks are done, or with a violation") end
      if (`T.viol != 0 & pvi == 0) hitev($sformatf("viol_seen_at_st%0d_js%0d_dc%0d", `T.st, `T.js, `T.dc));
      if (`T.viol != pvi & pvi != 0 & `T.viol != 0) hitev($sformatf("viol_grows_at_st%0d_js%0d", `T.st, `T.js));
      if (`T.st == 1 & pst != 1 & pst != 5 & ~pso) begin nrep = nrep + 1; pvi = `T.viol;   // still set in this cycle
        if (scanrow) `BAD("replay starts while rows of the last scan are in the DP")
        hitev($sformatf("replay_viol_%b", pvi)); hitev($sformatf("replay_from_st%0d_js%0d", pst, pjs)); hitev($sformatf("replay_no%0d_of_pass", nrep));
        // the same / the other wall of a half violated again k passes later (k > 5 counts as 6): expiry of a sticky window
        for (vb = 0; vb < 4; vb = vb + 1) if (pvi[vb]) begin
          if (nrep == 1) begin if (lastp[vb] >= 0) begin hitev($sformatf("same_wall_after_%0d", kk(npass - lastp[vb]))); rsame = rsame + (npass - lastp[vb] <= 5); end
            if (lastp[vb ^ 1] >= 0) begin hitev($sformatf("other_wall_after_%0d", kk(npass - lastp[vb ^ 1]))); ropp = ropp + (npass - lastp[vb ^ 1] <= 5); end end end
        for (vb = 0; vb < 4; vb = vb + 1) if (pvi[vb]) lastp[vb] = npass; rrep = rrep + 1;
        if (pvi[1:0] != 0) hitev($sformatf("replay_F_window_%b", `T.zmf)); if (pvi[3:2] != 0) hitev($sformatf("replay_G_window_%b", `T.zmg)); end
      if (`T.st == 1 & pso & ~`NODP & pst == 2) hitev("shiftonly_then_both");
      if (`T.v2 & `T.shift & `T.s2 == 7) begin if (`T.ap == 0) hitev("edge_row_loses_column_0"); if (`T.ap == {3'd7, `T.wtop}) hitev("edge_row_loses_the_last_column"); if (`T.ap[7:5] == 7 & `T.ap[4:0] + 1 == `T.wtop) hitev("edge_row_loses_the_last_but_one"); end
      if (`T.st == 1 & `T.wfn > 2) hitev($sformatf("wall_queue_holds_%0d", `T.wfn));
`ifdef VANY
      if ((`T.rpl | (`T.st == 4 & `T.md_)) & `T.vany !== (|`T.viol | `OVF)) `BAD("late copy of the violation flag is wrong when it is used")
`endif
      if (`T.bdone & `T.st != 5) begin hitev($sformatf("trace_done_at_st%0d", `T.st)); if ((`T.st == 3 | `T.st == 4) & (`T.viol != 0 | `OVF)) hitev("trace_done_while_a_replay_is_due"); else if (`T.st == 3 | `T.st == 4) `BAD("the end of a trace comes before the backtrace state and is lost") end
      if (`T.bdone & `T.btgo & `T.st == 5) `BAD("a new trace starts in the cycle in which the old one ends")
`ifdef HASG3
      if (`T.fpr & `T.gpr & |(`T.g3(`T.fm[`T.frr]) & `T.g3m(`T.gm[`T.grr]))) `BAD("F and G write need the same address group")
`endif
      if (`T.dns & `T.st == 1 & pst != 1) hitev("pass_with_a_free_cycle_per_burst");
      `ifdef EP2
      if (&`T.ep) hitev("edge_words_of_both_halves_wait"); if (`T.v1 & `T.v2 & `T.s1 == 7 & `T.s2 == 7) hitev("slab_7_of_both_halves_back_to_back");
      if (`T.wfn > 2 & `T.act != 0 & ~`T.bv & `T.st == 1) hitev("row_start_held_by_the_wall_queue");
      `endif
    end
    pst = live ? `T.st : 0; pjs = `T.js; pvi = live ? `T.viol : 0; pso = live & `NODP; if (!live) nrep = 0; end
  final if (evt.first(ek)) do $display("EVT %s %0d", ek, evt[ek]); while (evt.next(ek));
`ifdef CHK_B   // backtrace: paths traced ahead (best outside column, old seam), windows that stay wide after a violation
  reg pjo = 0, pov = 0; integer nst = 0;
  always @(negedge clk) if (live & !rst) begin
    if (`T.u_bt.start) begin nst = nst + 1;
      hitev(`T.u_bt.match ? (nrep > 0 ? "bt_outside_path_wins_after_replay" : "bt_outside_path_wins") : `T.u_bt.ov ? "bt_outside_path_ready_but_not_used" : `T.u_bt.jo ? "bt_start_during_outside_trace" : `T.u_bt.slow | `T.u_bt.twait ? "bt_start_during_trace_ahead" : "bt_start");
      if (nrep > 0 & `T.u_bt.match) `BAD("outside path from before a replay is used")
      if (`T.u_bt.tclr) hitev(`T.u_bt.ov ? "bt_start_hides_the_clear_of_a_valid_path" : "bt_start_at_the_clear");
      if (nrep > 0 & ~(`T.zmf[`T.ks] | `T.zmg[`T.ks])) hitev("bt_new_best_outside_windows_after_replay");
      if (`T.st != 4 & `T.st != 5) hitev($sformatf("bt_start_at_st%0d", `T.st)); if (`T.viol != 0) hitev("bt_start_with_violation"); if (`T.u_bt.run & ~`T.u_bt.slow) hitev("bt_restart_of_a_running_trace"); end
    if (`T.u_bt.jo & `T.u_bt.dirty) hitev("bt_outside_path_enters_a_window");
    if (`T.u_bt.ov & ~pov) hitev("bt_outside_path_done"); if (pjo & ~`T.u_bt.jo & ~`T.u_bt.ov) hitev("bt_outside_trace_dropped");
    if (`T.u_bt.hit & `T.u_bt.run) hitev(`T.u_bt.slow ? "bt_ahead_meets_older_path" : "bt_real_trace_meets_path_ahead");
    if (`T.st == 5 & `T.bdone & ~`T.btgo) begin hitev($sformatf("bt_starts_in_pass_%0d", nst > 4 ? 5 : nst)); nst = 0;
      if (`T.kpf & (`T.zfk != `T.zf)) hitev($sformatf("sticky_F_adds_zone_%b", `T.zfk & ~`T.zf)); if (`T.kpg & (`T.zgk != `T.zg)) hitev($sformatf("sticky_G_adds_zone_%b", `T.zgk & ~`T.zg));
      if (`T.scf != 0 & ~`T.kpf) hitev("sticky_F_ended_by_a_far_window"); if (`T.scg != 0 & ~`T.kpg) hitev("sticky_G_ended_by_a_far_window"); end
    pjo = `T.u_bt.jo; pov = `T.u_bt.ov; end else nst = 0;
`endif
  // +INJ: extra (false) violations at a random time of the join or the meet, and / or `idle` held low for a while. A false violation only widens the window: outputs and state must not change.
  // pattern of a run: 0 random | 1 one wall again and again | 2 left / right wall of one half in turn | 3 the halves in turn | 4 one wall every 5th pass (sticky window just expired) | 5 all walls | 6 left, then right in the same pass
  integer pat = 0, pn = 0; reg [3:0] pm; integer im = 0, it = 0, idl = 0, ic = 0, npp = 0; reg [3:0] imask; reg [2:0] ipst = 0; reg inj, ifo = 0; initial inj = $test$plusargs("INJ");
  always @(negedge clk) if (inj) begin
    if (!live | rst) begin if (ifo) begin release `T.idle; ifo = 0; end im = 0; npp = 0; pat = $urandom_range(6); pn = 0; pm = 1 << $urandom_range(3); end
    else begin
      if (`T.st == 5) npp = 0;
      if (`T.st == 3 & ipst != 3) begin ic = 0; im = (npp < 2 & ~`FWDP) ? $urandom_range(3) : 0; npp = npp + 1; it = $urandom_range(45); idl = $urandom_range(60); imask = $urandom_range(15, 1);
        if (pat != 0 & npp == 1 & ~`FWDP) begin im[0] = (pat != 4) | (pn % 5 == 0);
          case (pat) 2: pm = {pm[2], pm[3], pm[0], pm[1]}; 3: pm = {pm[1:0], pm[3:2]}; 5: pm = 4'hf; default: ; endcase
          imask = pm; pn = pn + 1; end
        else if (pat != 0) begin im = (pat == 6 & npp == 2) ? 1 : 0; imask = {pm[2], pm[3], pm[0], pm[1]}; end
        if (im[1]) begin force `T.idle = 1'b0; ifo = 1; end end
      else ic = ic + 1;
      if (im[0] & ic >= it & (`T.st == 3 | `T.st == 4) & ~`T.md_) begin   // not in the last cycle of the meet: a real check is over long before, and the RTL looks at viol one cycle late
        // only walls that exist: the zone is in the window and its neighbour is not (2069d01c, 12/23)
        imask = imask & {|(`T.zmg[6:0] & ~`T.zmg[7:1]), |(`T.zmg[7:1] & ~`T.zmg[6:0]), |(`T.zmf[6:0] & ~`T.zmf[7:1]), |(`T.zmf[7:1] & ~`T.zmf[6:0])};
        `T.u_dp.viol = `T.u_dp.viol | imask; im[0] = 0;
        if (imask != 0) begin hitev($sformatf("inject_viol_at_st%0d", `T.st)); hitev("inject_real"); if ((|imask[1:0] & `T.zmf[0] & `T.zmf[7]) | (|imask[3:2] & `T.zmg[0] & `T.zmg[7])) hitev("inject_window_with_both_image_edges"); end
        else hitev("inject_no_wall_nothing_forced"); end
      if (ifo & (ic >= idl | (`T.st != 3 & `T.st != 4))) begin release `T.idle; ifo = 0; if (`T.viol != 0 & (`T.st == 3 | `T.st == 4)) hitev($sformatf("replay_waited_for_idle_st%0d", `T.st)); end
    end
    ipst = live ? `T.st : 0; end
`endif

`ifdef HASST   // the seam that a scan removes (row by row, also in the output pass) against the seam of the model: the first wrong row of a trace. +PATHS prints every wrong row
  integer mp[128], pr, pbad = 0, pnew = 0; string bk;
  always @(negedge clk) if (!live) begin pbad = 0; pnew = 0; end else begin
    if (`T.v2 & `T.shift & model & pass > 0 & stbad == 0) begin
      if (`T.ap !== v_path(`T.r2)) begin pnew = pnew + 1;
        if (pnew == 1 | $test$plusargs("PATHS")) $display("  PATH seam %0d %s row %0d (step %0d from the join): slab %0d lane %0d, want slab %0d lane %0d, cycle %0d   trace: %s", `T.seam, `T.r2[6] ? "G" : "F", `T.r2, `T.r2[6] ? `T.r2 - 64 : 63 - `T.r2, `T.ap[7:5], `T.ap[4:0], v_path(`T.r2) >> 5, v_path(`T.r2) & 31, cyc, bk);
        if (pnew == 1) interr = interr + 1; end end
    else if (`T.st == 5) pnew = 0;
`ifdef CHK_B
    if (`T.u_bt.start) bk = `T.u_bt.match ? "stored outside path" : "real";
    if (`T.u_bt.hit & `T.u_bt.run & ~`T.u_bt.slow) bk = {bk, $sformatf(", %s joins the path traced ahead at burst %0d", `T.u_bt.ch ? "G" : "F", 4 + 2 * `T.u_bt.cn)};
`endif
  end
`endif
