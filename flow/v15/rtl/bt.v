// Five rows per pointer read.  Alternate F and G throughout the trace;
// the half issuing now is also the half in stages 1, 3 and 5.  Every
// burst is aligned at a multiple of five *steps from the join*.  Thus
// the bank permutation is constant until we leave the current group.
// FS, FE: slabs behind which / before which a forward window may start / end (stored walls); FM, GM: margins in columns, forward and backward
// Merge predictor. A wall path that has met the seam before the join row violates its wall as soon as the seam moves there, so a window ends where a gap
// that is still open since the first row lies between wall and seam. Output: slabs up to the nearest such gap on both sides of the join column.
module pred(input clk, input [23:0] ug, uf, input ugt, uft, input u, input [2:0] us, input [7:0] pos, input en, output reg [7:0] pf, pg);
    // per slab, from the join ops: x = open gap before the lane of an end wall, y = open gap behind the lane of a start wall
    reg [7:0] xg, yg, xf, yf;
    integer k; reg [23:0] lo;
    always @* for (k = 0; k < 24; k = k + 1) lo[k] = k < pos[4:0];
    always @(posedge clk) if (u) begin xg[us] <= |ug; yg[us] <= |ug[23:1] | ugt; xf[us] <= |uf; yf[us] <= |uf[23:1] | uft; end
    // l, l0: open gap in the slab of the join column between it and a start wall, before the wall; r, rt: the same on the right
    // suffix / prefix ORs: slab a loses if a gap is open between it and the join slab c. nl, nr: of the slabs strictly between; the slab next to a counts with one flag only
    function [7:0] span; input [7:0] x, y; input l, l0, r, rt; input [2:0] c; integer a; reg [7:0] lt, gt; reg sl, sr; begin
        for (a = 0; a < 8; a = a + 1) begin lt[a] = a < c; gt[a] = a > c; end span = 8'hff;
        sl = l; for (a = 7; a >= 0; a = a - 1) begin            // sl: l, or an open gap in a slab b with a + 1 < b < c
            if (a < 7) begin span[a] = span[a] & ~(lt[a] & (sl | (lt[a+1] & (l0 | y[a+1])))); sl = sl | (lt[a+1] & (x[a+1] | y[a+1])); end end
        sr = r; for (a = 0; a < 8; a = a + 1) begin
            if (a > 0) begin span[a] = span[a] & ~(gt[a] & (sr | (gt[a-1] & (rt | x[a-1])))); sr = sr | (gt[a-1] & (x[a-1] | y[a-1])); end end end endfunction
    // the slab of the join column stands still in the pipeline for many cycles before en: one register in this path (en is one cycle later)
    reg [3:0] eg, ef; always @(posedge clk) begin
        eg <= {|(ug[23:1] & lo[23:1]), ug[0] & lo[0], |(ug & ~lo), ugt}; ef <= {|(uf[23:1] & lo[23:1]), uf[0] & lo[0], |(uf & ~lo), uft}; end
    always @(posedge clk) begin
        pg <= {8{en}} & span(xg, yg, eg[3], eg[2], eg[1], eg[0], pos[7:5]);
        pf <= {8{en}} & span(xf, yf, ef[3], ef[2], ef[1], ef[0], pos[7:5]); end
