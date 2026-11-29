// A query is created only by the pre-grant guard's accepted request. The
// query tracks each accepted physical M until its address-matched Q arrives.
//
// SCE325 narrow form. Slot 63*band+k lives in bank lane r=(k-band)&7
// (physical bank r<4 ? 8+r : 16+r) at word 8*band+k/8-(k%8<band), so lane
// c=k%8 of every k is one rotation of the eight MAP banks. A query covers
// at most three pages (first..first+2), so only their page and field bytes
// are kept: 12 bytes instead of 63.
module sce255_compact63_query #(
    parameter bit CHAIN = 0,
    parameter bit SREG = 0            // 1: build the bank mask from registered thresholds in READ1
) (
    input  logic         i_clk, i_rst, i_cancel,
    input  logic         i_query_valid,
    output logic         o_query_ready,
    input  logic [7:0]   i_query_col, i_width,
    input  logic [2:0]   i_query_band,
    input  logic [7:0]   i_rank_base,   // columns absent below x' = i_rank_base (mirror table)
    output logic [23:0]  o_m_valid,
    output logic [239:0] o_m_addr,
    input  logic [23:0]  i_m_grant,
    input  logic [23:0]  i_q_valid,
    input  logic [239:0] i_q_addr,
    input  logic [191:0] i_q_data,
    output logic         o_result_valid,
    output logic [7:0]   o_ancestor,
    input  logic         i_result_ready,
    output logic         o_quiescent,
    output wire [2:0]    o_response_band
);
    typedef enum logic [2:0] {IDLE, READ, DECODE, OUT, DRAIN, DEC2} state_t;
    state_t state;
    logic [7:0] column, width;
    logic [2:0] band;
    logic [62:0] left_mask, flight_q, accepted, returned, flight_next;
    logic [7:0] ancestor_dec;
    logic legal;
    logic start_query;
    logic [2:0] issue_band;
    logic [62:0] start_mask, issue_mask;

    // Physical bank of lane r.
    function automatic int lane_bank(input int r);
        return r<4 ? 8+r : 16+r;
    endfunction

    // first_page(col) = max(col,2col-16)/16.
    function automatic logic [4:0] first_of(input logic [7:0] col);
        return col<8'd16 ? 5'd0 : 5'(col[7:3]-5'd1);
    endfunction

    // last_page(col,width) = min(col+width-1, 2col+16)/16 (-1/16 is 0).
    function automatic logic [5:0] last_of(input logic [7:0] col, w);
        logic [9:0] a, b;
        a={2'b0,col}+{2'b0,w};          // col+width, last column is a-1
        b={1'b0,col,1'b0}+10'd17;       // 2col+16+1
        if (a==10'd0) return 6'd0;
        return a<b ? 6'((a-10'd1)>>4) : 6'((b-10'd1)>>4);
    endfunction

    // in_width(k,width).
    function automatic logic in_w(input int k, input logic [7:0] w);
        logic [4:0] m;
        logic [7:0] lim;
        if (k<48) return {1'b0,w}>9'(4*k);
        m=w==8'd0 ? 5'd0 : 5'((w-8'd1)>>3);
        lim=8'((8'(5*m)+8'd7)>>3);
        return 8'(k-48)<lim;
    endfunction

    // query_bytes(col,width) as threshold tests on col/8, (col+width-1)/16,
    // (width-1)/4 and (width-1)/8.
    function automatic logic [62:0] query_mask(input logic [7:0] col, w);
        logic [62:0] mask;
        logic [8:0] s, s1;
        logic [4:0] cq, m;
        logic [5:0] q;
        logic nz, sz;
        logic [23:0] rng;
        int field, byte_id;
        nz=w!=8'd0;
        q=6'((w-8'd1)>>2);
        m=5'((w-8'd1)>>3);
        s={1'b0,col}+{1'b0,w};
        s1=s-9'd1;
        sz=s==9'd0;
        cq=col[7:3];
        for (int p=0;p<24;p++)
            rng[p]=6'(cq)<=6'(p+1) && (p==0 || (6'(cq)>=6'(p-1) && !sz && 5'(s1[8:4])>=5'(p)));
        mask='0;
        for (int p=0;p<24;p++) begin
            mask[2*p]=rng[p] && nz && q>=6'(2*p);
            mask[2*p+1]=rng[p] && nz && q>=6'(2*p+1);
        end
        for (int i=0;i<15;i++) begin
            logic member;
            member=1'b0;
            for (int p=1;p<24;p++) begin
                field=5*(p-1);
                byte_id=field/8;
                if (byte_id==i || (field%8>3 && byte_id+1==i)) member|=rng[p];
            end
            mask[48+i]=member && nz && m>=5'((8*i+5)/5);
        end
        return mask;
    endfunction

    // SCE325t form. Start loads the query mask directly into bank lanes
    // (left_b[r][j] = word j of lane r, k=8j+((r+band)&7)); from the next
    // cycle each bank requests its lowest pending word. Flight is kept per
    // bank word. Completion is seen from registered state, then S1 (rank,
    // in-byte prefix counts) and S2 (rank-th set bit, page pick, ancestor).
    // Result values equal the single-cycle form; i_rank_base must hold for
    // the life of a query.
    assign o_query_ready=(state==IDLE || (CHAIN && state==OUT && i_result_ready)) &&
                         !i_rst && !i_cancel;
    assign start_query=i_query_valid && o_query_ready;
    assign start_mask=query_mask(i_query_col,i_width);
    assign o_quiescent=state==IDLE;
    assign o_response_band=band;
    assign o_result_valid=state==OUT && !i_rst && !i_cancel;
    assign issue_band=band;
    assign issue_mask='0;
    assign accepted='0;
    assign returned='0;
    assign flight_next='0;

    logic [7:0] bank_grant, bank_qv;
    logic [9:0] bank_qa [0:7];
    logic [7:0] bank_qd [0:7];
    for (genvar r=0;r<8;r++) begin : G_BANK
        assign bank_grant[r]=i_m_grant[lane_bank(r)];
        assign bank_qv[r]=i_q_valid[lane_bank(r)];
        assign bank_qa[r]=i_q_addr[10*lane_bank(r)+:10];
        assign bank_qd[r]=i_q_data[8*lane_bank(r)+:8];
    end

    function automatic logic [9:0] word_addr(input logic [2:0] bnd, bm1, j, input logic brw, input int r);
        logic [5:0] up;
        up=!brw ? {bnd,j} : (j==3'd0 ? {bm1,3'd7} : {bnd,3'(j-3'd1)});
        return {up, r<4 ? 4'hf : 4'h7};
    endfunction

    // Bank-lane rotation of a k-space mask.
    function automatic logic [7:0] lane_bits(input logic [62:0] m, input logic [2:0] bnd, input int r);
        logic [2:0] c;
        logic [7:0] v;
        c=3'(r)+bnd;
        for (int j=0;j<8;j++) v[j]=(8*j+int'(c)<63) ? m[8*j+int'(c)] : 1'b0;
        return v;
    endfunction

    function automatic logic [2:0] low_j(input logic [7:0] v);
        logic [2:0] j;
        j=3'd0;
        for (int i=7;i>=0;i--) if (v[i]) j=3'(i);
        return j;
    endfunction

    logic [1:0] rd_age;                 // READ cycles since start, saturating at 3
    logic [7:0] left_b [0:7];
    logic [7:0] flight_b [0:7];
    logic [7:0] req_v;
    logic [2:0] req_j [0:7];
    logic [7:0] d_borrow;               // lane (r+band)&7 < band
    logic [2:0] d_band_m1;
    logic [4:0] first_q;
    for (genvar r=0;r<8;r++) begin : G_OUT
        assign req_v[r]=state==READ && (!SREG || rd_age!=2'd0) && |left_b[r];
        assign req_j[r]=low_j(left_b[r]);
        assign o_m_valid[lane_bank(r)]=req_v[r] && !i_cancel && !i_rst;
        assign o_m_addr[10*lane_bank(r)+:10]=req_v[r] ? word_addr(band,d_band_m1,req_j[r],d_borrow[r],r) : 10'd0;
    end
    for (genvar b=0;b<24;b++) begin : G_IDLE_BANK
        if (!((b>=8 && b<12) || b>=20)) begin : G_Z
            assign o_m_valid[b]=1'b0;
            assign o_m_addr[10*b+:10]=10'd0;
        end
    end

    // Return match per bank word: word j of lane r is {band,j}-borrow.
    logic [7:0] ret_b [0:7];
    logic [7:0] grant_b;
    always_comb begin : returns
        logic lowok, up_eq, up_m1;
        for (int r=0;r<8;r++) begin
            lowok=bank_qa[r][3:0]==(r<4 ? 4'hf : 4'h7);
            up_eq=bank_qa[r][9:7]==band;
            up_m1=bank_qa[r][9:4]=={d_band_m1,3'd7};
            for (int j=0;j<8;j++)
                ret_b[r][j]=flight_b[r][j] && bank_qv[r] && lowok &&
                    (!d_borrow[r] ? up_eq && bank_qa[r][6:4]==3'(j) :
                     j==0 ? up_m1 : up_eq && bank_qa[r][6:4]==3'(j-1));
            grant_b[r]=req_v[r] && bank_grant[r] && !i_cancel && !i_rst;
        end
    end

    // Window slots and per-query decode constants (two register steps from
    // column/width/band/rank base; used from the third READ cycle).
    logic [2:0] slot_r [0:8];
    logic [2:0] slot_j [0:8];
    logic [9:0] slot_word [0:8];
    logic [8:0] slot_ok;
    logic [3:0] d_sh;
    logic d_p0;
    logic [5:0] a_last, a_p [0:2];
    logic [7:0] a_lim [0:2];
    logic [2:0] d_act;
    logic signed [10:0] d_e [0:2];
    logic signed [10:0] d_lr0;
    logic [2:0] d_gt31, d_le0, d_r16ok, d_r16no;  // E>31, E<=0, E-16<=0, E-16>31
    logic [4:0] d_e5 [0:2];
    logic [4:0] d_e16 [0:2];
    logic d_p0pos, d_p0rok;
    logic [7:0] d_base [0:2];
    logic [7:0] rank_base_q;
    always_ff @(posedge i_clk) begin : derive
        logic [4:0] first;
        logic [5:0] p, k, fw;
        logic [6:0] f0;
        logic [2:0] c;
        first=first_q;
        f0=7'(5*(first-5'd1));
        fw=first==5'd0 ? 6'd0 : 6'(f0>>3);
        d_sh<=first==5'd0 ? 4'd0 : 4'(f0[2:0])+4'd5;
        d_p0<=first==5'd0;
        d_lr0<=11'(column)+11'sd1-11'(rank_base_q);
        d_p0pos<=11'(column)+11'sd1>11'(rank_base_q);
        d_p0rok<=11'(column)+11'sd1>11'(rank_base_q) && 11'(column)+11'sd1<=11'(rank_base_q)+11'sd16;
        a_last<=last_of(column,width);
        for (int t=0;t<3;t++) begin
            p=6'(first)+6'(t);
            a_p[t]<=p;
            a_lim[t]<=8'({p,3'b0})<width ? 8'({p,3'b0}) : width;
            d_act[t]<=a_p[t]<=a_last && a_p[t]<6'd24;
            d_e[t]<=11'(column)+11'sd9-11'(a_lim[t]);
            d_e5[t]<=5'(11'(column)+11'sd9-11'(a_lim[t]));
            d_e16[t]<=5'(11'(column)-11'sd7-11'(a_lim[t]));
            d_gt31[t]<=11'(column)+11'sd9>11'(a_lim[t])+11'sd31;
            d_le0[t]<=11'(column)+11'sd9<=11'(a_lim[t]);
            d_r16ok[t]<=11'(column)+11'sd9<=11'(a_lim[t])+11'sd16;
            d_r16no[t]<=11'(column)+11'sd9>11'(a_lim[t])+11'sd47;
            d_base[t]<={a_p[t][3:0],4'b0}-column;
        end
        for (int i=0;i<9;i++) begin
            k=i<6 ? 6'({first,1'b0})+6'(i) : 6'd48+fw+6'(i-6);
            c=k[2:0];
            slot_r[i]<=c-band;
            slot_j[i]<=k[5:3];
            slot_word[i]<={6'({band,k[5:3]})-6'(c<band), (c-band)<3'd4 ? 4'hf : 4'h7};
            slot_ok[i]<=i<6 ? k<6'd48 : k<6'd63;
        end
    end

    logic [8:0] slot_ret;
    logic [7:0] slot_qd [0:8];
    logic [7:0] kept [0:8];
    always_comb begin : capture
        logic fl;
        for (int i=0;i<9;i++) begin
            fl=flight_b[slot_r[i]][slot_j[i]];
            slot_qd[i]=bank_qd[slot_r[i]];
            slot_ret[i]=slot_ok[i] && fl && bank_qv[slot_r[i]] && bank_qa[slot_r[i]]==slot_word[i];
        end
    end

    // S1: field, rank, positivity and page prefix counts (inclusive) of
    // each page. lr=E-fld>0 iff fld<E; lr<=16 iff fld>=E-16.
    logic [2:0] s1_pos, s1_rok;
    logic [4:0] s1_rank [0:2];
    logic [4:0] s1_pre [0:2][0:15];
    always_ff @(posedge i_clk) begin : stage1
        logic [28:0] fbits;
        logic [4:0] fld, n, nlo;
        for (int t=0;t<3;t++) begin
            fbits={kept[8],kept[7],kept[6],5'b0}>>d_sh;
            fld=fbits[5*t+:5];
            if (t==0 && d_p0) begin
                s1_pos[t]<=d_act[t] && d_p0pos;
                s1_rok[t]<=d_p0rok;
                s1_rank[t]<=d_lr0[4:0];
            end else begin
                s1_pos[t]<=d_act[t] && (d_gt31[t] || (!d_le0[t] && fld<d_e5[t]));
                s1_rok[t]<=(d_gt31[t] || (!d_le0[t] && fld<d_e5[t])) &&
                           (d_r16ok[t] || (!d_r16no[t] && fld>=d_e16[t]));
                s1_rank[t]<=d_e5[t]-fld;
            end
            nlo=5'($countones(kept[2*t]));
            n=5'd0;
            for (int j=0;j<8;j++) begin
                n=n+5'(kept[2*t][j]);
                s1_pre[t][j]<=n;
            end
            n=nlo;
            for (int j=0;j<8;j++) begin
                n=n+5'(kept[2*t+1][j]);
                s1_pre[t][8+j]<=n;
            end
        end
    end

    // S2a (DECODE): per page, rank-th set bit as a one-hot -> index.
    logic [3:0] h_j [0:2];
    logic [2:0] h_hit, h_pos;
    always_ff @(posedge i_clk) begin : stage2a
        logic [15:0] hit, bits;
        logic [3:0] jj;
        for (int t=0;t<3;t++) begin
            bits={kept[2*t+1],kept[2*t]};
            for (int j=0;j<16;j++)
                hit[j]=s1_rok[t] && bits[j] && s1_pre[t][j]==s1_rank[t];
            jj=4'd0;
            for (int j=0;j<16;j++) if (hit[j]) jj|=4'(j);
            h_j[t]<=jj;
            h_hit[t]<=|hit;
            h_pos[t]<=s1_pos[t];
        end
    end

    // S2b (DEC2): last positive page; ancestor = base + bit.
    always_comb begin : decode
        ancestor_dec=8'd0-column;
        legal=1'b0;
        for (int t=0;t<3;t++)
            if (h_pos[t]) begin
                ancestor_dec=h_hit[t] ? d_base[t]+8'(h_j[t]) : d_base[t];
                legal=h_hit[t];
            end
    end

    // SREG: query_bytes from registered column/width, bank lane r picks k=8j+t_c[r].
    logic [2:0] t_c [0:7];
    logic [8:0] t_s;
    function automatic logic [7:0] bank_mask_reg(input int r);
        logic [23:0] rng;
        logic [14:0] fmem;
        logic [62:0] m;
        logic [4:0] cq;
        logic [7:0] v;
        int field, byte_id;
        cq=column[7:3];
        for (int p=0;p<24;p++)
            rng[p]=6'(cq)<=6'(p+1) && (p==0 || (6'(cq)>=6'(p-1) && t_s>9'(16*p)));
        for (int i=0;i<15;i++) begin
            fmem[i]=1'b0;
            for (int p=1;p<24;p++) begin
                field=5*(p-1); byte_id=field/8;
                if (byte_id==i || (field%8>3 && byte_id+1==i)) fmem[i]|=rng[p];
            end
        end
        for (int k=0;k<48;k++) m[k]=rng[k/2] && {1'b0,width}>9'(4*k);
        for (int i=0;i<15;i++) m[48+i]=fmem[i] && {1'b0,width}>9'(8*((8*i+5)/5));
        for (int j=0;j<8;j++) v[j]=8*j+int'(t_c[r])<63 ? m[8*j+int'(t_c[r])] : 1'b0;
        return v;
    endfunction
    wire left_empty=(left_b[0]|left_b[1]|left_b[2]|left_b[3]|left_b[4]|left_b[5]|left_b[6]|left_b[7])==8'd0;
    wire flight_empty=(flight_b[0]|flight_b[1]|flight_b[2]|flight_b[3]|flight_b[4]|flight_b[5]|flight_b[6]|flight_b[7])==8'd0;
    wire done=state==READ && rd_age==2'd3 && left_empty && flight_empty;
    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            state<=IDLE;
            for (int r=0;r<8;r++) begin left_b[r]<=0; flight_b[r]<=0; end
            column<=0;
            width<=0;
            band<=0;
            rank_base_q<=0;
            rd_age<=0;
            o_ancestor<=0;
        end else begin
            for (int r=0;r<8;r++) flight_b[r]<=(flight_b[r] & ~ret_b[r]) |
                (grant_b[r] ? 8'(1)<<req_j[r] : 8'd0);
            for (int i=0;i<9;i++)
                if (slot_ret[i] && !i_cancel && state==READ) kept[i]<=slot_qd[i];
            if (state==READ && rd_age!=2'd3) rd_age<=rd_age+2'd1;
            if (i_cancel) begin
                for (int r=0;r<8;r++) left_b[r]<=0;
                state<=flight_empty ? IDLE : DRAIN;
            end else if (start_query) begin
                band<=i_query_band;
                column<=i_query_col;
                width<=i_width;
                rank_base_q<=i_rank_base;
                first_q<=first_of(i_query_col);
                d_band_m1<=i_query_band-3'd1;
                for (int r=0;r<8;r++) begin
                    d_borrow[r]<=3'(r)+i_query_band<i_query_band;
                    left_b[r]<=SREG ? 8'd0 : lane_bits(start_mask,i_query_band,r);
                    t_c[r]<=3'(r)+i_query_band;
                end
                t_s<={1'b0,i_query_col}+{1'b0,i_width};
                rd_age<=0;
                for (int i=0;i<9;i++) kept[i]<=0;
                state<=READ;
            end else case (state)
                IDLE: begin end
                READ: begin
                    if (SREG && rd_age==2'd0)
                        for (int r=0;r<8;r++) left_b[r]<=bank_mask_reg(r);
                    else for (int r=0;r<8;r++)
                        if (grant_b[r]) left_b[r]<=left_b[r] & ~(8'(1)<<req_j[r]);
                    if (done) state<=DECODE;    // S1 latches this edge
                end
                DECODE: state<=DEC2;            // S2a latches
                DEC2: begin                     // S2b
                    o_ancestor<=ancestor_dec;
                    state<=OUT;
                end
                OUT: if (i_result_ready) state<=IDLE;
                DRAIN: if (flight_empty) state<=IDLE;
                default: state<=IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && !i_cancel && !legal && state==DEC2)
            $fatal(1,"compact63 rank outside returned page band=%0d x=%0d",band,column);
        if (!i_rst && (i_m_grant & ~o_m_valid)!='0)
            $fatal(1,"compact63 unsolicited M grant");
        if (!i_rst && !i_cancel && state inside {READ, DECODE, DEC2} && i_rank_base!==rank_base_q)
            $fatal(1,"compact63 rank base changed inside a query");
    end
`endif
endmodule
