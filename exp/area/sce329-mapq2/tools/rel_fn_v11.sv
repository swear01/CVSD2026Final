    // SCE329 v11: query mask restricted to the 9 window slots, rel[i]=mask[k_i]
    // with k_i=2*first+i (i<6) and 48+fw+(i-6). Every mask bit is in the window
    // (exhaustive), and rng needs cq in p-1..p+1, so with D=wh-cq the page tests
    // are small thresholds on D (col+w>16p iff D>=2t-1-e for first>=1).
    function automatic logic [8:0] rel_mask(input logic [7:0] col, w);
        logic [4:0] cq, wh, first;
        logic [2:0] c3, wl;
        logic [3:0] l;
        logic [1:0] e;
        int d;
        logic hi;
        logic [2:0] rng, tch [0:2];
        logic [8:0] rel;
        logic [2:0] bok;
        logic [4:0] cth [0:2];
        int fw, b, fld, byid, p;
        cq=col[7:3]; c3=col[2:0]; wh=w[7:3]; wl=w[2:0];
        first=first_of(col);
        hi=cq>=5'd2;
        l=4'(c3)+4'(wl);
        e=2'(l!=4'd0)+2'(l>=4'd9);
        d=int'(wh)-int'(cq);
        for (int t=0;t<3;t++)
            if (hi) rng[t]=d>=2*t-1-int'(e);
            else rng[t]=t==0 ? 1'b1 : t==1 ? {1'b0,wh}+6'(cq)>=6'd3-6'(e) : cq==5'd1 && {1'b0,wh}>=6'd4-6'(e);
        for (int i=0;i<6;i++) begin
            logic wc, kok;
            int t, h;
            t=i/2; h=i%2;
            wc=hi ? d>=t-1+int'(wl<=3'(4*h)) : {1'b0,wh}>=6'(t)+6'(wl<=3'(4*h));
            kok=6'(first)+6'(t)<=6'd23;
            rel[i]=kok && rng[t] && wc;
        end
        // Field window constants per first (LUT).
        for (int t=0;t<3;t++) tch[t]='0;
        bok='0;
        for (int i=0;i<3;i++) cth[i]='0;
        for (int f=0;f<32;f++) if (first==5'(f)) begin
            fw=f==0 ? 0 : (5*(f-1))/8;
            for (int i=0;i<3;i++) begin
                b=fw+i;
                bok[i]=b<15;
                cth[i]=5'((8*b+5)/5);
                for (int t=0;t<3;t++) begin
                    p=f+t;
                    fld=5*(p-1); byid=fld/8;
                    tch[t][i]=p>=1 && p<24 && (byid==b || (fld%8>3 && byid+1==b));
                end
            end
        end
        for (int i=0;i<3;i++)
            rel[6+i]=bok[i] && |(rng & {tch[2][i],tch[1][i],tch[0][i]}) &&
                     (wh>cth[i] || (wh==cth[i] && wl!=3'd0));
        return rel;
    endfunction
