// slow behavioural stand-in for rtl/bt.v (simulation only)
module bt(input clk, input rst, input start, input [2:0] ks, input [4:0] kl, input [1:0] kd, input [39:0] w,
          output reg [4:0] pcen_n, output reg [49:0] pa_n, input [39:0] pq,
          output reg done, output reg [2:0] t, output reg [3:0] zf, output reg [3:0] zg, output reg so,
          input fstep, output [7:0] fpos, input gstep, output [7:0] gpos, input gfwd);
    reg [7:0] d [0:127]; reg [6:0] fi, gi, row; reg [2:0] ph; reg run, half; reg [7:0] cur; reg [39:0] q;
    integer i, h, s, c, f, rd, smin, smax, hs, cand; reg [7:0] lo [0:1]; reg [7:0] hi [0:1]; reg full; reg fnd; integer a, b, za, zb;
    function [4:0] wd; input [2:0] x; wd = w[5*x +: 5]; endfunction
    function [7:0] mvp; input [7:0] p; input [1:0] o; mvp = o == 1 ? (p[4:0] == 0 ? {p[7:5] - 3'd1, wd(p[7:5] - 3'd1) - 5'd1} : p - 8'd1) : o == 2 ? (p[4:0] == wd(p[7:5]) - 5'd1 ? {p[7:5] + 3'd1, 5'd0} : p + 8'd1) : p; endfunction
    wire [2:0] g = cur[4:0] / 5; wire [2:0] m = cur[4:0] % 5; wire [2:0] bk = (g + row) % 5;
    wire [7:0] by = q[8*bk +: 8]; wire [2:0] pr = m < 2 ? by[2:0] : by[5:3];
    wire [1:0] pa = pr < 3 ? 0 : pr < 6 ? 1 : 2; wire [1:0] pb = pr < 3 ? pr : pr < 6 ? pr - 3 : (pr == 7 ? 2 : 0);
    wire [1:0] o = m == 4 ? by[7:6] : m[0] ? pb : pa;
    always @* begin pcen_n = 5'h1f; pa_n = {5{row, cur[7:5]}}; if (run & ph == 0) pcen_n = 0; end
    always @(posedge clk) begin done <= 0; q <= pq;
        if (rst) run <= 0;
        else if (start) begin run <= 1; ph <= 0; half <= 0; d[64] <= {ks, kl}; cur <= mvp({ks, kl}, kd); d[63] <= mvp({ks, kl}, kd); row <= 63; end
        else if (run) begin ph <= ph == 4 ? 0 : ph + 1;
            if (ph == 4) begin
                if (!half) begin d[row-1] <= mvp(cur, o); cur <= mvp(cur, o); row <= row - 1; if (row == 1) begin half <= 1; row <= 64; cur <= d[64]; end end
                else begin d[row+1] <= mvp(cur, o); cur <= mvp(cur, o); row <= row + 1; if (row == 126) begin run <= 0; ph <= 7; end end
            end end
        else if (ph == 7) begin ph <= 0; done <= 1; fi <= 0; gi <= 127;
            for (h = 0; h < 2; h = h + 1) begin lo[h] = 255; hi[h] = 0; for (i = 64*h; i < 64*h+64; i = i + 1) begin if (d[i] < lo[h]) lo[h] = d[i]; if (d[i] > hi[h]) hi[h] = d[i]; end
                full = lo[h] == 0 | (hi[h][7:5] == 7 & hi[h][4:0] >= wd(7) - 2); a = lo[h][7:6]; b = hi[h][7:6];
                if (a > 0 & !lo[h][5] & lo[h][4:0] < 14) a = a - 1; if (b < 3 & hi[h][5] & hi[h][4:0] + 15 > wd(hi[h][7:5])) b = b + 1;
                if (h == 0) zf = (((2 << b) - 1) & ~((1 << a) - 1)) | (full ? 9 : 0); else zg = (((2 << b) - 1) & ~((1 << a) - 1)) | (full ? 9 : 0); end
            smin = lo[0][7:5] < lo[1][7:5] ? lo[0][7:5] : lo[1][7:5]; smax = hi[0][7:5] > hi[1][7:5] ? hi[0][7:5] : hi[1][7:5];
            c = d[63][7:5]; f = d[63][4:0] < 12; fnd = 0;
            for (rd = 0; rd < 3; rd = rd + 1) for (i = 0; i < 15; i = i + 1) if (!fnd) begin
                case (i) 0: s = f ? c - 1 : c; 1: s = f ? c : c - 1; default: s = i[0] ? c - (i + 1) / 2 : c + i / 2; endcase
                if (s >= 0 & s < 8) if (wd(s) > 6 & (rd == 2 | (s >= smax - 2 & s <= smin + 1)) & (rd > 0 | ((zf & zg) >> (s / 2)) & 1)) begin fnd = 1; t = s; end end
            for (h = 0; h < 2; h = h + 1) begin a = lo[h][7:6]; b = hi[h][7:6]; if (t / 2 < a) a = t / 2; if (t / 2 > b) b = t / 2;
                if (h == 0) zf = zf | (((2 << b) - 1) & ~((1 << a) - 1)); else zg = zg | (((2 << b) - 1) & ~((1 << a) - 1)); end
            so = 0; for (i = 0; i < 128; i = i + 1) if ((d[i][7:5] <= t ? t - d[i][7:5] + 1 : d[i][7:5] - t) > 2) so = 1;
        end
        if (fstep) fi <= fi + 1; if (gstep) gi <= gfwd ? gi + 1 : gi - 1;
        if (gfwd & done) gi <= 64;
    end
    assign fpos = d[fi]; assign gpos = d[gi];
endmodule
