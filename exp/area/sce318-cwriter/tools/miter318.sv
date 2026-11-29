module miter;
  logic clk=0, rst=1, cancel=0, s3v=0, skip=0, wideb=0, mir=0, last=0;
  logic [6:0] row; logic [7:0] x, width, lseed, anchor, mk, mseed; logic [47:0] dirs;
  logic [1:0] mesel; logic [69:0] mcount; logic [23:0] grant_a, grant_b;
  wire ra, rb, qa, qb, da, db; wire [2:0] ba, bb; wire [7:0] aa, ab, fa, fb, ha, hb;
  wire [23:0] va, vb; wire [239:0] wa, wb; wire [191:0] xa, xb; wire [191:0] ta, tb; wire [31:0] la, lb;
  old_compact63_write #(24) A(clk,rst,cancel,s3v,ra,row,x,width,dirs,skip,lseed,anchor,aa,va,wa,xa,grant_a,qa,da,ba,ta,fa,wideb,mir,mk,mseed,mesel,mcount,ha,la,last);
  sce255_compact63_write #(24) B(clk,rst,cancel,s3v,rb,row,x,width,dirs,skip,lseed,anchor,ab,vb,wb,xb,grant_b,qb,db,bb,tb,fb,wideb,mir,mk,mseed,mesel,mcount,hb,lb,last);
  int errs=0, cyc=0, nvalid=0, ngrant=0, ndone=0; int seed; int tw; int xs;
  always #5 clk=~clk;
  task automatic drive();
    int r=$urandom%100;
    rst = ($urandom%2000==0); cancel = ($urandom%3000==0);
    s3v = $urandom%4!=0;
    if ($urandom%3==0) row = {3'($urandom), 4'd0}; else row = 7'($urandom);
    if ($urandom%5==0) begin tw = $urandom%256; end
    width = tw[7:0];
    xs = $urandom%10;
    x = xs<6 ? 8'(24*($urandom%9)) : xs==6 ? 8'(skip ? (wideb?120:96) : mir ? mk : 0) : 8'($urandom);
    if ($urandom%50==0) begin skip=$urandom; wideb=$urandom; mir=($urandom%3==0); mesel=$urandom%3; mk=$urandom%40; end
    dirs = {$urandom,$urandom}; lseed=$urandom; anchor=$urandom%188; mseed=$urandom; mcount={$urandom,$urandom,$urandom};
    last = $urandom%8==0;
  endtask
  initial begin
    if (!$value$plusargs("seed=%d", seed)) seed=1; void'($urandom(seed));
    tw=170; mesel=0; mk=0; drive(); rst=1;
    repeat(3) @(negedge clk); rst=0;
    repeat (2000000) begin
      @(negedge clk); drive(); #1;
      grant_a = $urandom & va; if ($urandom%4==0) grant_a = va; grant_b = grant_a;
      #1;
      if ({ra,qa,da,ba,aa,va,wa,xa,ta,fa,ha,la} !== {rb,qb,db,bb,ab,vb,wb,xb,tb,fb,hb,lb}) begin
        errs++; if (errs<10) $display("MISMATCH cyc=%0d va=%h vb=%h wa=%h wb=%h xa=%h xb=%h da=%b db=%b", cyc, va, vb, wa, wb, xa, xb, da, db);
      end
      if (va!=0) nvalid++; if (grant_a!=0) ngrant++; if (da) ndone++;
      cyc++;
    end
    $display("MITER seed=%0d cycles=%0d errs=%0d valid_cycles=%0d grant_cycles=%0d done=%0d", seed, cyc, errs, nvalid, ngrant, ndone);
    $finish;
  end
endmodule