endmodule
module bt #(parameter [7:0] FS = 8'h7e, FE = 8'h7e, parameter integer FM = 5, GM = 8)
         (input [7:0] pf, pg, output reg [7:0] pos, output pok,      // pf, pg: slabs that the predictor adds (0 until it is ready); pos: join column (seam 1: row 63), pok: valid
          input clk, input rst, input start, input [2:0] ks, input [4:0] kl,
          input [1:0] kd, input [39:0] w,
          output [4:0] pcen_n, output [49:0] pa_n, input [39:0] pq,
          output reg done, output reg [2:0] t, output [7:0] zf, zg,       // windows as slab masks: legal at both ends, two slabs or more per piece
          input fstep,
          input cf,      // seam 1, forward pointers in all rows: start = row 127, chain 1 walks down to row 63, then chain 0 starts there
           output [7:0] fpos,
          input gstep, output [7:0] gpos, input gfwd);

    function [4:0] wd;
        input [39:0] widths;
        input [2:0] slab_idx;
        integer i;
        begin
            wd = 0;
            for (i=0;i<8;i=i+1)
                wd = wd | ({5{slab_idx==i[2:0]}} & widths[i*5+:5]);
        end
    endfunction

    genvar b, j;
    // one step from p with the direction decoded; hi: width of the slab, prev_hi: last lane of the slab before; z: lane 0
    function plus1;                                              // l + 1 == hi (mod 32) without a carry chain: l + ~hi == -2
        input [4:0] l, hi; reg [4:0] x, g;
        begin x = l ^ ~hi; g = l & ~hi; plus1 = ~x[0] & (~x[1] == (l[0] | ~hi[0])) & (~x[2] == g[1]) & (~x[3] == g[2]) & (~x[4] == g[3]); end
    endfunction
    function [7:0] mstep;
        input [7:0] p; input [1:0] d; input z; input [4:0] hi, prev_hi;
        reg dn, up, e;
        begin
            e = plus1(p[4:0], hi);
            dn = d[0]; up = ~d[0] & d[1];
            mstep[7:5] = ({3{dn & z}} & (p[7:5] - 3'd1)) | ({3{up & e}} & (p[7:5] + 3'd1)) | ({3{~(dn & z) & ~(up & e)}} & p[7:5]);
            mstep[4:0] = ({5{dn & z}} & prev_hi) | ({5{dn & ~z}} & (p[4:0] - 5'd1)) | ({5{up & ~e}} & (p[4:0] + 5'd1)) | ({5{~dn & ~up}} & p[4:0]);
        end
    endfunction

    function [7:0] move;
        input [7:0] p;
        input [1:0] d;
        input [4:0] hi, prev_hi;
        reg [2:0] s;
        reg [4:0] l;
        begin
            s = p[7:5]; l = p[4:0];
            if (d[0]) move = l==0 ? {s-3'd1,prev_hi} : {s,l-5'd1};
            else if (d[1]) move = l==hi ? {s+3'd1,5'd0} : {s,l+5'd1};
            else move = p;
        end
    endfunction
    // Select the two slab bounds before moving. Rotate the bus rather
    // than inserting a subtract in front of the mux.
    wire [39:0] prev_w = {w[34:0],w[39:35]};
    reg [1:0] kd0;

    // One-hot group and lane within group.
    function [4:0] grp;
        input [4:0] l;
        begin
            grp = {l>=20, l>=15 && l<20, l>=10 && l<15, l>=5 && l<10, l<5};
        end
    endfunction
    function [4:0] slot;
        input [4:0] l;
        integer i;
        begin
            slot = 0;
            for (i=0; i<24; i=i+1) slot[i%5] = slot[i%5] | (l==i[4:0]);
        end
    endfunction
    function [4:0] base;
        input [4:0] g;
        begin
            base = ({5{g[1]}} & 5'd5) | ({5{g[2]}} & 5'd10) |
                   ({5{g[3]}} & 5'd15) | ({5{g[4]}} & 5'd20);
        end
    endfunction
    function [2:0] lane;
        input [4:0] x;
        begin lane = {x[4], x[3]|x[2], x[3]|x[1]}; end
    endfunction

    reg [7:0] join_g;
    reg [2:0] c;
    reg prefer_left;
    reg [7:0] fp,gp;
    reg phase;
    wire [7:0] p = phase ? gp : fp;
    reg prep, init, run, turn;
    reg sf, sg;                                    // no trace runs and phase is 0 / 1: decoded copies for the move path
    wire both;
    always @(posedge clk) begin sf <= ~rst & ~start & phase & ~(run & ~both); sg <= ~rst & ~start & ~phase & ~(run & ~both); end
    reg [2:0] slab [0:1];
    reg [4:0] group_id [0:1], seed [0:1], skip [0:1];
    // front/coming rotate with the request half; n5/n4 likewise
    // rotate with the oldest uncommitted burst of each half.
    reg [3:0] front, coming;
    reg [3:0] n4,n5;
    reg [1:0] final_burst;
    reg v0,v1,v2,v3,v4,v5;
    reg bseen;                                     // 0 from reset until the first burst returns: it is in v4 when bseen rises, so the registers behind stage 4 load real data with v5
    always @(posedge clk) if (rst) bseen <= 1'b0; else if (v3) bseen <= 1'b1;
    reg [4:0] end5, took5, visited5;
    reg left5;
    reg [9:0] dir5;
    wire [2:0] s = slab[turn];
    reg [2:0] s1;
    always @(posedge clk) s1 <= slab[~turn];
    wire [2:0] mvs = (ks & {3{start}}) | ({3{~start}} & ((s1 & {3{run}}) | (gp[7:5] & {3{sg}}) | (fp[7:5] & {3{sf}})));
    wire [4:0] g = group_id[turn];

    // Precompute the bounds and the possible new group on either
    // side before the retire/redirect cycle. MINW=6 guarantees
    // that every slab has at least one full group of five.
    // During replay the same width muxes serve the position mover.
    function [4:0] last_group;
        input [4:0] wid;
        begin last_group = {wid>20,wid>15&&wid<=20,wid>10&&wid<=15,wid<=10,1'b0}; end
    endfunction
    reg [4:0] hi2, prev2;
    reg [4:0] g2, g3, gl5, gr5;
    reg [2:0] s3;
    // A redirect squashes younger bursts. When v5 is valid
    // its group/slab are still the same as at stage 3.
    wire [2:0] s5 = s3;
    wire [4:0] g5 = g3;
    reg [4:0] seed_l5;
    reg cross_r5;
    always @(posedge clk) begin
        hi2 <= wd(w,mvs);          // start: for the step from row 64 to row 63 in the next cycle
        prev2 <= wd(prev_w,mvs);
        g2 <= group_id[turn];
        g3 <= {5{bseen}} & g2;
        s3 <= {3{bseen}} & slab[~turn];
        gl5 <= {5{bseen}} & (g2[0] ? last_group(prev2) : g2>>1);
        gr5 <= {5{bseen}} & (|(g2 & last_group(hi2)) ? 5'd1 : g2<<1);
        cross_r5 <= bseen & |(g2 & last_group(hi2));
        seed_l5 <= {5{bseen}} & (g2[0] ? slot(prev2-5'd1) : 5'b10000);
    end

    // On an exit, discard younger requests and retry the same burst
    // in its new group, skipping the already committed prefix.
    // If the fifth step caused the exit, retry at the next burst.
    reg exited5;
    wire miss = v5 & exited5;
    wire finish = v5 & (n5 == 12) & ~exited5;
    wire [3:0] req = miss ? n5+{3'b0,took5[4]} : front;
    wire [2:0] rty_s = left5 ? (g5[0] ? s5-3'd1 : s5) : (cross_r5 ? s5+3'd1 : s5);   // slab and group of a retry
    wire [4:0] rty_g = left5 ? gl5 : gr5;

    reg hold0, pre2;                               // cf: chain 0 waits for the end of chain 1
    assign pok = ~hold0;
    always @(posedge clk) if (start) pos <= {ks, kl}; else if (pre2) pos <= gp;
    wire issue = run & (miss | ((front < 13) & (turn | ~hold0)));
    assign pcen_n = {5{~issue}};

    // Bank k (for group zero) has distance 5*n+j, reflected for F.
    // Within a burst the top 4 bits are shared up to one carry:
    // rows = {upper, upper+1, five {carry, low[1:0]} fields}.
    // Prepare both the ahead and retry addresses before the redirect.
    function [22:0] rows;
        input [3:0] n;
        input half, down;                          // down: row 127 - distance
        reg [5:0] d;
        reg [2:0] low;
        integer k,offset;
        begin
            d = {n,2'b00}+{2'b00,n};
            rows[22:19] = d[5:2] ^ {4{~half}};
            rows[18:15] = (d[5:2]+4'd1) ^ {4{~half}};
            for(k=0;k<5;k=k+1) begin
                offset = half ? (k+6)%5 : down ? (7-k)%5 : (8-k)%5;
                low = {1'b0,n[1:0]} + offset[2:0];
                rows[3*k+:3] = low ^ {1'b0,{2{~half}}};
            end
        end
    endfunction
    wire [7:0] a3;
    wire up1 = ~turn & ~cf, dn1 = ~turn & cf;      // the half that issues next
    reg [22:0] ahead5,retry5;
    always @(posedge clk) begin
        ahead5 <= start ? rows(0,~cf,cf) : rows(coming,up1,dn1);
        retry5 <= {23{bseen}} & (|a3[4:0] ? rows(n4+4'd1,up1,dn1) : rows(n4,up1,dn1));
    end
    generate for (b=0;b<5;b=b+1) begin: addr           // both addresses side by side, the late miss selects at the end
        reg [2:0] la, lr;
        integer k;
        always @* begin
            la = 0; lr = 0;
            for (k=0;k<5;k=k+1) begin
                la = la | ({3{g[k]}} & ahead5[3*((b+5-k)%5)+:3]);
                lr = lr | ({3{rty_g[k]}} & retry5[3*((b+5-k)%5)+:3]);
            end
        end
        assign pa_n[10*b+:10] = {turn, miss ? {lr[2] ? retry5[18:15] : retry5[22:19],lr[1:0],rty_s} : {la[2] ? ahead5[18:15] : ahead5[22:19],la[1:0],s}};
    end endgenerate

    // Launch G immediately. During that request compute row 63 and
    // select its group, accounting for any boundary crossed by kd.
    // The step is made on the one-hot group and slot of row 64 (hi2, prev2: widths of its slab and of the slab before).
    wire [4:0] jl = join_g[4:0];
    wire xl = group_id[1][0] & seed[1][0], xr = plus1(jl, hi2);     // first, last lane of the slab
    wire [2:0] fs = kd0[0] ? join_g[7:5] - {2'b0,xl} : kd0[1] ? join_g[7:5] + {2'b0,xr} : join_g[7:5];
    wire [4:0] fg = kd0[0] ? (xl ? last_group(prev2) : seed[1][0] ? group_id[1] >> 1 : group_id[1]) :
                    kd0[1] ? (xr ? 5'd1 : seed[1][4] ? group_id[1] << 1 : group_id[1]) : group_id[1];
    wire [4:0] fd = kd0[0] ? (xl ? slot(prev2-5'd1) : {seed[1][0],seed[1][4:1]}) :
                    kd0[1] ? (xr ? 5'd1 : {seed[1][3:0],seed[1][4]}) : seed[1];
    wire       fp12 = kd0[0] ? (xl ? prev2 < 5'd13 : jl < 5'd13) : kd0[1] ? (xr | jl < 5'd11) : jl < 5'd12;
    reg [39:0] q;
    always @(posedge clk) begin
        q <= pq;
        if (start | rst) begin front <= 0; coming <= 0; end
        else if (run) begin
            front <= coming;
            coming <= miss ? (took5[4] ? n5+4'd2 : n5+4'd1) : issue ? front+4'd1 : front;
        end
        // Count committed bursts rather than carrying speculative tags.
        final_burst <= {final_burst[0],req==12};
        if (start | rst) begin n4 <= 0; n5 <= 0; end
        else begin
            n5 <= n4;
            n4 <= (v5 && took5[4]) ? n5+4'd1 : n5;
        end
        if (start) begin
            kd0 <= kd;
            join_g <= {ks,kl};
        end
        if (rst) begin slab[0] <= 0; slab[1] <= 0; group_id[0] <= 0; group_id[1] <= 0; skip[0] <= 0; skip[1] <= 0; seed[0] <= 0; seed[1] <= 0; end
        else if (start) begin
            slab[1] <= ks;
            group_id[1] <= grp(kl);
            seed[1] <= slot(kl);
            skip[0] <= 0; skip[1] <= 0;
        end else if (prep) begin
            c <= fs;
            prefer_left <= fp12;
            slab[0] <= fs;
            group_id[0] <= fg;
            seed[0] <= fd;
        end else if (pre2) begin                   // gp still holds the end of chain 1
            c <= gp[7:5];
            prefer_left <= gp[4:0]<12;
            slab[0] <= gp[7:5];
            group_id[0] <= grp(gp[4:0]);
            seed[0] <= slot(gp[4:0]);
        end else begin
            if (miss) begin
                slab[turn] <= rty_s;
                group_id[turn] <= rty_g;
                seed[turn] <= left5 ? seed_l5 : 5'd1;
                skip[turn] <= took5[4] ? 5'd0 : took5;
            end else if (v5) skip[turn] <= 0;
        end
    end

    // The top registers addresses at edge 0. SRAM samples at edge 1,
    // raw Q captured above at edge 2. Restore chronological order at 3.
    // Force a straight step for each of the two padding
    // slots in burst 12 and any prefix previously consumed on a miss.
    reg [39:0] bytes3;
    wire [4:0] force_u = (v3 ? 5'd0 : skip[turn]) | {final_burst[1],final_burst[1] & ~(cf & turn),3'd0};
    generate for (j=0; j<5; j=j+1) begin: rotate
        reg [4:0] sel;
        for (b=0;b<5;b=b+1) begin: bank
            always @(posedge clk)
                sel[b] <= !force_u[j] && (turn ? (cf ? group_id[1][(b+3+j)%5] : group_id[1][(b+6-j)%5]) :
                                                     group_id[0][(b+2+j)%5]);
        end
        integer k;
        reg [7:0] data;
        always @* begin
            data = 0;
            for (k=0; k<5; k=k+1)
                data = data | ({8{sel[k]}} & q[8*k+:8]);
        end
        always @(posedge clk) bytes3[8*j+:8] <= data;
    end endgenerate

    // {right,left} per lane. Pair codes 6/7 mean (R,U)/(R,R).
    function [3:0] pair_dirs;
        input [2:0] p;
        begin
            case (p)
                0: pair_dirs = 4'b0000;
                1: pair_dirs = 4'b0100;
                2: pair_dirs = 4'b1000;
                3: pair_dirs = 4'b0001;
                4: pair_dirs = 4'b0101;
                5: pair_dirs = 4'b1001;
                6: pair_dirs = 4'b0010;
                default: pair_dirs = 4'b1010;
            endcase
        end
    endfunction
    // Decode all possible lane routes in parallel. An exit produces
    // an all-zero token; masked (skipped) steps route straight ahead.
    function [14:0] routes;
        input [7:0] data;
        reg [9:0] d;
        integer i;
        begin
            d = {data[7:6],pair_dirs(data[5:3]),pair_dirs(data[2:0])};
            for (i=0;i<5;i=i+1) begin
                routes[i] = ~|d[2*i+:2];
                routes[i+5] = d[2*i];
                routes[i+10] = d[2*i+1];
            end
        end
    endfunction
    function [7:0] walk;
        input [4:0] x;
        input [14:0] d;
        input [4:0] valid;
        reg [4:0] l,r;
        begin
            l = d[9:5] & x;
            r = d[14:10] & x;
            walk = {l[0],|r,|l,(x & d[4:0]) | (l>>1) | ((r<<1)&valid)};
        end
    endfunction
    reg [4:0] valid3,seed3;
    reg first3;
    always @(posedge clk) begin
        seed3 <= seed[~turn];
        first3 <= ~v4;
    end
    generate for (j=0;j<5;j=j+1) begin: live
        reg ok;
        integer i;
        always @* begin
            ok = 0;
            for(i=0;i<5;i=i+1) ok = ok | (g2[i] && {27'd0,hi2}>i*5+j);
        end
        always @(posedge clk) valid3[j] <= ok;
    end endgenerate
    // The two walk stages execute 2 + 3 steps. The next burst
    // of this half consumes the result directly, with no queue.
    wire [4:0] x0 = first3 ? seed3 : end5;
    wire [7:0] a0 = walk(x0,routes(bytes3[7:0]),valid3);
    wire [7:0] a1 = walk(a0[4:0],routes(bytes3[15:8]),valid3);
    reg [4:0] x2,visited4,valid4;
    reg [1:0] took4;
    reg [3:0] dir4;
    reg left4;
    reg [14:0] r2; reg [7:0] byte3;
    reg [7:0] byte4;
    wire [7:0] a2 = walk(x2,r2,valid4);
    assign a3 = walk(a2[4:0],routes(byte3),valid4);
    wire [7:0] a4 = walk(a3[4:0],routes(byte4),valid4);
    always @(posedge clk) begin
        x2 <= a1[4:0]; visited4 <= x0 | a0[4:0]; valid4 <= valid3;
        took4 <= {|a0[4:0], |x0};
        dir4 <= {a1[6:5],a0[6:5]};
        left4 <= a1[7] | a0[7];
        r2 <= routes(bytes3[23:16]);
        byte3 <= bytes3[31:24];
        byte4 <= bytes3[39:32];

        end5 <= a4[4:0];
        exited5 <= bseen & ~|a4[4:0];
        visited5 <= visited4 | x2 | a2[4:0] | a3[4:0];
        left5 <= bseen & (left4 | a2[7] | a3[7] | a4[7]);
        took5 <= {5{bseen}} & {|a3[4:0], |a2[4:0], |x2, took4};
        dir5 <= {a4[6:5],a3[6:5],a2[6:5],dir4};
    end

    reg [1:0] complete;
    assign both = finish & complete[~turn];
    reg plan1, late, nc;                           // nc: no slab in both windows can lose the pixel; then the windows are joined to t, one cycle later
    wire [7:0] common;
    always @(posedge clk) begin
        if (rst | start) begin
            prep <= start & ~rst; init <= 0; run <= start & ~rst;
            turn <= 1; complete <= 0;
            v0 <= 0; v1 <= 0; v2 <= 0; v3 <= 0; v4 <= 0; v5 <= 0;
            hold0 <= cf; pre2 <= 0;
            plan1 <= 0; done <= 0; late <= 0;
        end else begin
            prep <= 0; init <= prep;
            pre2 <= finish & turn & hold0; if (pre2) hold0 <= 0;
            if (run) begin
                turn <= ~turn;
                if (finish) complete[turn] <= 1;
                if (both) run <= 0;
            end
            v0 <= issue; v1 <= v0; v2 <= v1 & ~miss;
            v3 <= v2; v4 <= v3 & ~miss; v5 <= v4;
            plan1 <= both; done <= (both & |common) | late; late <= both & ~|common;
        end
    end

    // One two-bit direction per edge of the seam. A retry preserves the committed prefix;
    // step masking and token extinction make prefix and suffix
    // bitwise disjoint, so they can simply be ORed.
    reg [9:0] partial [0:1];
    wire [9:0] merged = partial[turn] | dir5;
    always @(posedge clk) begin
        if (start) begin partial[0]<=0; partial[1]<=0; end
        else if (v5) partial[turn] <= took5[4] ? 10'd0 : merged;
    end
    // Two rings of thirteen words of five steps, word 0 written last. A trace pushes thirteen bursts, so nothing
    // of an older trace is left. The working word of a half holds the directions of its next steps, the next one lowest;
    // it starts with the last burst, whose first two slots are padding. Newest first: the next word is word 1, and twelve
    // turns bring the one after it there; five steps take at least 30 cycles. A G replay that starts at the join takes the
    // oldest word first: word 12, one turn per word.
    reg [129:0] path0, path1;
    reg forward;
    wire push = v5 & took5[4];
    wire [9:0] rev = {merged[1:0],merged[3:2],merged[5:4],merged[7:6],merged[9:8]};
    reg [9:0] word_f, word_g; reg [2:0] left_f, left_g; reg [3:0] rot_f, rot_g;      // working word, steps left in it, turns to go
    reg gfin;                                      // G trace ended: a top-to-bottom replay starts at the join (gfwd is valid long before)
    function [9:0] pairs; input [9:0] x; pairs = {x[1:0],x[3:2],x[5:4],x[7:6],x[9:8]}; endfunction
    wire last_f = left_f == 3'd1, last_g = left_g == 3'd1;
    wire oldest = gfin & (gfwd | cf);
    always @(posedge clk) begin
        if ((push & ~turn) | rot_f != 0) path0 <= {path0[119:0], (push & ~turn) ? rev : path0[129:120]};
        if ((push &  turn) | rot_g != 0) path1 <= {path1[119:0], (push &  turn) ? rev : path1[129:120]};
        if (rst) word_f <= 10'd0;
        else if (push & ~turn) begin word_f <= {4'd0,rev[9:4]}; left_f <= 3'd3; end
        else if (fstep) begin word_f <= last_f ? path0[19:10] : word_f >> 2; left_f <= last_f ? 3'd5 : left_f - 3'd1; end
        if (rst) word_g <= 10'd0;
        else if (oldest | (gstep & last_g)) begin word_g <= (oldest | forward) ? pairs(path1[129:120]) : path1[19:10]; left_g <= 3'd5; end
        else if (push & turn) begin word_g <= {4'd0,rev[9:4]}; left_g <= 3'd3; end
        else if (gstep) begin word_g <= word_g >> 2; left_g <= left_g - 3'd1; end
        if (rst | start) begin rot_f <= 0; rot_g <= 0; end
        else begin
            rot_f <= (fstep & last_f) ? 4'd12 : (rot_f != 0) ? rot_f - 4'd1 : 4'd0;
            rot_g <= oldest ? 4'd1 : (gstep & last_g) ? (forward ? 4'd1 : 4'd12) : (rot_g != 0) ? rot_g - 4'd1 : 4'd0;
        end
    end

    // The two replay streams share the move datapath, alternating
    // between them unconditionally. The next position is ready within four
    // clocks even if an incoming step just missed its turn.
    // After done, positions change on a step;
    // the next positions are prepared continuously between steps.
    assign fpos = fp;
    assign gpos = gp;
    reg [7:0] pos1,next2,held;
    // direction of the half whose position is in pos1; while a trace runs it is 0 and nobody uses next2 (hi2 and prev2 serve the trace then)
    reg z1;
    wire [1:0] mvd = ({2{sg}} & {word_f[0],word_f[1]}) | ({2{sf & forward}} & word_g[1:0]) | ({2{sf & ~forward}} & {word_g[0],word_g[1]});
    // With two clocks of latency the live value belongs to phase,
    // while held retains the other half's next position.
    wire [7:0] advance = next2;
    wire [7:0] nf = phase ? held : advance;
    wire [7:0] ng = phase ? advance : held;
    wire [7:0] final_pos = {s5,base(g5)+{2'b0,lane(end5)}};
    always @(posedge clk) begin
        if (start | rst) phase <= 0;
        else phase <= ~phase;
        pos1 <= p; z1 <= p[4:0] == 5'd0;
        next2 <= mstep(pos1,mvd,z1,hi2,prev2-5'd1);
        held <= advance;

        gfin <= finish & turn & ~start;
        if (rst) begin fp <= 0; gp <= 0; forward <= 1'b0; end
        else begin
        if (finish && !turn) begin fp <= final_pos; end
        else if (fstep) begin fp <= nf; end
        if (finish && turn) begin
            gp <= final_pos; forward <= 0;
        end else if (gfin) begin
            if (gfwd | cf) begin gp <= join_g; forward <= 1; end
        end else if (gstep) begin
            gp <= ng;
        end
        end
    end

    // Accumulate the zones touched and their margins. The walk is
    // contiguous, so any interior margin is already in the span.
    // Margin: GM columns for G, FM for F (F is in the stage before v5 while turn is 1).
    reg [4:0] near_lo,near_hi; reg at_end4; wire [4:0] at_end = {at_end4, ~valid3[4:1]};   // column j is at the end (or outside): no valid column j + 1
    generate for (j=0; j<5; j=j+1) begin: margin
        integer i;
        reg ml,mr;
        always @* begin
            ml=0; mr=0;
            for(i=0;i<5;i=i+1) begin
                ml=ml | (g2[i] && ((5*i+j<FM+2 && turn) || (5*i+j<GM+2 && ~turn)));
                mr=mr | (g2[i] && ((5*i+j+FM+3>hi2 && turn) || (5*i+j+GM+3>hi2 && ~turn)));
            end
        end
        always @(posedge clk) begin
            near_lo[j] <= ml;
            near_hi[j] <= mr;
        end
    end endgenerate
    integer ie; reg me4;
    always @* begin me4 = 0; for (ie = 0; ie < 5; ie = ie + 1) me4 = me4 | (g2[ie] && 5*ie+5>=hi2); end
    always @(posedge clk) at_end4 <= me4;
    // Windows. Forward: any run of two slabs or more is legal, so the slabs are collected as they are and pair() closes them at the end. Backward: whole zones.
    function [7:0] zone; input [7:0] m; zone = {{2{|m[7:6]}}, {2{|m[5:4]}}, {2{|m[3:2]}}, {2{|m[1:0]}}}; endfunction
    // one forward slab between two walls: the slab behind it is added (the last slab: the one before)
    function [7:0] pair; input [7:0] m; pair = m | ((m & ~(m << 1) & ~(m >> 1) & 8'h7f) << 1) | ((m & 8'h80) >> 1); endfunction
    wire full = (s5==0 && g5[0] && visited5[0]) ||
                (s5==7 && |(at_end & visited5));
    wire [7:0] sn1 = 8'b1 << slab[~turn];          // slab of the next cycle
    reg [7:0] own, lft, rgt, reach, reach1;        // of slab s5: its window part, the ones of its neighbours; slabs j that are within the queue depth of it; that need one write
    integer iw;
    always @(posedge clk) begin                    // the next cycle belongs to the other half
        own <= turn ? sn1 : zone(sn1); lft <= turn ? sn1 >> 1 : zone(sn1 >> 1); rgt <= turn ? sn1 << 1 : zone(sn1 << 1);
        for (iw=0;iw<8;iw=iw+1) begin reach[iw] <= |(sn1 & ((iw==0) ? 8'h07 : (8'h0f << (iw-1)))); reach1[iw] <= |(sn1 & (8'h03 << iw)); end
    end
    wire [7:0] extend_z = own | ({8{full}} & (turn ? 8'hc3 : 8'h81)) | ({8{|(near_lo & visited5)}} & lft) | ({8{|(near_hi & visited5)}} & rgt);
    reg [7:0] within_qd, within_1;
    reg [7:0] zm [0:1];                             // legal windows of the two halves
    always @(posedge clk) begin
        if (init) begin
            within_qd <= 8'hff; within_1 <= 8'hff; zm[0] <= 0; zm[1] <= 0;
        end else if (v5) begin
            within_qd <= within_qd & reach; within_1 <= within_1 & reach1;
        end
        // the predictor's slabs come once in a trace, always before its end
        if (~init) begin zm[0] <= zm[0] | pf | ({8{v5 & ~turn}} & extend_z); zm[1] <= zm[1] | zone(pg) | ({8{v5 & turn}} & extend_z); end
    end

    // TPOL=1. A slab j is within queue depth of the whole seam iff
    // every visited slab lies in [j-1,j+2]. Try both windows, then
    // distance alone, then all eligible slabs (rows that write three or more slabs).
    reg [7:0] eligible;
    wire [7:0] close, single;
    // Include the retiring burst so only the priority choice and
    // final bridge are left after the endpoint has been captured.
    wire [7:0] zcommon = (zm[0] | (turn ? 8'd0 : own)) &       // its slab only, not its margins: a smaller choice for t, never a wrong one
                         (zm[1] | (turn ? own : 8'd0));
    generate for (j=0; j<8; j=j+1) begin: allowed
        always @(posedge clk) eligible[j] <= w[5*j+:5] > 6;
        assign close[j] = eligible[j] & within_qd[j] & reach[j];
        assign common[j] = close[j] & zcommon[j];
        assign single[j] = common[j] & within_1[j] & reach1[j];
    end endgenerate
    reg [7:0] candidates;
    always @(posedge clk)
        if (both) begin
            nc <= ~|common;
            candidates <= |single ? single : |common ? common : |close ? close : eligible;
        end

    // Priority around row 63's slab c: c,c-1,c+1,c-2,c+2,... .
    // The lower slab wins ties, so b<j beats j exactly when c
    // is at or below their midpoint. Swap c and c-1 below HL.
    wire [7:0] win;
    generate for (j=0;j<8;j=j+1) begin: pref
        wire [7:0] better;
        for (b=0;b<8;b=b+1) begin: other
            localparam [2:0] mid = (b+j)/2;
            if (b==j) begin: self
                assign better[b] = 0;
            end else if (b<j) begin: lower
                assign better[b] = c<=mid || (j==b+1 && c==j && prefer_left);
            end else begin: higher
                assign better[b] = c>mid && !(b==j+1 && c==b && prefer_left);
            end
        end
        assign win[j] = candidates[j] & ~|(candidates & better);
    end endgenerate
    // t in both windows: nothing to join. Else all slabs from the join slab to t are added.
    function [7:0] br; input [2:0] a, b; integer i; for (i=0;i<8;i=i+1) br[i] = (i >= a && i <= b) || (i <= a && i >= b); endfunction
    wire [2:0] chosen = {|win[7:4],|(win & 8'hcc),|(win & 8'haa)};
    always @(posedge clk)
        if (rst) t <= 3'd0; else if (plan1) t <= chosen;
    assign zf = pair(zm[0] | ({8{nc}} & br(c, t)));
    assign zg = zm[1] | ({8{nc}} & zone(br(join_g[7:5], t)));
`ifdef DBG
    reg don; initial don = 1'b0; always @(posedge clk) if (rst) don <= 1'b1;
    integer nnc = 0, npl = 0; wire [7:0] zfb = pair(zm[0] | br(c, chosen)), zgb = zm[1] | zone(br(join_g[7:5], chosen));
    always @(posedge clk) if (don & ~rst & done) begin npl = npl + 1; if (nc) nnc = nnc + 1; if (plan1 & (nc | zf !== zfb | zg !== zgb)) begin $display("PORTCHK OVERFLOW plan: F %b G %b, joined to t %b %b at %0t", zf, zg, zfb, zgb, $time); $finish; end end
    final $display("PLAN traces %0d, without a common slab %0d", npl, nnc);
`endif
endmodule
