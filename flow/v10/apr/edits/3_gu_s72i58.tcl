# second edit of the 72,72 layout, on gu_s72h58 (routed): end ia_reg_2__2_ was -0.008 in PrimeTime (Innovus +0.019); its last gate is an OAI222XL with [lib value] ns
set PINS {ia_reg_2__2_/D fo1_reg/D ufr_reg_4_/D IMG_4__u_img/A[3] IMG_5__u_img/A[3] IMG_7__u_img/A[5] IMG_7__u_img/A[6] IMG_7__u_img/A[3] IMG_23__u_img/D[6] gpq_reg/D u_dp/ge6_reg_5_/D}
setEcoMode -refinePlace false -updateTiming false
ecoChangeCell -inst U14783 -cell OAI222X1
refinePlace -preserveRouting true; setEcoMode -refinePlace true
