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
// The version of Dec. 16 (internal tag v20.2), before all submitted versions; its area comes from A x T / (cycles x period). Source: wiki, Results.
window.EARLY = ['Dec. 16',4.210,91155,1.72,2.685];
// What each version changed, and its A x T against the version before. Source: wiki, Versions-v7-v16.
window.STEPS = [['v7', 'New architecture', '−5.9%'], ['v8', 'Inverters before the SRAM clocks', '−4.8%'], ['v9', 'First DP during the input', '−3.4%'], ['v10', 'Write back only what changed', '−2.2%'], ['v11', 'Faster SRAM outputs, 1.56 ns', '−1.3%'],
['v12', 'Earlier control, tighter SRAMs', '−0.6%'], ['v13', 'One cycle less per seam', '−0.1%'], ['v14', 'Two rows of cells less', '−0.5%'], ['v15', 'Better windows, predictor', '−1.0%'], ['v16', '1.54 ns', '−1.3%']];
// Failing setup endpoints at 1.54 ns, best routed layout so far (Dec. 23, 18:00 to 22:00; the work stopped at 42 and went on at 20:23). Source: wiki, What-Failed, and the session log of that evening.
window.ENDS = [113, 66, 50, 42, 40, 31, 26, 24, 15, 14, 13, 12, 6, 3, 0];
// The last version. last.py writes this line from last.json: do not edit it here.
window.LAST = {"name": "v28.11", "cycles": 69765, "ns": 1.04, "area": 3.564560369, "score": 2.5863};
// The designs from after the deadline: v28.1, v28.7 and the last one. Details and sources: README.md.
// steps: [release, A x T / 1e11, cycles PAT2 + PAT5, outside clock period in ns]. paths: endpoints too slow at 1.06 ns after the clock tree, same netlist, old SRAM places against the ring.
// boxes, for the end of the scene `gain`, same units as VERSIONS: [die mm^2, time PAT2 + PAT5 in us, outside clock in ns].
window.AFTER = { steps: [['v28.1', 2.992, 73945, 1.16], ['v28.7', 2.795, 72834, 1.10], [LAST.name, LAST.score, LAST.cycles, LAST.ns]], paths: [111, 33],
  boxes: [[3.4881, 85.776, 1.16], [3.4881, 80.117, 1.10], [LAST.area, LAST.cycles * LAST.ns / 1000, LAST.ns]] };
// The QR code on the last page: https://swear01.github.io/CVSD2026Final/ , version 4, error correction Q, one hex number per row, highest bit on the left (made with segno).
window.QR = ['1fc8b777f','1055f8e41','175cc765d','174bc455d','17491c15d','104f38541','1fd55557f','000c9a200','0ecb99f06','1d0d7fe6d','0be465379','0b197a0e9','0ff4f351b','0b0ab9186','14606f45c','1e96acecc','1067b5ad8','1d0e0df5b','18711cc36','052558353','0a4212c9f','1d8c410c5','054503e77','0a993175a','15c8df5fd','00199eb18','1fc0e3b50','1058acf1d','1749673f6','17563272b','175f547e0','1055a9571','1fc31e8d8'];
