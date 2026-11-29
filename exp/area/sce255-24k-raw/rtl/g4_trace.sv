package sce255_g4_geometry;
    function automatic int lower(input int k, d, depth);
        return -depth > d-(k-depth) ? -depth : d-(k-depth);
    endfunction
    function automatic int upper(input int k, d, depth);
        return depth < d+(k-depth) ? depth : d+(k-depth);
    endfunction
    function automatic int band_depth(input int band);
        return band==7 ? 15 : 16;
    endfunction
    function automatic int offset(input logic [1:0] dir);
        return dir==1 ? -1 : dir==2 ? 1 : 0;
    endfunction
    function automatic logic [11:0] group_key(input int k, d, depth, group_no);
        int next_lo, next_hi, prior_lo, prior_hi, x, px;
        logic [11:0] key;
        next_lo=lower(k,d,depth);
        next_hi=upper(k,d,depth);
        prior_lo=lower(k,d,depth-1);
        prior_hi=upper(k,d,depth-1);
        key=0;
        for (int j=0;j<4;j++) begin
            x=next_lo+4*group_no+j;
            if (x>next_hi) key[3*j]=1;
            else for (int s=0;s<3;s++) begin
                px=x+offset(2'(s));
                key[3*j+s]=px>=prior_lo && px<=prior_hi;
            end
        end
        return key;
    endfunction
    `include "g4_book.svh"

    function automatic int code_size(input int n);
        if (n<=1) return 0;
        if (n<=2) return 1;
        if (n<=4) return 2;
        if (n<=8) return 3;
        if (n<=16) return 4;
        if (n<=32) return 5;
        return 6;
    endfunction
    function automatic int row_size(input int k, depth);
        return k==16 ? size16(depth) : size15(depth);
    endfunction
    function automatic int row_offset(input int k, depth);
        int amount;
        amount=0;
        for (int t=1;t<=16;t++) if (t<depth) amount+=row_size(k,t);
        return amount;
    endfunction

    // Rank one four-trit combination in U/L/R lexicographic order. For
    // each suffix, predecessor R forbids an immediately following L.
    // Unobserved image-edge cells take the first compatible legal choice.
    function automatic logic [13:0] encode_group(
        input logic [11:0] key,
        input logic [7:0] trits,
        input logic [3:0] care
    );
        logic [2:0] allowed [0:3], legal_mask [0:3];
        logic [6:0] normal [0:4], after_r [0:4], rank;
        logic common_ok [0:4], after_r_ok [0:4];
        logic prior_r, next_u, next_l;
        logic [1:0] selected;
        normal[4]=1;
        after_r[4]=1;
        common_ok[4]=1;
        after_r_ok[4]=1;
        for (int j=3;j>=0;j--) begin
            legal_mask[j]=key[3*j+:3];
            allowed[j]=care[j] ? legal_mask[j] & (3'b001 << trits[2*j+:2]) : legal_mask[j];
            after_r[j]=(legal_mask[j][0] ? normal[j+1] : 7'd0) +
                       (legal_mask[j][2] ? after_r[j+1] : 7'd0);
            normal[j]=after_r[j]+(legal_mask[j][1] ? normal[j+1] : 7'd0);
            after_r_ok[j]=(allowed[j][0] && common_ok[j+1]) ||
                          (allowed[j][2] && after_r_ok[j+1]);
            common_ok[j]=after_r_ok[j] || (allowed[j][1] && common_ok[j+1]);
        end
        rank=0;
        prior_r=0;
        for (int j=0;j<4;j++) begin
            next_u=allowed[j][0] && common_ok[j+1];
            next_l=allowed[j][1] && !prior_r && common_ok[j+1];
            selected=next_u ? 2'd0 : next_l ? 2'd1 : 2'd2;
            if (selected!=0 && legal_mask[j][0]) rank+=normal[j+1];
            if (selected==2 && legal_mask[j][1] && !prior_r) rank+=normal[j+1];
            prior_r=selected==2;
        end
        return {common_ok[0],normal[0],rank[5:0]};
    endfunction

    function automatic logic [34:0] encode_row(
        input int k, delta, depth, start_x, width,
        input logic [33:0] dirs
    );
        int lo, hi, pos, code_at, x;
        logic [6:0] entries;
        logic [33:0] data;
        logic [7:0] trits;
        logic [3:0] care;
        logic [5:0] rank;
        logic legal, found;
        lo=lower(k,delta,depth);
        hi=upper(k,delta,depth);
        data='0;
        code_at=0;
        legal=1;
        for (int g=0;g<5;g++) begin
            if (lo+4*g<=hi) begin
                trits=0;
                care=0;
                for (int j=0;j<4;j++) begin
                    pos=lo+4*g+j;
                    x=start_x+pos;
                    if (pos<=hi && x>=0 && x<width) begin
                        trits[2*j+:2]=dirs[2*(4*g+j)+:2];
                        care[j]=1'b1;
                    end
                end
                {found,entries,rank}=encode_group(group_key(k,delta,depth,g),trits,care);
                legal &= found;
                data |= 34'(rank)<<code_at;
                code_at += code_size(int'(entries));
            end
        end
        return {legal,data};
    endfunction

    function automatic logic [1:0] decode_cell(
        input logic [33:0] row_bits,
        input int k, delta, depth, pos
    );
        int lo, hi, group_no, at_bit, n, rank;
        logic [511:0] words;
        logic [6:0] entries;
        logic [7:0] word_data;
        lo=lower(k,delta,depth);
        hi=upper(k,delta,depth);
        if (depth<1 || pos<lo || pos>hi) return 2'd0;
        group_no=(pos-lo)/4;
        at_bit=0;
        for (int g=0;g<5;g++) begin
            if (g<group_no) begin
                {entries,words}=book(group_key(k,delta,depth,g));
                at_bit+=code_size(int'(entries));
            end
        end
        {entries,words}=book(group_key(k,delta,depth,group_no));
        n=code_size(int'(entries));
        rank=(int'(row_bits>>at_bit))&((1<<n)-1);
        word_data=words[8*rank+:8];
        return word_data[2*((pos-lo)%4)+:2];
    endfunction
endpackage

// SCE322 timing: the chunk recurrence is pos -> window -> lookahead -> pos
// over two stages (W, L). Row fetch and full-row decode depend only on the
// band and chunk index (depth is K-4c), so they run ahead in P1..P5 and a
// band may reissue every second cycle. Results retire at O (issue+8).
module sce255_g4_trace #(parameter bit SHARE_COLLAR=0) (
    input  logic         i_clk, i_rst, i_cancel,
    input  logic         i_begin,
    input  logic [7:0]   i_width,
    input  logic [71:0]  i_anchors,
    input  logic [7:0]   i_band_valid,
    input  logic [7:0]   i_row_valid,
    output logic [7:0]   o_row_ready,
    input  logic [39:0]  i_row_depth,
    input  logic [271:0] i_row_dirs,
    output logic [1:0]   o_issue,
    output logic [5:0]   o_issue_band,
    output logic [7:0]   o_issue_chunk,
    output logic [1:0]   o_result_valid,
    output logic [5:0]   o_result_band,
    output logic [13:0]  o_result_y,
    output logic [5:0]   o_result_count,
    output logic [63:0]  o_result_x,
    output logic [15:0]  o_result_prior,
    output logic        o_done,
    output logic        o_y112_valid,
    output logic [7:0]  o_y112_x,
    input  wire  [7:0]  i_trace_permit,
    input  wire         i_rewind,
    output wire  [7:0]  o_prepared,
    input  wire [180:0]   i_collar_write,
    input  wire [1447:0]  i_collar_data,
    output wire [1447:0]  o_collar_live
);
    import sce255_g4_geometry::*;

    typedef struct packed {
        logic        valid;
        logic [2:0]  band;
        logic [4:0]  depth;
        logic [2:0]  count;
        logic [31:0] coords;
        logic [7:0]  prior_x;
    } result_t;

    // pipeline stage records (per unit)
    typedef struct packed { logic v; logic [2:0] b; logic [1:0] c; } q1_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos0; logic signed [8:0] delta;
        logic [135:0] raw;
    } q2_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos0; logic signed [8:0] delta;
        logic [135:0] raw; logic [239:0] keys;
    } q3_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos0; logic signed [8:0] delta;
        logic [239:0] keys; logic [119:0] ranks;
    } q4_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos0; logic signed [8:0] delta;
        logic [159:0] dec;
    } q5_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos0;
        logic [263:0] al;
    } q6_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos;
        logic [31:0] win;
    } q7_t;
    typedef struct packed {
        logic v; logic [2:0] b; logic [1:0] c;
        logic [7:0] anc; logic signed [6:0] pos, pos_next;
        logic [7:0] steps; logic signed [3:0] disp;
    } q8_t;

    logic active;
    logic [7:0] width;
    logic [7:0] anchor [0:8];
    logic [189:0] plane16 [0:6];
    logic [166:0] plane15;
    for (genvar n=0;n<181;n++) begin : G_COLLAR_READ
        if (!SHARE_COLLAR) assign o_collar_live[8*n+:8]=0;
        else if (n<161) assign o_collar_live[8*n+:8]=plane16[n/23][8*(n%23)+:8];
        else assign o_collar_live[8*n+:8]=plane15[8*(n-161)+:8];
    end
    logic [4:0] last_row [0:7];
    logic [7:0] next_x [0:7];
    logic signed [6:0] next_pos [0:7];
    logic [2:0] left [0:7];
    logic [27:0] term_before, ready_before;
    wire [27:0] next_term_before, next_ready_before;
    wire [7:0] ready_preference [0:7];
    wire [7:0] ready_update;
    logic [7:0] described, terminal, busy, done_mask;
    logic [7:0] ready_band, eff_done;
    logic [7:0] row_fire, terminal_fire, row_legal;
    logic [33:0] encoded [0:7];
    int row_base [0:7], capacity [0:7];
    int choice [0:1];
    q1_t q1 [0:1], n1 [0:1];
    q2_t q2 [0:1], n2 [0:1];
    q3_t q3 [0:1], n3 [0:1];
    q4_t q4 [0:1], n4 [0:1];
    q5_t q5 [0:1], n5 [0:1];
    q6_t q6 [0:1], n6 [0:1];
    q7_t q7 [0:1], n7 [0:1];
    q8_t q8 [0:1], n8 [0:1];
    result_t feedback [0:1], n_fb [0:1];
    logic [7:0] steps [0:1];
    logic signed [3:0] displacement [0:1];

    assign o_prepared=described;
    assign o_done=&eff_done && active && !i_rst && !i_cancel;

    for (genvar b=0;b<8;b++) begin : BAND_INPUT
        localparam int K=b==7 ? 15 : 16;
        wire [4:0] depth=i_row_depth[5*b+:5];
        assign o_row_ready[b]=active && described[b] && !i_rst && !i_cancel &&
                              depth==last_row[b]+5'd1 && depth<=5'(K);
        assign row_fire[b]=i_row_valid[b] && o_row_ready[b];
        assign terminal_fire[b]=row_fire[b] && depth==5'(K);
        always_comb begin : encoder
            int delta, y;
            delta=int'(anchor[b+1])-int'(anchor[b]);
            y=int'(depth);
            row_base[b]=row_offset(K,y);
            capacity[b]=row_size(K,y);
            {row_legal[b],encoded[b]}=row_fire[b]
                ? encode_row(K,delta,y,int'(anchor[b]),int'(width),i_row_dirs[34*b+:34])
                : 35'b0;
        end
    end

    // Age order among ready events (unchanged rule): a band whose chunk
    // returns (busy expires) or that turns terminal becomes youngest.
    for (genvar hi=0;hi<8;hi++) begin : AGE
        assign ready_update[hi]=terminal_fire[hi] || busy[hi];
        assign ready_preference[hi][hi]=1'b0;
        for (genvar lo=0;lo<hi;lo++) begin : PAIR
            localparam int P=hi*(hi-1)/2+lo;
            assign next_term_before[P]=terminal_fire[hi] ? 1'b1 :
                                       terminal_fire[lo] ? 1'b0 : term_before[P];
            assign next_ready_before[P]=ready_update[hi] && ready_update[lo] ? next_term_before[P] :
                                        ready_update[hi] ? 1'b1 :
                                        ready_update[lo] ? 1'b0 : ready_before[P];
            assign ready_preference[lo][hi]=ready_before[P];
            assign ready_preference[hi][lo]=!ready_before[P];
        end
    end

    // Choose from registered state only. Candidates form a total order
    // (left, then age), so unit 0 takes the maximum and unit 1 the band
    // beaten by exactly one candidate. Priority encoders keep one-hot.
    always_comb begin : choose
        logic [7:0] cand, w0, w1;
        logic [7:0] beats [0:7];
        int nb;
        eff_done=done_mask;
        for (int u=0;u<2;u++)
            if (feedback[u].valid && feedback[u].depth==5'(feedback[u].count))
                eff_done[feedback[u].band]=1;
        for (int j=0;j<8;j++) begin
            ready_band[j]=terminal[j] && !busy[j] && left[j]!=0;
            cand[j]=active && !i_rst && !i_cancel && i_trace_permit[j] && ready_band[j];
        end
        for (int j=0;j<8;j++)
            for (int i=0;i<8;i++)
                beats[j][i]=i!=j && (left[j]>left[i] || (left[j]==left[i] && ready_preference[j][i]));
        w0=0; w1=0;
        for (int j=0;j<8;j++) begin
            nb=0;
            for (int i=0;i<8;i++) if (i!=j && cand[i] && !beats[j][i]) nb++;
            w0[j]=cand[j] && nb==0;
            w1[j]=cand[j] && nb==1;
        end
        choice[0]=-1; choice[1]=-1;
        for (int j=7;j>=0;j--) if (w0[j]) choice[0]=j;
        for (int j=7;j>=0;j--) if (w1[j] && j!=choice[0]) choice[1]=j;
    end

    function automatic logic [33:0] plane_row(input int band, depth);
        logic [189:0] plane;
        plane=band==7 ? 190'(plane15) : plane16[band];
        if (depth<1) return '0;
        return 34'(plane>>row_offset(band_depth(band),depth));
    endfunction

    for (genvar u=0;u<2;u++) begin : UNIT
        // P1: fetch the chunk's four rows (constant offsets per band/chunk)
        always_comb begin : p1
            int b, c, k;
            n2[u]='0;
            n2[u].v=q1[u].v; n2[u].b=q1[u].b; n2[u].c=q1[u].c;
            b=int'(q1[u].b); c=int'(q1[u].c);
            for (int bb=0;bb<8;bb++) if (bb==b) begin
                n2[u].anc=anchor[bb];
                n2[u].delta=9'(int'(anchor[bb+1])-int'(anchor[bb]));
                n2[u].pos0=7'(int'(next_x[bb])-int'(anchor[bb]));
                for (int cc=0;cc<4;cc++) if (cc==c)
                    for (int s=0;s<4;s++)
                        n2[u].raw[34*s+:34]=plane_row(bb,band_depth(bb)-4*cc-s);
            end
        end
        // P2: group keys from geometry
        always_comb begin : p2
            int k, dep;
            n3[u]='0;
            {n3[u].v,n3[u].b,n3[u].c,n3[u].anc,n3[u].pos0,n3[u].delta,n3[u].raw}=
                {q2[u].v,q2[u].b,q2[u].c,q2[u].anc,q2[u].pos0,q2[u].delta,q2[u].raw};
            k=band_depth(int'(q2[u].b));
            for (int s=0;s<4;s++) begin
                dep=k-4*int'(q2[u].c)-s;
                for (int g=0;g<5;g++)
                    n3[u].keys[12*(5*s+g)+:12]=dep<1 ? 12'd0 : group_key(k,int'(q2[u].delta),dep,g);
            end
        end
        // P3: code sizes, bit offsets and ranks
        always_comb begin : p3
            int at_bit, n;
            logic [518:0] bk;
            n4[u]='0;
            {n4[u].v,n4[u].b,n4[u].c,n4[u].anc,n4[u].pos0,n4[u].delta,n4[u].keys}=
                {q3[u].v,q3[u].b,q3[u].c,q3[u].anc,q3[u].pos0,q3[u].delta,q3[u].keys};
            for (int s=0;s<4;s++) begin
                at_bit=0;
                for (int g=0;g<5;g++) begin
                    bk=book(q3[u].keys[12*(5*s+g)+:12]);
                    n=code_size(int'(bk[518:512]));
                    n4[u].ranks[6*(5*s+g)+:6]=6'((int'(q3[u].raw[34*s+:34]>>at_bit))&((1<<n)-1));
                    at_bit+=n;
                end
            end
        end
        // P4: codebook words -> cells (row order lo..lo+19)
        always_comb begin : p4
            logic [518:0] bk;
            logic [7:0] word;
            n5[u]='0;
            {n5[u].v,n5[u].b,n5[u].c,n5[u].anc,n5[u].pos0,n5[u].delta}=
                {q4[u].v,q4[u].b,q4[u].c,q4[u].anc,q4[u].pos0,q4[u].delta};
            for (int s=0;s<4;s++)
                for (int g=0;g<5;g++) begin
                    bk=book(q4[u].keys[12*(5*s+g)+:12]);
                    word=bk[8*int'(q4[u].ranks[6*(5*s+g)+:6])+:8];
                    n5[u].dec[40*s+8*g+:8]=word;
                end
        end
        // P5: align each row on pos (index pos+16), zero outside [lo,hi]
        always_comb begin : p5
            int k, dep, lo, hi;
            n6[u]='0;
            {n6[u].v,n6[u].b,n6[u].c,n6[u].anc,n6[u].pos0}=
                {q5[u].v,q5[u].b,q5[u].c,q5[u].anc,q5[u].pos0};
            k=band_depth(int'(q5[u].b));
            for (int s=0;s<4;s++) begin
                dep=k-4*int'(q5[u].c)-s;
                lo=lower(k,int'(q5[u].delta),dep);
                hi=upper(k,int'(q5[u].delta),dep);
                for (int p=-16;p<=16;p++)
                    if (dep>=1 && p>=lo && p<=hi && p-lo<20)
                        n6[u].al[66*s+2*(p+16)+:2]=q5[u].dec[40*s+2*(p-lo)+:2];
            end
        end
        // W: position (forwarded from the band's previous chunk) -> window
        always_comb begin : pw
            logic signed [6:0] pos;
            int b;
            n7[u]='0;
            {n7[u].v,n7[u].b,n7[u].c,n7[u].anc}={q6[u].v,q6[u].b,q6[u].c,q6[u].anc};
            b=int'(q6[u].b);
            pos=next_pos[b];
            if (q8[1].v && q8[1].b==q6[u].b) pos=q8[1].pos_next;
            if (q8[0].v && q8[0].b==q6[u].b) pos=q8[0].pos_next;
            if (q6[u].c==0) pos=q6[u].pos0;
            n7[u].pos=pos;
            for (int s=0;s<4;s++)
                for (int d=-3;d<=3;d++)
                    if (d>=-s && d<=s)
                        n7[u].win[2*(s*s+s+d)+:2]=(int'(pos)+d>=-16 && int'(pos)+d<=16) ?
                            q6[u].al[66*s+2*(int'(pos)+d+16)+:2] : 2'd0;
        end
        // L: lookahead and the next chunk position
        sce255_g4_lookahead core(.rows(q7[u].win),.choices(steps[u]),.displacement(displacement[u]));
        always_comb begin : pl
            n8[u]='0;
            {n8[u].v,n8[u].b,n8[u].c,n8[u].anc,n8[u].pos}={q7[u].v,q7[u].b,q7[u].c,q7[u].anc,q7[u].pos};
            n8[u].steps=steps[u];
            n8[u].disp=displacement[u];
            n8[u].pos_next=q7[u].pos+7'(displacement[u]);
        end
        // O: result packet
        always_comb begin : po
            int x, current, count, dep;
            n_fb[u]='0;
            if (q8[u].v) begin
                dep=band_depth(int'(q8[u].b))-4*int'(q8[u].c);
                count=dep<4 ? dep : 4;
                x=int'(q8[u].anc)+int'(q8[u].pos);
                current=x;
                n_fb[u].valid=1;
                n_fb[u].band=q8[u].b;
                n_fb[u].depth=5'(dep);
                n_fb[u].count=3'(count);
                for (int j=0;j<4;j++)
                    if (j<count) begin
                        n_fb[u].coords[8*j+:8]=8'(current);
                        current+=offset(q8[u].steps[2*j+:2]);
                    end
                n_fb[u].prior_x=count==4 ? 8'(x+int'(q8[u].disp)) : 8'(current);
            end
        end
        always_comb begin : outputs
            o_issue[u]=q1[u].v;
            o_issue_band[3*u+:3]=q1[u].b;
            o_issue_chunk[4*u+:4]=4'(q1[u].c);
            o_result_valid[u]=feedback[u].valid && !i_rst && !i_cancel;
            o_result_band[3*u+:3]=feedback[u].band;
            o_result_y[7*u+:7]={feedback[u].band,4'b0}+7'(feedback[u].depth);
            o_result_count[3*u+:3]=feedback[u].count;
            o_result_x[32*u+:32]=feedback[u].coords;
            o_result_prior[8*u+:8]=feedback[u].prior_x;
        end
    end

    wire [1:0] y112_result;
    for (genvar u=0;u<2;u++) begin : BOTTOM_RESULT
        assign y112_result[u]=o_result_valid[u] && feedback[u].band==7 &&
                              feedback[u].depth==5'(feedback[u].count);
    end
    assign o_y112_valid=active && !i_begin && (|y112_result);
    assign o_y112_x=y112_result[0] ? feedback[0].prior_x : feedback[1].prior_x;

    always_ff @(posedge i_clk) begin
        if (SHARE_COLLAR) begin
            for (int n=0;n<161;n++)
                if (i_collar_write[n]) plane16[n/23][8*(n%23)+:8]<=i_collar_data[8*n+:8];
            for (int n=161;n<181;n++)
                if (i_collar_write[n]) plane15[8*(n-161)+:8]<=i_collar_data[8*n+:8];
        end
        if (i_rst || i_cancel || i_begin || i_rewind) begin
            active<=(i_begin || i_rewind) && !i_rst && !i_cancel;
            width<=i_width;
            term_before<='1;
            ready_before<='1;
            if (i_rst || i_cancel) described<=0;
            else if (i_begin) described<=i_band_valid;
            else described<=8'h80;
            terminal<=0;
            busy<=0;
            done_mask<=i_rewind && !i_begin && !i_rst && !i_cancel ? 8'h80 : 8'b0;
            for (int u=0;u<2;u++) begin
                q1[u]<='0; q2[u]<='0; q3[u]<='0; q4[u]<='0;
                q5[u]<='0; q6[u]<='0; q7[u]<='0; q8[u]<='0; feedback[u]<='0;
            end
            if (i_begin) begin
                for (int j=0;j<9;j++) begin
                    if ((j<8 && i_band_valid[j]) || (j>0 && i_band_valid[j-1]))
                        anchor[j]<=i_anchors[8*j+:8];
                end
            end
            if (i_begin || i_rewind) begin
                for (int j=0;j<8;j++) begin
                    if (i_begin || j!=7) begin
                        last_row[j]<=0;
                        if (i_begin && i_band_valid[j]) next_x[j]<=i_anchors[8*(j+1)+:8];
                        left[j]<=3'd4;
                    end
                end
            end
        end else if (active) begin
            term_before<=next_term_before;
            ready_before<=next_ready_before;
            for (int u=0;u<2;u++) begin
                q1[u].v<=choice[u]>=0;
                q1[u].b<=3'(choice[u]);
                q1[u].c<=2'(4-int'(left[choice[u]<0 ? 0 : choice[u]]));
                q2[u]<=n2[u]; q3[u]<=n3[u]; q4[u]<=n4[u]; q5[u]<=n5[u];
                q6[u]<=n6[u]; q7[u]<=n7[u]; q8[u]<=n8[u]; feedback[u]<=n_fb[u];
            end
            done_mask<=eff_done;
            described<=described|i_band_valid;
            for (int j=0;j<9;j++) begin
                if ((j<8 && i_band_valid[j]) || (j>0 && i_band_valid[j-1]))
                    anchor[j]<=i_anchors[8*j+:8];
            end
            busy<=0;
            for (int b=0;b<8;b++) begin
                if (i_band_valid[b] && !described[b]) next_x[b]<=i_anchors[8*(b+1)+:8];
                if (row_fire[b]) begin
                    last_row[b]<=i_row_depth[5*b+:5];
                    for (int g=0;g<34;g++) begin
                        if (g<capacity[b]) begin
                            if (b==7) plane15[row_base[b]+g]<=encoded[b][g];
                            else plane16[b][row_base[b]+g]<=encoded[b][g];
                        end
                    end
                end
                if (terminal_fire[b]) terminal[b]<=1;
            end
            for (int u=0;u<2;u++)
                if (q8[u].v) next_pos[q8[u].b]<=q8[u].pos_next;
            for (int u=0;u<2;u++) begin
                if (choice[u]>=0) begin
                    busy[choice[u]]<=1;
                    left[choice[u]]<=left[choice[u]]-1'b1;
                end
            end
            if (o_done) active<=0;
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && |(row_fire & ~row_legal)) $fatal(1,"G4 direction code absent");
        if (!i_rst && active && !i_begin && !i_cancel && !i_rewind && |(described & i_band_valid))
            $fatal(1,"G4 band described twice in a pass");
        if (!i_rst) for (int u=0;u<2;u++) begin
            if (o_result_valid[u] && feedback[u].depth==5'(feedback[u].count) &&
                feedback[u].prior_x!=anchor[feedback[u].band])
                $fatal(1,"G4 did not reach its decoded start band=%0d got=%0d expected=%0d",
                       feedback[u].band,feedback[u].prior_x,anchor[feedback[u].band]);
        end
    end
`endif
endmodule
