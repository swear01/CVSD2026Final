# final edits of the 72,72 layout: the sizes kept by the search (gu_s72h58_search), and the last three DFFX2 to DFFX4, whose QN output is used elsewhere
set PINS {IMG_4__u_img/A[3] IMG_5__u_img/A[3] IMG_7__u_img/A[5] IMG_7__u_img/A[3] IMG_23__u_img/D[6] gpq_reg/D u_dp/ge6_reg_5_/D}
setEcoMode -refinePlace false -updateTiming false
ecoChangeCell -inst U5815 -cell NOR2X6
ecoChangeCell -inst U9084 -cell NAND2X6
ecoChangeCell -inst U7220 -cell NAND2X8
ecoChangeCell -inst U5815 -cell NOR2X8
ecoChangeCell -inst idd_reg_23__6_ -cell DFFX4
ecoChangeCell -inst s1_reg_1_ -cell DFFX4
ecoChangeCell -inst oa_reg_29_ -cell DFFX4
refinePlace -preserveRouting true; setEcoMode -refinePlace true
