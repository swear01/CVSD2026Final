// Agent hours per day (Taipei): [date, Claude, Codex, others]. Source: `hapi usage --json`, sessions of this project, EDA run time not included.
window.DAILY = [["11/21", 0, 0, 0.5],
["11/22", 0, 0, 0],
["11/23", 0, 0, 0],
["11/24", 0, 0, 0],
["11/25", 0, 0, 0],
["11/26", 0, 0, 0],
["11/27", 0, 18.2, 0],
["11/28", 0, 54.6, 0],
["11/29", 0.8, 57.1, 0],
["11/30", 47.0, 6.5, 0],
["12/01", 50.6, 3.4, 0.0],
["12/02", 41.1, 35.3, 0],
["12/03", 23.3, 5.8, 0],
["12/04", 5.8, 12.2, 0],
["12/05", 4.3, 12.5, 0],
["12/06", 9.8, 0.8, 0],
["12/07", 14.1, 0.2, 0],
["12/08", 9.4, 0.2, 0],
["12/09", 3.7, 0, 0],
["12/10", 47.7, 0.2, 1.1],
["12/11", 4.7, 14.2, 1.1],
["12/12", 2.6, 65.6, 1.5],
["12/13", 31.2, 1.3, 0.0],
["12/14", 13.8, 0, 0.1],
["12/15", 9.9, 8.8, 0],
["12/16", 8.3, 16.9, 0],
["12/17", 7.5, 0.5, 0],
["12/18", 4.9, 0, 0.4],
["12/19", 1.8, 0, 0],
["12/20", 6.9, 0.3, 0],
["12/21", 5.0, 0.7, 0],
["12/22", 6.3, 5.3, 0],
["12/23", 120.9, 2.6, 0]];
// Submitted versions: [name, A x T / 1e11, cycles PAT2 + PAT5, period ns, die mm^2]. Source: wiki, Results.
window.VERSIONS = [['v6',3.857,90026,1.60,2.677],['v7',3.628,60819,1.74,3.428],['v8',3.453,60819,1.64,3.462],['v9',3.336,60388,1.58,3.496],['v10',3.263,59648,1.58,3.462],['v11',3.221,59648,1.56,3.462],
['v12',3.204,59501,1.56,3.451],['v13',3.200,59437,1.56,3.451],['v14',3.184,59437,1.56,3.434],['v15',3.152,57691,1.56,3.502],['v16',3.112,57691,1.54,3.502]];
// What each version changed, and its A x T against the version before. Source: wiki, Versions-v7-v16.
window.STEPS = [['v7', 'New architecture', '−5.9%'], ['v8', 'Inverters before the SRAM clocks', '−4.8%'], ['v9', 'First DP during the input', '−3.4%'], ['v10', 'Write back only what changed', '−2.2%'], ['v11', 'Faster SRAM outputs, 1.56 ns', '−1.3%'],
['v12', 'Earlier control, tighter SRAMs', '−0.6%'], ['v13', 'One cycle less per seam', '−0.1%'], ['v14', 'Two rows of cells less', '−0.5%'], ['v15', 'Better windows, predictor', '−1.0%'], ['v16', '1.54 ns', '−1.3%']];
// Failing setup endpoints at 1.54 ns, best routed layout so far (Dec. 23, 18:00 to 22:00; the work stopped at 42 and went on at 20:23). Source: wiki, What-Failed, and the session log of that evening.
window.ENDS = [113, 66, 50, 42, 40, 31, 26, 24, 15, 14, 13, 12, 6, 3, 0];
// The designs from after the deadline, none of them submitted. v28.2 to v28.5 are wrong on some legal images (with a row every 5 cycles the write-back queue can overflow): 1 of 301 constructed ones; the submitted chip and v28.1 have all 301 right (the full stress test of v28.1 is not finished). v28.6 has the fix (a row does not start in the cycle in which the next row begins to need a second place in the queue) and passes 4,301 of 4,301 in RTL simulation. v28.1 to v28.6 break three rules of the course: o_in_ready and o_out_valid become 0 after the second rising edge of i_clk in reset (A162), the hold fix was done in a second synthesis session (A178, A180), and syn.tcl is changed outside the allowed part (A172, A173). v28.7 repairs these three (72,834 cycles is after layout, 72,832 in RTL as before; same score as v28.6, so the talk shows only v28.7). After layout with SDF it gives correct output for the 6 public and 7 extreme images at 1.10 ns with no timing violation; 4,301 of 4,301 in RTL simulation; an audit by a separate AI session, not by the course staff, found no broken rule. It is an experiment too: not submitted, no GDS, nothing run on ADFP. 
// v28.8 is the newest: 1.04 ns, 71,448 cycles after layout, 2.6487e11, 14.9 % below the submitted chip. After layout the same 13 images are right at 1.04 ns with no timing violation. The other checks above belong to v28.7, not to v28.8 (see README.md). Not submitted, no GDS. Source: GitHub Releases v28.1 to v28.8.
// steps: [release, A x T / 1e11, cycles PAT2 + PAT5, outside clock period in ns]. The last one is the newest. paths: endpoints too slow at 1.06 ns after the clock tree, same netlist, old SRAM places against the ring.
window.AFTER = { steps: [['v28.1', 2.992, 73945, 1.16], ['v28.2', 2.852, 73009, 1.12], ['v28.3', 2.801, 73009, 1.10], ['v28.4', 2.750, 73009, 1.08], ['v28.5', 2.744, 72832, 1.08], ['v28.7', 2.795, 72834, 1.10], ['v28.8', 2.649, 71448, 1.04]], paths: [111, 33],
  // For the boxes at the end of the scene `gain`, same units as VERSIONS: [die mm^2, time PAT2 + PAT5 in us, outside clock in ns] of v28.1, v28.7 and v28.8. v28.2 to v28.5 are wrong on some images and are left out.
  boxes: [[3.4881, 85.776, 1.16], [3.4881, 80.117, 1.10], [3.5646, 74.306, 1.04]] };
// The QR code on the last page: https://swear01.github.io/cvsd-final-sce/ , version 4, error correction Q, one hex number per row, highest bit on the left (made with segno).
window.QR = ['1fdcef77f','104919d41','174fddf5d','1742a155d','175294f5d','105fbd941','1fd55557f','000224800','0fe97d231','1e35c7e6d','0dcff40d4','193190d9f','0c64665bb','170ce1a6b','1df4ea8ea','03052bdcc','02648e1b1','0a3fe7aed','0e4a880b6','1239c1c7e','1df4b45b9','173cf8245','1463f451a','131548aee','15f38d7f9','0011c7915','1fd041f56','105618f1d','17519a1fb','175ea0a9d','1750dd7e0','1051ebc5c','1fc2e27aa'];
