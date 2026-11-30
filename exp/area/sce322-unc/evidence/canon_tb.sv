// SCE322: exhaustive per-group check of canon(x) == decode(encode(x)).
module canon_tb;
    import sce255_g4_geometry::*;
    // allowed(j): 3-bit U/L/R mask of cell j (care pins the given trit).
    function automatic logic [2:0] allowed_of(input logic [11:0] key, input logic [7:0] trits, input logic [3:0] care, input int j);
        logic [2:0] m; m=key[3*j+:3];
        if (care[j]) m = m & (3'b001 << trits[2*j+:2]);
        return m;
    endfunction
    // can cells j..3 be completed, given the previous cell chose R?
    function automatic bit completable(input logic [11:0] key, input logic [7:0] trits, input logic [3:0] care, input int j, input bit after_r);
        logic [2:0] a;
        if (j==4) return 1;
        a=allowed_of(key,trits,care,j);
        if (a[0] && completable(key,trits,care,j+1,0)) return 1;
        if (a[1] && !after_r && completable(key,trits,care,j+1,0)) return 1;
        if (a[2] && completable(key,trits,care,j+1,1)) return 1;
        return 0;
    endfunction
    // canon: first of U, L, R that is allowed and keeps the rest completable.
    function automatic logic [8:0] canon(input logic [11:0] key, input logic [7:0] trits, input logic [3:0] care);
        logic [7:0] w; bit r; logic [2:0] a;
        if (!completable(key,trits,care,0,0)) return 9'h0;
        w=0; r=0;
        for (int j=0;j<4;j++) begin
            a=allowed_of(key,trits,care,j);
            if (a[0] && completable(key,trits,care,j+1,0)) begin w[2*j+:2]=0; r=0; end
            else if (a[1] && !r && completable(key,trits,care,j+1,0)) begin w[2*j+:2]=1; r=0; end
            else begin w[2*j+:2]=2; r=1; end
        end
        return {1'b1,w};
    endfunction
    bit reach [0:4095];
    initial begin
        longint n_all, n_found, n_reach_found, mis_canon, mis_reach, mis_care, mis_found;
        logic [13:0] e; logic [518:0] bk; logic [7:0] word; logic [8:0] c;
        foreach (reach[i]) reach[i]=0;
        for (int k=15;k<=16;k++) for (int d=-k;d<=k;d++) for (int y=1;y<=k;y++) for (int g=0;g<5;g++)
            if (lower(k,d,y)+4*g<=upper(k,d,y)) reach[group_key(k,d,y,g)]=1;
        n_all=0; n_found=0; n_reach_found=0; mis_canon=0; mis_reach=0; mis_care=0; mis_found=0;
        for (int key=0;key<4096;key++) for (int t=0;t<256;t++) for (int cr=0;cr<16;cr++) begin
            n_all++;
            e=encode_group(12'(key),8'(t),4'(cr));
            c=canon(12'(key),8'(t),4'(cr));
            if (e[13]!=c[8]) begin mis_found++; if (reach[key]) mis_reach++; end
            if (e[13]) begin
                n_found++; if (reach[key]) n_reach_found++;
                bk=book(12'(key));
                word=bk[8*int'(e[5:0])+:8];
                if (word!=c[7:0]) begin mis_canon++; if (reach[key]) mis_reach++; end
                for (int j=0;j<4;j++) if (reach[key] && cr[j] && word[2*j+:2]!=t[2*j+:2]) mis_care++;
            end
        end
        $display("SCE322_CANON keys_reachable=%0d cases=%0d found=%0d found_reachable=%0d mismatch_found_flag=%0d mismatch_canon=%0d mismatch_reachable=%0d care_cell_changed=%0d",
                 reach.sum() with (int'(item)), n_all, n_found, n_reach_found, mis_found, mis_canon, mis_reach, mis_care);
        $finish;
    end
endmodule
