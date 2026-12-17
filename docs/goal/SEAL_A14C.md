> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# a14c 98r 封版草稿

**試包，禁止交件。** 8700 R3 在 1.560 ns 的 r2r/E/SRAMin/tbout 為 −35/−8/+14/+118 ps，413 個負端點，low STA/SDF [lib value]/[lib value] ps，Qmax 1544 ps。原始 EDFFTRX2 缺有效 QN，見 `exp/a2/dry8700/missing.tsv`。修補後須從新 DB 重做全部檢查。下列試包未套 QN 修復，sim 填 no，LVS 填 fail，無任何通過宣告。

## 版本與內容

- 已驗 v20 tag `be5db139` 對應 `team055_final_v20.tar.gz`，SHA256 `b75922fa813b29d026af731b35af6069371ad3bfb79b567940d811bea8eb5516`。按根目錄 V20_MANIFEST.sha256 逐檔核對。只沿用三份 sim.f 及 spec 格式。舊 mkpkg2.sh、pack.py、vcs.py 寫死 91,155 或舊 golden，不能直接用。
- 單一根目錄 `team055_final/`。01_RTL 放 SCE.v 和 rtl_sim.f，02_SYN 放 area、timing_max、timing_min，03_GATE 放 SCE_syn.v、SDF、gate_sim.f，04_APR 放 final、final.dat（含 MMMC SDC）、SCE.gds、Report 下五個 rpt 及兩份 timing summary，05_POST 放 SCE_pr.v、SDF、post_sim.f，reports 放 design.spec。18 檔入 Git，另外 51 檔在 release，vbin 允許連續分片數隨序列化而變動。TB、合規證據、獨立 syn.tcl、SDC 和工作日誌另存。
- RTL f0022377，syn 3d0b5590，取自 `~/.local/state/r1540x/w1-exec/ocfq/a1a14cv`，見 `exp/a3/seal_a14c/dc.sha256`。PAT0–5 預期 18464/24166/42894/24325/40085/47132，PAT2+5 共 90,026。98r 2016.18 × 1331.68，報表 2,684,906.582 µm²。AT = 90026 × 1.560 × 2684906.582 = 3.77069784e11，比 v20 91155 × 1.560 × 2684906.582 = 3.81798549e11 低 1.239%。此為 PAT2+5 代理值。若實測週期為 10.0/2.60/1.560 ns，spec 總時間為 900260.00/234067.60/140440.56 ns。

## 人工核對（逐項保留最終候選證據）

- [ ] Q22/A62。a14c 本身 1.90 u30 回復 0.10 後 max/min 各 10/10 MET，+10/+90 ps，不須重報。其他候選若原 WNS 在 −40 到 0 ps，可用原網表加 TA SDC 僅改 CYCLE 至 1.94 重報。1.98 另核准才用。逐位元核對原網表，保留原報告、重報 SDC、max/min、report_constraint -all_violators，另查低脈寬與電容。不得混用 1.94/1.98 與本組 1.90 檔案。參照 LEDGER 12/16 03:45、exp/a1/re194/LEDGER.md。
- [ ] fixed u365_fq 37，SDFF 0，R_* 354。DC/reclaim/POST 各 XNX 1（U23733 n42606），SELFLOOP 各 0。逐版跑等價、QN master、clock DEF 和 28 bank pinset 檢查。
- [ ] 8700 的 CTS_ccl_a_inv_00435 是額外 CLKINVX16 → INVX16，非 stock 00674。核對 A/Y CTS_821/820、(68.54,264.37) MY、FILL4+2 六 sites、無 CLK retap 或 USKN/csk，兩視角 56 個 hold。見 exp/a2/eco14/c8700_evidence.md。其他 seed 以實際差異重查。
- [ ] Q19/A57/A59/A65/A66。審查工作 transcript。T3 只改 CYCLE 2.90，保留原 0.5，CTS 後 propagated、reset source latency。不得放寬、設 false/multicycle 或 disable。若用 sadj，最終 timing、SDF、還原後 reportPathGroupOptions 逐組確認 early/late、target、weight 皆 0。保存與寫 SDF 同週期，SI off。
- [ ] 依 COMPLIANCE_1540.md C1–C15 逐項改驗 1.560。原始及解包 STA、1.560 G2、AP ≥20 ps、low ≥887 ps、Qmax ≤1550 ps、56 PERIOD @1.536、P9 784、Q25、place/DRC/conn/antenna、ICV DRC/LVS、A67 RECREM/annotation 逐項留證。LVS 黑盒須人工核 alias、unmatched inst/net/port 均 0。
- [ ] 由解包檔跑 RTL/GATE/POST TA6，POST 原 10ps 及 1ps、307/307 golden、tchk 0。用 exp/a1/a14c/rtl307/strict.tsv 的 candidate 欄，對照 idx.txt 每筆 input/gold/seams。封版時重核 spec 與 TB log，禁止直接繼承 v20 yes/pass。

## 試包與驗證

本次 host4 `/var/tmp/a3seal.CDNi6d80/draft`，壓縮檔 SHA256 `3f77b99eb9c4b805bb6cdcc93feb65d1fc5ea1774c0c49138eecafe238ae4152`。69/69 解包同雜湊。獨立還原 2.90 setup/hold +358/+10 ps，SDF 與網表除產生時間等標頭外一致，A65 三次各五組通過。見 exp/a3/seal_a14c 下 dry.log、verify.txt、restore.txt。僅測試封裝，未以此 tar 跑 ICV 或 TB。

從 repo 根目錄開始，於候選 DB 所在主機確認有 Innovus 空位。使用新工作目錄。DB 指向 stub，省略 .dat。8700 R3 的 c8700r3/sha 是 R1 輸入，R3 自身用 exp/a2/dry8700/from.sha256。

```bash
set -eo pipefail
K=$PWD/exp/a3/seal_a14c
W=$(mktemp -d /var/tmp/a3seal.XXXXXXXX)
D=$W/draft
bash "$K/export.sh" "$W" "${DB:?audited DB stub}"
python3 -I "$K/package.py" pack "$W" "$D"
python3 -I "$K/package.py" verify "$W" "$D"
bash "$K/restore.sh" "$D"
(cd "$D" && sha256sum -c TAR.sha256 && cat qn.tsv)
```

試包 QN 失敗會顯示 BLOCKED。正式版須先審完所有人工項，再用全新輸出目錄，pack 加 `--approved-spec "$SPEC"`，同樣 verify、restore 並用最終 tar 重驗。待補正式 TB、ICV 與發版指令。僅獲准後才由負責人從乾淨工作樹提交 manifest 與 18 份 Git 檔，逐項比 hash，建立新 lightweight tag，推送 main 和 tag，私有 GitHub Release 上傳相同位元的 team055_final_<版本>.tar.gz 並下載複驗。不得覆蓋 v20。
