`timescale 1ns/1ps
module sce94_window_tb;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=1, frame=0, bulk_retired=0, bt_push=0, scan_start=0;
    reg [5:0] seam_count;
    reg [7:0] bt_steps=0, bt_head_x=0;
    wire row_valid;
    wire [6:0] row_id;
    wire [55:0] threshold;
    wire [5:0] pass_id;
    wire [2:0] pending_n;
    wire [7:0] stored_width,visible_width;
    wire [3:0] read_words,visible_words;
    wire wrp,pp_wrn;
    reg use_aperture=0;
    wire desc_ready;
    wire row_take = row_valid && (!use_aperture || desc_ready);
    sce92_raw_history history (
        .clk(clk),.rst(rst),.frame(frame),.bulk_retired(bulk_retired),
        .seam_count(seam_count),.bt_push(bt_push),.bt_steps(bt_steps),
        .bt_head_x(bt_head_x),.scan_start(scan_start),.row_take(row_take),
        .row_valid(row_valid),.row_id(row_id),.row_threshold(threshold),
        .pass_id(pass_id),.pending_n(pending_n),.stored_width(stored_width),
        .visible_width(visible_width),.wrp(wrp),.pp_wrn(pp_wrn),
        .read_words(read_words),.visible_words(visible_words)
    );

    reg load_enable=0,in_valid=0;
    reg [31:0] in_data=0;
    wire in_ready;
    reg rd_req=0,rd_repeat=0,publish_req=0;
    reg credit_clear=1;
    reg [7:0] credit_capacity=0;
    reg [3:0] credit_born=0;
    reg p0_enable=0,p0_publish=0;
    reg [23:0] p0_read=0;
    reg [39:0] p0_words=0;
    wire p0_ready,p0_complete;
    wire [9:0] p0_consumer;
    wire [191:0] p0_current,p0_upper;
    wire [15:0] p0_halos;
    reg [9:0] rd_word=0,publish_word=0;
    wire rd_ready,publish_ready;
    wire [191:0] compact;
    wire [23:0] compact_valid,write_mask;
    reg [23:0] aux_write=0;
    reg [239:0] aux_addr=0;
    reg [191:0] aux_data=0;
    wire aperture_retired;
    wire [23:0] pin_req,pin_write;
    wire [239:0] pin_addr;
    wire [191:0] pin_data;
    sce94_raw_wb wb (
        .credit_clear(credit_clear),.credit_capacity(credit_capacity),.credit_born(credit_born),
        .p0_enable(p0_enable),.p0_publish(p0_publish),.p0_read(p0_read),.p0_words(p0_words),
        .p0_ready(p0_ready),.p0_complete(p0_complete),.p0_consumer(p0_consumer),
        .p0_current(p0_current),.p0_upper(p0_upper),.p0_halos(p0_halos),
        .clk(clk),.rst(rst),.load_enable(load_enable),.in_valid(in_valid),.in_data(in_data),
        .in_ready(in_ready),.stored_width(stored_width),.visible_width(visible_width),
        .read_words(read_words),.visible_words(visible_words),.wrp(wrp),
        .desc_valid(row_valid && use_aperture),.desc_ready(desc_ready),.desc_row(row_id),
        .desc_threshold(threshold),.rd_req(rd_req),.rd_word(rd_word),
        .rd_ready(rd_ready),.publish_req(publish_req),.publish_word(publish_word),
        .publish_ready(publish_ready),.pixels(compact),.pixel_valid(compact_valid),.write_mask(write_mask),
        .aux_write(aux_write),.aux_addr(aux_addr),.aux_data(aux_data),.aperture_retired(aperture_retired),
        .pin_req(pin_req),.pin_write(pin_write),.pin_addr(pin_addr),.pin_data(pin_data)
    );

    integer cycles=-1, title_pass=-1, window_edge=-1;
    integer reads=0, raw_writes=0, metadata=0, replies=0, descriptor_checks=0;
    integer out_index=0, x160_count=0, read_repeats=0, max_occupancy=0, max_resident=0;
    reg [31:0] image [0:6015], gold [0:6015];
    reg [7:0] paths [0:4095];
    reg [55:0] cutref [0:4223];
    reg [7:0] ram_shadow [0:23][0:1023];
    integer old_edge [0:23][0:1023], old_pass [0:23][0:1023];
    reg [23:0] read1=0,read2=0,check_reads=0,prev_req=0,prev_w=0;
    reg [191:0] data1=0,data2=0,check_data=0,prev_d=0;
    reg [239:0] prev_a=0;
    string dir;
    always @(posedge clk) begin
        cycles++;
        if (cycles>90000) $fatal(1,"window watchdog pass=%0d edge=%0d",title_pass,window_edge);
        if (rst) begin
            read1=0; read2=0; check_reads=0; prev_req=0;
        end else begin
            if (wb.pins.pins_valid !== prev_req || wb.pins.pins_write !== prev_w && |prev_req)
                $fatal(1,"launch mask displaced");
            for (integer b=0; b<24; b++)
                if (prev_req[b] && (wb.pins.pins_addr[10*b+:10] !== prev_a[10*b+:10] ||
                    (prev_w[b] && wb.pins.pins_data[8*b+:8] !== prev_d[8*b+:8])))
                    $fatal(1,"pinned macro launch displaced bank=%0d",b);
            prev_req=pin_req; prev_w=pin_write; prev_a=pin_addr; prev_d=pin_data;
            check_reads=read2; check_data=data2;
            read2=read1; data2=data1;
            read1=pin_req & ~pin_write;
            for (integer b=0; b<24; b++) begin
                if (pin_req[b]) begin
                    if (pin_write[b]) begin
                        ram_shadow[b][pin_addr[10*b+:10]]=pin_data[8*b+:8];
                        if (aux_write[b]) metadata++;
                        else if (!p0_enable) begin
                            if (old_pass[b][pin_addr[10*b+:10]] !== int'(pass_id) ||
                                cycles < old_edge[b][pin_addr[10*b+:10]] + 2)
                                $fatal(1,"write before old Q retires p=%0d e=%0d b=%0d w=%0d",
                                    pass_id,window_edge,b,pin_addr[10*b+:10]);
                            raw_writes++;
                        end
                    end else begin
                        data1[8*b+:8]=ram_shadow[b][pin_addr[10*b+:10]];
                        if ((^data1[8*b+:8]) === 1'bx)
                            $fatal(1,"read before write pass=%0d b=%0d w=%0d",pass_id,b,pin_addr[10*b+:10]);
                        reads++;
                        if (rd_repeat) read_repeats++;
                        else begin
                            old_edge[b][pin_addr[10*b+:10]]=cycles;
                            old_pass[b][pin_addr[10*b+:10]]=int'(pass_id);
                        end
                    end
                end
            end
            if (row_take) begin
                if (threshold !== cutref[int'(pass_id)*128+row_id])
                    $fatal(1,"T first mismatch case=%s p=%0d y=%0d got=%h expected=%h",
                        dir,pass_id,row_id,threshold,cutref[int'(pass_id)*128+row_id]);
                descriptor_checks++;
            end
            if ($countones(wb.active)>max_occupancy) max_occupancy=$countones(wb.active);
            if ($countones(wb.arrived)>max_resident) max_resident=$countones(wb.arrived);
        end
        #0.1;
        for (integer b=0; b<24; b++)
            if (check_reads[b]) begin
                if (wb.pins.q_data[8*b+:8] !== check_data[8*b+:8])
                    $fatal(1,"native t+2 Q mismatch p=%0d e=%0d b=%0d got=%h exp=%h",
                           pass_id,window_edge,b,wb.pins.q_data[8*b+:8],check_data[8*b+:8]);
                replies++;
            end
    end

    function automatic bit fixed_wb(input integer p);
        return p==4 || p==8 || p==13 || p==20 || p==27;
    endfunction

    task idle_ports;
        rd_req=0; rd_repeat=0; publish_req=0; aux_write=0; credit_born=0;
    endtask

    task start_scan(input bit active);
        use_aperture=active;
        scan_start=1;
        @(negedge clk);
        scan_start=0;
        if (active)
            while (!wb.row_valid[0]) @(negedge clk);
        else
            while (history.scan) @(negedge clk);
    endtask

    task drain;
        idle_ports();
        while (!aperture_retired || history.scan) @(negedge clk);
        use_aperture=0;
    endtask

    task pinned_window(input integer pass);
        integer f,n,ok, scan_edge, warmup, freezes, cancels, repeats;
        reg [11:0] rd;
        reg [10:0] pub;
        reg [23:0] base_valid,base_write;
        reg [239:0] base_addr;
        reg [191:0] base_data;
        f=$fopen($sformatf("%s/p%0d.txt",dir,pass),"r");
        if (!f) $fatal(1,"missing pin window %0d",pass);
        ok=$fscanf(f,"%d %d",n,credit_capacity);
        if (ok!=2) $fatal(1,"missing window header");
        freezes=0; cancels=0; repeats=0;
        scan_edge=cycles;
        start_scan(1);
        warmup=cycles-scan_edge;
        credit_clear=0;
        for (integer e=0; e<n; e++) begin
            window_edge=e;
            ok=$fscanf(f,"%h %h %h %h %h %h %h %h %h %h",credit_born,rd,pub,aux_write,aux_addr,aux_data,
                        base_valid,base_write,base_addr,base_data);
            if (ok!=10) $fatal(1,"missing edge %0d",e);
            rd_req=rd[11]; rd_repeat=rd[10]; rd_word=rd[9:0];
            publish_req=pub[10]; publish_word=pub[9:0];
            @(posedge clk);
            if (wb.freeze_enter) begin
                freezes++;
                cancels += $countones(wb.freeze_cancel);
                $display("FREEZE case=%s p=%0d e=%0d cancel=%b pending words %0d/%0d",
                         dir,pass,e,wb.freeze_cancel,wb.pins.word_1,wb.pins.word_0);
            end
            if (rd_req && wb.repeat_capture !== rd_repeat)
                $fatal(1,"first recapture address mismatch case=%s p=%0d e=%0d word=%0d",dir,pass,e,rd_word);
            if (wb.repeat_capture) begin
                repeats++;
                $display("REPEAT case=%s p=%0d e=%0d word=%0d slot=%0d",
                         dir,pass,e,rd_word,wb.repeat_slot);
            end
            if (rd_req&&!rd_ready || publish_req&&!publish_ready)
                $fatal(1,"first narrow-window request mismatch case=%s p=%0d e=%0d r=%0d/%0d word=%0d pub=%0d/%0d w=%0d active=%b rows=%b",
                       dir,pass,e,rd_req,rd_ready,rd_word,publish_req,publish_ready,publish_word,
                       wb.active,wb.row_valid);
            if (pin_req !== base_valid || pin_write !== base_write)
                $fatal(1,"first pin mask mismatch %s p=%0d e=%0d req=%h/%h wr=%h/%h",
                       dir,pass,e,pin_req,base_valid,pin_write,base_write);
            for (integer b=0; b<24; b++)
                if (base_valid[b] &&
                    (pin_addr[10*b+:10] !== base_addr[10*b+:10] ||
                     (base_write[b] && pin_data[8*b+:8] !== base_data[8*b+:8])))
                    $fatal(1,"first pin payload mismatch %s p=%0d e=%0d bank=%0d a=%0d/%0d d=%h/%h",
                           dir,pass,e,b,pin_addr[10*b+:10],base_addr[10*b+:10],
                           pin_data[8*b+:8],base_data[8*b+:8]);
            @(negedge clk);
        end
        $fclose(f);
        if (wb.credit.held!=0 || cancels!=repeats)
            $fatal(1,"WB ended with held=%0d cancel=%0d recapture=%0d",wb.credit.held,cancels,repeats);
        credit_clear=1;
        drain();
        $display("PASS CREDIT case=%s p=%0d freezes=%0d canceled=%0d repeats=%0d",dir,pass,freezes,cancels,repeats);
        $display("PASS WB case=%s p=%0d width=%0d->%0d words=%0d->%0d physical_edges=%0d prep_edges=%0d retired=%0d",
                 dir,pass,stored_width,visible_width,read_words,visible_words,n,warmup,aperture_retired);
        bulk_retired=1;
        @(negedge clk);
        bulk_retired=0;
    endtask

    function automatic [7:0] img(input integer y,x);
        int loc;
        loc=y*188+x;
        return image[loc/4][31-8*(loc%4)-:8];
    endfunction

    task p0_window;
        integer f,n,wide_end,ok, pubs, y, k, x;
        reg [10:0] pub;
        reg [23:0] base_valid,base_write;
        reg [239:0] base_addr;
        reg [191:0] base_data;
        f=$fopen({dir,"/p0.txt"},"r");
        ok=$fscanf(f,"%d %d",n,wide_end);
        if (!f || ok!=2 || wide_end!=6065) $fatal(1,"missing p0 header");
        p0_enable=1; load_enable=1; pubs=0;
        for (integer e=0; e<n; e++) begin
            window_edge=e;
            ok=$fscanf(f,"%h %h %h %h %h %h %h %h %h %h",p0_read,p0_words,pub,
                        aux_write,aux_addr,aux_data,base_valid,base_write,base_addr,base_data);
            if (ok!=10) $fatal(1,"missing p0 edge %0d",e);
            in_valid=e<6016;
            in_data=in_valid ? image[e] : 0;
            p0_publish=pub[10];
            @(posedge clk);
            if (in_valid && !in_ready) $fatal(1,"p0 input stalled e=%0d",e);
            if (pin_req!==base_valid || pin_write!==base_write)
                $fatal(1,"first p0 pin mask mismatch %s e=%0d req=%h/%h wr=%h/%h",dir,e,pin_req,base_valid,pin_write,base_write);
            for (integer b=0; b<24; b++)
                if (base_valid[b] && (pin_addr[10*b+:10] !== base_addr[10*b+:10] ||
                    (base_write[b] && pin_data[8*b+:8] !== base_data[8*b+:8])))
                    $fatal(1,"first p0 pin payload mismatch %s e=%0d bank=%0d a=%0d/%0d data=%h/%h",dir,e,b,
                           pin_addr[10*b+:10],base_addr[10*b+:10],pin_data[8*b+:8],base_data[8*b+:8]);
            if (p0_publish) begin
                if (!p0_ready || p0_consumer!==pub[9:0])
                    $fatal(1,"first p0 consumer mismatch %s e=%0d word=%0d/%0d ready=%0d valid=%h/%h halo=%b%b%b%b",dir,e,
                           p0_consumer,pub[9:0],p0_ready,wb.p0.cur_valid,wb.p0.upper_valid,
                           wb.p0.first_valid,wb.p0.left_valid,wb.p0.right_valid,wb.p0.wrap_valid);
                y=pub[9:3]; k=pub[2:0];
                for (integer b=0; b<24; b++) begin
                    x=24*k+b;
                    if (x<188 && (p0_current[8*b+:8] !== img(y,x) || (y>0 && p0_upper[8*b+:8] !== img(y-1,x))))
                        $fatal(1,"first p0 data mismatch %s e=%0d y=%0d x=%0d",dir,e,y,x);
                end
                if (p0_halos !== {img(y,k==7 ? 0 : 24*(k+1)),img(y,k==0 ? 187 : 24*k-1)})
                    $fatal(1,"first p0 halo mismatch %s e=%0d word=%0d",dir,e,p0_consumer);
                pubs++;
            end
            @(negedge clk);
        end
        $fclose(f);
        in_valid=0; load_enable=0; p0_read=0; p0_publish=0;
        drain();
        if (!p0_complete || pubs!=1024 || |wb.p0.cur_valid || |wb.p0.upper_valid)
            $fatal(1,"p0 handoff before last consumer");
        p0_enable=0;
        $display("PASS P0 case=%s raw_edges=%0d full_pin_window=%0d pubs=%0d input_words=6016 shared_capture=384",dir,wide_end,n,pubs);
    endtask

    task append_seam(input integer p);
        integer y;
        for (integer group=31; group>=0; group--) begin
            for (integer i=0; i<4; i++) begin
                y=group*4+i;
                if (y==127) bt_steps[2*i+:2]=0;
                else if (paths[p*128+y+1]>paths[p*128+y]) bt_steps[2*i+:2]=1;
                else if (paths[p*128+y+1]<paths[p*128+y]) bt_steps[2*i+:2]=2;
                else bt_steps[2*i+:2]=0;
            end
            bt_head_x=paths[p*128];
            bt_push=1;
            @(negedge clk);
        end
        bt_push=0;
    endtask

    task egress;
        integer nr, ref_offset, raw_col;
        reg [7:0] column;
        reg [7:0] reference_byte;
        start_scan(1);
        for (integer y=0; y<128; y++) begin
            nr=0;
            for (integer k=0; k<visible_words; k++) begin
                while (nr<read_words && (nr<k+2 || k+1==int'(visible_words))) begin
                    rd_req=1; rd_word=10'(8*y+nr);
                    do @(posedge clk); while (!rd_ready);
                    nr++;
                    @(negedge clk);
                    rd_req=0;
                end
                publish_req=1; publish_word=10'(8*y+k);
                do @(posedge clk); while (!publish_ready);
                if (|write_mask) $fatal(1,"write in final egress p%0d",pass_id);
                for (integer b=0; b<24; b++) begin
                    if (compact_valid[b]) begin
                        ref_offset=out_index%4;
                        reference_byte=gold[out_index/4][31-8*ref_offset-:8];
                        if (compact[8*b+:8] !== reference_byte)
                            $fatal(1,"first egress mismatch %s p=%0d row=%0d k=%0d b=%0d byte=%0d got=%h expected=%h",
                                   dir,pass_id,y,k,b,out_index,compact[8*b+:8],reference_byte);
                        column=8'(24*k+b);
                        raw_col=int'(column)+int'(wb.prefix_rank(wb.out_cut,column));
                        if (raw_col==160) x160_count++;
                        out_index++;
                    end
                end
                @(negedge clk);
                publish_req=0;
            end
        end
        drain();
    endtask

    initial begin
        integer f,ok,n,base;
        if (!$value$plusargs("CASE=%s",dir)) $fatal(1,"need +CASE");
        f=$fopen({dir,"/info.txt"},"r");
        ok=$fscanf(f,"%d",n);
        if (!f || ok!=1) $fatal(1,"bad seam target");
        $fclose(f);
        seam_count=6'(n);
        $readmemh({dir,"/image.hex"},image);
        $readmemh({dir,"/expected.hex"},gold,0,(188-n)*32-1);
        $readmemh({dir,"/paths.hex"},paths,0,n*128-1);
        $readmemh({dir,"/threshold.hex"},cutref,0,(n+1)*128-1);
        repeat(3) @(negedge clk);
        rst=0; frame=1;
        @(negedge clk);
        frame=0;
        p0_window();
        base=0;
        for (integer p=0; p<n; p++) begin
            title_pass=p;
            if (pass_id!==6'(p) || stored_width!==8'(188-base) || pending_n!==3'(p-base) ||
                wrp!==fixed_wb(p) || pp_wrn!==(p+1<n && fixed_wb(p+1)))
                $fatal(1,"case %s p=%0d WB policy disagreement pend=%0d old=%0d pp_wrn=%0d wrp=%0d",
                       dir,p,pending_n,stored_width,pp_wrn,wrp);
            if (fixed_wb(p)) begin
                pinned_window(p);
                base=p;
            end else start_scan(0);
            append_seam(p);
        end
        title_pass=n;
        if (wrp || visible_width!==8'(188-n) || stored_width!==8'(188-base) ||
            pending_n!==3'(n-base))
            $fatal(1,"bad output boundary target=%0d old=%0d remain=%0d",n,stored_width,pending_n);
        egress();
        if (out_index!=(188-n)*128 || descriptor_checks!=(n+1)*128 ||
            (n==32 && x160_count==0) || reads!=replies)
            $fatal(1,"bad final coverage count/out/th/160 %0d %0d %0d %0d",n,out_index,descriptor_checks,x160_count);
        $display("PASS NARROW case=%s seam_count=%0d threshold_rows=%0d output_bytes=%0d old_x160=%0d raw_reads=%0d t2_q=%0d replay_read_bytes=%0d WB_bytes=%0d aux_W=%0d max_pending_tags=%0d max_resident_words=%0d",
                 dir,n,descriptor_checks,out_index,x160_count,reads,replies,read_repeats,raw_writes,metadata,max_occupancy,max_resident);
        $finish;
    end
endmodule
