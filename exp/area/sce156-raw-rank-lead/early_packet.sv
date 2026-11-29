module early_packet (
    input wire active, enable,
    input wire [68:0] prior, state_after,
    input wire [2:0] band,
    input wire [7:0] directory_iqr,
    output wire [68:0] state_d,
    output wire [5:0] packet,
    output wire valid
);
    wire [7:0] saved = prior[49:42];
    wire [5:0] offset = {prior[0],prior[8],prior[53:50]};
    wire [2:0] hit = {prior[33],prior[4],prior[3]};
    wire k16 = band != 3'd7;
    wire raw_directory = prior[32:29] == 0;
    wire dir_wait = prior[64] && raw_directory;
    wire dir_capture = prior[56] && raw_directory;
    wire dir = prior[62] && raw_directory;
    wire bits_r = prior[60];
    wire [3:0] quotient = prior[14:11];

    // q = floor(R/12) is already available at the directory issue. Write
    // its carry prefixes during DIR_WAIT, before either IQR field is used.
    // The same format is written alongside bitmap adjust at BITS_R.
    // Bit 6 remains zero until the actual directory packet is assembled.
    wire [4:0] rank_prefix = {
        (&quotient), 1'b0, !(|quotient[3:1]), !(|quotient[2:1]), !quotient[1]
    };
    wire [2:0] adjust = offset[2:0] + {quotient[2]^quotient[0],quotient[1:0]};
    wire [2:0] delta_hi = saved[2:0];
    wire [1:0] col_lo = prior[35:34];
    wire z = col_lo == 0;
    wire dir_three = delta_hi==4 || delta_hi==5 || (delta_hi==6 && k16 && z);
    wire dir_one = delta_hi==2 || delta_hi==3 || (delta_hi==1 && !(k16 && z));
    wire dir_wrap = saved[7] &&
        (delta_hi==0 || (delta_hi==7 && col_lo[1] && (k16 || col_lo[0])) ||
         (delta_hi==1 && k16 && z));
    wire dir_straight = k16 ? (delta_hi==4 && z) :
        ((delta_hi==4 && col_lo==1) || (delta_hi==3 && col_lo==3));

    wire crossed = hit[2] && (!k16 || |hit[1:0]);
    wire borrow = k16 && hit==0;
    wire dec1 = dir || delta_hi==0 || delta_hi==1 ||
        (delta_hi==7 && !borrow) || (delta_hi==2 && borrow);
    wire dec2 = dir ? dir_three : delta_hi==6 || (delta_hi==7 && borrow);
    wire odd = dir ? dir_three || dir_one :
        delta_hi==6 || delta_hi==1 || ((delta_hi==7 || delta_hi==2) && borrow) ||
        ((delta_hi==0 || delta_hi==3) && crossed) || delta_hi==4;

    // Subtracting 1 borrows into bit 1 iff q0==0. Subtracting 2
    // always borrows into bit 1. The higher borrow prefixes are stored.
    wire high_borrow = dec2 || (dec1 && !quotient[0]);
    wire [3:0] coarse = quotient ^ {
        saved[4] && high_borrow, saved[3] && high_borrow,
        high_borrow, dec1 && !dec2
    };
    wire [4:0] group_id = (saved[5] && high_borrow) ? 5'd31 : {coarse,odd};
    wire bmp_wrap = (offset==60 && (k16 ? hit>=6 : hit==7)) ||
                    (offset==61 && (k16 ? hit<=4 : hit<=3));
    wire [4:0] bitmap_delta = {offset[1:0],hit}-{prior[24:21],1'b0};
    wire bmp_straight = k16 ? bitmap_delta==5'd16 : (bitmap_delta==5'd15 || bitmap_delta==5'd17);
    wire dir_ready = prior[65] && !enable && saved[6];
    assign packet = dir_ready ? saved[5:0] : {bmp_wrap,group_id};
    assign valid = active && ((enable && prior[63] && !bmp_straight) || dir_ready);

    wire [4:0] checkpoint_hi = (active && dir) ? {1'b0,!dir_straight,dir_wrap,group_id[4:3]} :
        (active && (bits_r || dir_wait)) ? rank_prefix : state_after[49:45];
    wire [2:0] checkpoint_lo = (active && dir) ? group_id[2:0] :
        (active && bits_r) ? adjust :
        (active && dir_capture) ? directory_iqr[4:2]-prior[25:23] : state_after[44:42];
    assign state_d = {state_after[68:50],checkpoint_hi,checkpoint_lo,state_after[41:0]};
endmodule
