`timescale 1ns/100fs
module sce255_g4_rank_tb;
    import sce255_g4_geometry::*;
    initial begin
        logic [511:0] words;
        logic [6:0] n, got_n;
        logic [5:0] rank;
        logic [7:0] mask, trits;
        logic [3:0] care;
        logic found;
        int expected, digits, checks;
        checks=0;
        for (int key=0;key<4096;key++) begin
            {n,words}=book(12'(key));
            if (n!=0) for (int m=0;m<16;m++) begin
                care=4'(m);
                for (int j=0;j<4;j++) mask[2*j+:2]={2{care[j]}};
                for (int code=0;code<81;code++) begin
                    digits=code;
                    for (int j=0;j<4;j++) begin
                        trits[2*j+:2]=2'(digits%3);
                        digits=digits/3;
                    end
                    expected=-1;
                    for (int r=0;r<n;r++)
                        if (expected<0 && (words[8*r+:8]&mask)==(trits&mask)) expected=r;
                    {found,got_n,rank}=encode_group(12'(key),trits,care);
                    if (got_n!=n || found!=(expected>=0) || (expected>=0 && rank!=expected))
                        $fatal(1,"rank mismatch key=%h mask=%h trits=%h",key,care,trits);
                    checks++;
                end
            end
        end
        if (checks!=29808) $fatal(1,"missing legal masks");
        $display("G4 RANK PASS %0d vector/mask cases",checks);
        $finish;
    end
endmodule
