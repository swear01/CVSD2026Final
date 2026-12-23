set PINS {IMG_3__u_img/A[3] IMG_4__u_img/A[3] IMG_5__u_img/A[3] IMG_6__u_img/A[5] IMG_7__u_img/A[5] IMG_8__u_img/A[5] IMG_7__u_img/A[3]}
show before $PINS
ecoChangeCell -inst ia_reg_2__5_ -cell DFFHQX4
ecoAddRepeater -term {IMG_6__u_img/A[5]} -cell BUFX20 -loc {215 990} -name V7_NET_C
ecoAddRepeater -term {IMG_4__u_img/A[3] IMG_5__u_img/A[3]} -cell {INVX20 INVX20} -loc {225 990 1100 480} -name {V7_NET_A V7_NET_B}
