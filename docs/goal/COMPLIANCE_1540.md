> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# SCE 1.540 ns 送件合規檢查表（規則 → gate / 手動項）

範圍：CVSD 115-1 期末 SCE（team055），宣告 POST-SIM 1.540 ns。每條 TA 裁示與課程規則對應到自動 gate（C1–C15 等）或手動項，並標出 (a) 比規則嚴的 gate、(b) 沒有任何 gate 的規則。
僅文件：未跑 EDA、未 commit、未發文。封版當天逐列勾選；`[ ]` = 待確認，`[x]` = 已驗。

## 來源與縮寫
- `SPEC pN` = docs/materials/115-1_final.pdf（pdftotext 頁尾標號 p.N）。
- `T:n` = ~/agent-memory/projects/cvsd-final-sce/ta-cool-rulings.md 第 n 行。
- `M30/M08/M09/M11:n` = 記憶 project-sce-cool-rulings-1130/1208/1209/1211.md；`IO:n` io-latency-q19；`Q25m:n` sram-gds-nooverlap；`DC:n` compliant-dc；`PG:n` pathgroup-ruling；`DP:n` declared-period-sdf（皆在 ~/.claude/projects/-home-swear01--agent-worktrees-cvsd-final-sce-main/memory/）。
- `CD:id` = ~/.local/state/sce-cool-draft/cool_544882_after1202.md 的 TA 回覆 entry id（12/02 後）。`REM:n` = ~/.local/state/sce-xmodel/remit-r1540-common.md；`SDCTA:n` = remit-sdc-ta-text.md。
- `L:n` = 工作日誌第 n 行（日誌不在這個 repo）；`CK` = r1540x/w3-exec/gates100/bank/ustep868/results/us8d/final/checks.tsv（DRAFT 範例，OVERALL FAIL 僅為該候選未過，不影響 gate 對照）；`AUD` = gates100/signoff/audit.py。
- 使用者 12/13 決定（L:9511）：C15 LVS 與 A67 採「每候選寬鬆篩」（只擋明確錯誤）；嚴格版僅供參考。

## 一、對照表
狀態：覆蓋 / 過嚴（gate 比規則嚴）/ 未覆蓋（無 gate，需手動）/ 部分。

### 1.1 TA 裁示（重點 Q19、Q25、A51、A54、A57、A59、A65、A66、A67）
| 規則ID | 規則內容 | 來源 | 覆蓋的 gate / 手動項 | 狀態 | 備註 |
|---|---|---|---|---|---|
| **Q19** #985664 | 不得 update_io_latency；CTS 後用 propagated clock；I/O delay 仍以 i_clk 為準 | M30:11,20；IO:7-11 | C1（AUD:20 grep `update_io_latency`、`set_clock_latency` 於整個 tree 含 gzip）；C12 tbout>0（+0.02 地板） | 過嚴（兩處） | (1) grep 是單字比對：若出貨樹內有 `set_ccopt_property update_io_latency false`（流程要求，REM 17）會誤擋；目前 0 hits。(2) C12 以 G2 pessimistic（i_clk set_drive 約 69 ps，DP/memory g2-correlation）加 +0.02 地板，TA 規則只要求模擬通過 |
| **Q19** 流程 (b) | 提交 APR SDC = TA 原文 + 只改 CYCLE（2.90）；TA 自己的 `set_clock_latency 0.5` 保留，CTS 後 propagated 覆蓋 | IO:7；REM:36-40；M30:20 | C1：`T3 TA T3 CYCLE 2.90 incl original 0.5`、`sdc_finish/sdc_ship … v20 constraint match` | 覆蓋 | 我方新增的 set_clock_latency 一律 0（含 flow3n:146 的 source-0 迴圈須改 `reset_clock_latency … -clock`，REM:20-24,38-40） |
| **Q25** #986524 | SRAM 實際 GDS 不得重疊；可共用電源但不可疊 ring 金屬 | Q25m:8 | `Q25` gate（`28 macros, no overlap`，tools/nooverlap.py） | 覆蓋 | 合法 pitch 288.11（0.6 µm gap）；ring 帶內放 std cell 無裁示（見 §三 U-05） |
| **A51** | 合成可暫時加嚴（如 u30），最終須符合原 SCE_dc.sdc；Q51 解除 | M09:14；L:8460 | C2 `u30 TA 46-50, uncertainty ['0.30','0.1'], CYCLE 1.90`＋`MET 10/10, VIOLATED=0` | 覆蓋 | `VIOLATED: increase significant digits` 視同負 slack，與規則一致（REM:42-44），非過嚴 |
| **A54** | 模擬週期須為 0.02 倍數；design.spec 寫實際週期（TB 1ns/10ps，#(P/2.0)） | M09:26；L:8460 | `A54 PASS declared ns 1.540`；C3（SDF PERIOD 56 edges @1.536）；C14 在精確週期跑 | 覆蓋 | 1.540 = 77×0.02，無捨入；1.536 為 SRAM SDF min-period，不是宣告週期 |
| **A57** | 任何階段（含暫時）不得放寬或忽略約束；I/O set_false_path 禁；暫時加嚴 OK | M09:15；L:8460 | C1 grep（false_path/multicycle/disable）＋`A57/A66/Q68 MANUAL`（`input transcript review hits=11`） | 部分 | 只有字面 grep；mid-flow CYCLE 改動、暫時放寬行為無自動偵測 → §三 U-01 |
| **A59** | SDF 要用最終 timing 的 CYCLE 寫；不得為寫 SDF 暫改週期 | M09:21；L:8460 | C15 `A59 package and restored SDF @2.90`；`self_sdf extracted == restored` | 覆蓋 | 宣告 1.540 與 SDF CYCLE 2.90 並存依賴 Q22/987657（見 §三 U-07） |
| **A65**（含 A48 991015） | 暫時正/負 path-group slackAdjustment、setupTarget/holdTarget 可用，最終 timing 與 SDF 前須移除 | M11:9；CD:991015 | `A65/A48 PASS`（final / pkg / restored 各 6 groups adjustment/target/weight zero） | 覆蓋 | 規則允許暫時使用，gate 只驗最終歸零（正確） |
| **A66** | set_multicycle_path 禁，連暫時 view 也禁 | M11:10 | C1 grep multicycle；`A57/A66/Q68 MANUAL` | 覆蓋 | A64 同義（M09:27） |
| **A67-1** | `write_sdf -edges check_edge` 可用，但所有 check 須 annotate、不得 disable | M11:11 | `A67`：strict=100% annotation（範例 FAIL min=99.76%）；寬鬆=RN tied high + SDF RECREM 存在；另有 `RN … RECREM=86` MANUAL | 過嚴（嚴格版）/部分（寬鬆版） | 嚴格版 100% annotation 擋了規則本來容許的情形；但規則字面要求「all annotated」，寬鬆篩放行的 0.24% 未註記項須人工列出（§三 U-03） |
| **A67-2** | `-min_period_edges posedge` 可用，值須來自 worst-case SRAM lib | M11:12；L:9063 | C3（PERIOD 1.536 56 行）、C4 | 覆蓋 | SRAM model 預設 $period 3.000 已被 SDF 覆寫 |
| **Q68** | 脈衝 SRAM clock 用 set_sense / disable_clock_gating_check（TA 未答） | M11:13；L:9063 | C1 grep（set_sense、set_disable_clock_gating_check、set_disable_timing）＋ MANUAL | 過嚴（刻意） | 未裁示即保守禁用；`set_disable_timing` 本身 TA 並未點名，但 A57 禁「disable」 |
| Q20 #985659 / Q31 987231 | 儲存只准用提供的 SRAM；std-cell latch 不可存資料；FF 可（需至少 1 顆 SRAM） | M30:9；CD:987231 | `ECO latch non-ICG TLAT count 0 required` | 過嚴（輕微） | 非 ICG 的 TLAT*（如 TLATNX1+CLKAND 型 ICG）TA 未禁，是 MAIN 12/01 規定（M30:22）；用其他 cell 組的 latch 則抓不到 → 另需 RTL/netlist 人工審 |
| Q21 #985768 | 1K LEF 修正於 1151_final_v3；syn.tcl 可加 set_max_area 0 等；**set_ideal_network 禁** | M30:10 | C1 grep ideal_network；C2 `TA 46-50`（AUD:85 檢區內禁用指令） | 部分 | 使用 v3 LEF/GDS 無專屬 gate（§三 U-04） |
| Q22 #985677 | gate-sim 週期可長於合成 CYCLE；合成/APR CYCLE 獨立；design.spec 填 sim 週期 | M30:12 | C2（CYCLE 1.90）、A54、C14 | 覆蓋 | |
| 987657 / 989248 / 989250 (Q13/Q15/A52/A63) | 可改合成/APR/模擬週期；TB 只能改週期；TA 以 design.spec 週期評分 | CD:987657,989248,989250；T:12 | C14 `external TA v3, I_DELAY 1, SHA 28435f2a`；A54 | 覆蓋 | |
| Q4 #981740 | TB posedge race 已由 TA 更新 | T:15 | C14 TB SHA 比對 | 覆蓋 | |
| Q5 #981740 | syn.tcl 只能改 compile 指令（12/02 使用者放寬：L46–50 內任何未禁指令可） | T:13；DC:19 | C2 provenance、AUD:85 | 覆蓋 | 放寬是使用者裁定非 TA 明文；`syn.tcl` 與 TA 在 L46–50 外 byte-identical（DC:24）無獨立列於 CK，歸 C2 provenance |
| Q9/Q16-ii/#983539/#984078 | 1K SRAM 原 LEF 不改；在 GDS 實位接線；conn.rpt 的 SRAM pin unconnected 可接受；可加 M4/VIA3/VIA4 blockage | T:10 | C15 `P9 784 pins … split 0`、LVS 寬鬆篩（SRAM blackbox mismatch 可） | 覆蓋 | geom OBS 違例：使用者 11/30 暫視可接受、TA 未明答（L:1591）→ §三 U-06 |
| Q16-i/iii | die 面積取 Innovus summaryReport | T:11 | C15 `place … DIE … AREA … ROWS 100` | 覆蓋 | |
| Q17 | setup/hold 只看 slow corner | T:12 | C7、C11、C15 `TA TASAVED` | 部分 | C11 hold_max/hold_min 是否含 fast corner 來源未見，若含則比規則嚴 |
| Q18 #984078 | CTS 後可移除 set_ideal_network / latency | REM:38 | C1（grep 要求 0） | 覆蓋 | 與 11/30「APR 禁 ideal_network」並存，以 T3 SDC 為準 |
| 987658 | antenna violation 可豁免 | CD:987658 | C15 `SCE.antenna.rpt pack + restore`（只驗打包） | 覆蓋 | 正式門檻仍取 antenna 0（L:1591、SPEC p.29），gate 未見 0 檢 → 若要 0 須手動 |
| 987659 | 網表內 ANTENNA 模組定義可註解掉 | CD:987659 | 無 | 未覆蓋 | 影響 gate/post-sim 能否跑，非 gate 項 |
| 988483 | SRAM setup/hold 須出現在 SCE_syn.timing_min/max，否則重跑 | CD:988483 | 無 | 未覆蓋 | §三 U-08 |
| 988484 | 只檢查 reset 之後的 timing violation | CD:988484；SPEC p.27 | C14（`tchk 0`、batch n==307） | 部分/過嚴 | 若 gate 對全程 tchk 計 0 則嚴於規則；RN 窗口見 C14 備註（reset 內 RN tchk 為 record-only，L:7995） |
| 988490 | 電源 ring 可在 core 內並於 SRAM 上方 M7/M8 繞 | CD:988490 | 無需 gate（允許項）；ICV DRC | 覆蓋 | |
| 988518 | set_propagated_clock OK；手寫 set_clock_latency 禁 | CD:988518 | C1 | 覆蓋 | 出貨 DB 的 `set_clock_latency -source 0` 疑點 → C1 `extracted … counts [0,0,0]` |
| 988533 (A38-1/2) | CYCLE 須代表 i_clk 真實週期；可加 create_generated_clock；所有 clock domain/跨域路徑須被正確約束且 STA 通過，post-layout sim 不能取代 STA | CD:988533 | C1 `constraint match`（等於不允許加 generated clock）；C7 | 過嚴 + 風險 | 嚴於 A38/A47 的 create_generated_clock 例外；且「STA 在 CYCLE 2.90、sim 在 1.540」的解讀風險見 §三 U-07 |
| 989258 (A43-1/2) | 不得並聯 std-cell 輸出；APR 工具改網表可（buffer/resize/CTS）、人工改合成網表不可 | CD:989258 | `ECO/989675/991025 MANUAL`；C15 LVS top counts 0 | 部分 | 並聯 driver 無專屬 gate（§三 U-02） |
| 989268 | syn.tcl 可加 set_min_delay 修 hold，不得放寬；SDC 僅改 CYCLE | CD:989268；DC:26 | C2、AUD:85 | 覆蓋 | |
| 989675 | Innovus ECO 指令（換/插 cell、重接 clock pin、複製暫存器）算 APR 工具修改，可 | CD:989675；L:9016 | `ECO/989675/991025 MANUAL`（eco_provenance.py） | 覆蓋（手動） | |
| 991009 (A47) | 可用 create_generated_clock 除頻；0.1 uncertainty 同樣適用 | CD:991009 | C1 SDC match | 過嚴 | 目前設計未使用（L:9016） |
| 991025 | Innovus 輸出網表可原樣餵下一輪 APR | CD:991025 | `ECO … MANUAL`；C15 finish/retime parity | 覆蓋（手動） | |
| 991063 (A49) | 建議拆分 ICG fanout；200 ns ICG delay 不合理 | CD:991063 | `RTL/DC MANUAL`（DC-SDF 模擬） | 部分 | 無專屬 gate；以 gate-sim 通過間接涵蓋 |
| A56 | TA 可能重新載入 APR DB | M09:22 | C15 restore＋`retime TA/G2 diff=0` | 覆蓋 | |
| A58 | APR 可移除 0.1 uncertainty | M09:21 | G2 地板（C7/C9–C12 以 unc-0 量測） | 覆蓋 | 規則為允許項 |
| A60/A61/A62 | DC hold 修正指令可用；報表可讀回網表重出；TA 不重跑 syn.tcl | M09:16-18 | C2 provenance、`MET … tar MET` | 覆蓋 | |
| A64 | 禁 set_multicycle_path | M09:27 | C1 grep | 覆蓋 | 同 A66 |
| Q28–30 987235 | IMG02 勿依賴影像假設；最小 cumulative cost 取最小 col；tie：Top > Top-left > Top-right | CD:987235；T:15 | C14 PAT 307 batch exact + golden 比對；`RTL/DC MANUAL` | 覆蓋 | 307 為自家壓力集，比規則嚴屬刻意（隱藏 IMG02 的內部決策須等價，見 memory internal-decision-equiv） |
| Q32 987231 | 可用 negedge register 修 SRAM 輸入；SRAM timing 應註記於 SDF | CD:987231 | C10、A67 | 覆蓋 | |
| Q2 / 手刻 ICG | TLATNCA* ICG 可用（#979385） | M30:9 | ECO latch gate（TLATNCA 屬 ICG 不計） | 覆蓋 | |
| dont_use (T:14) | RF*、RFRD*、TIEHI、TIELO 為 dont_use，常數用 tie insertion | T:14 | `ECO TIEHI 132/132 preCTS addTieHiLo, ECO additions 0` | 部分 | 只檢 TIEHI；RF*/RFRD*/TIELO 無列於 CK（§三 U-09）。TIEHI 檢查為 insertion 類型而非「禁用」，與規則一致 |
| 12/02 使用者 | 合成 L46–50 內未禁指令皆可；不得 +nospecify 出貨 RTL；RTL 須過 TA filelist 原 RTL sim（含 specify） | DC:19,26 | `RTL/DC MANUAL`（RTL 10 ns、DC-SDF、307 exact、SELFLOOP=0） | 覆蓋（手動） | |
| 12/07 使用者 | APR path group/weight、syn group_path 合規（只調優先序） | PG:7-9 | `A65/A48` 零檢 + C1 | 覆蓋 | |

### 1.2 課程規則（PDF）
| 規則ID | 規則內容 | 來源 | 覆蓋的 gate / 手動項 | 狀態 | 備註 |
|---|---|---|---|---|---|
| S-01 | 至少用 1 顆 SRAM（macro 數不得 0） | SPEC p.23 | Q25 `28 macros`；C15 P9 | 覆蓋 | |
| S-02 | gate-level 與 post-layout 無 timing violation（reset 前 10 cycle 可忽略） | SPEC p.27 | C14 | 覆蓋 | 見 988484 列的過嚴疑點 |
| S-03 | 合成 setup slack ≥ 0；僅用 worst-case lib | SPEC p.27 | C2 MET 10/10 | 覆蓋 | |
| S-04 | APR setup/hold slack ≥ 0 | SPEC p.27 | C7、C11、C15 `TA TASAVED setup_wns/hold_wns` | 過嚴 | C7 以宣告週期 unc-0 G2 且帶地板（+0.020，DP:22-28），規則只要求 SDC CYCLE 下 ≥0 |
| S-05 | 每個 pattern ≤ 2,500,000 cycles | SPEC p.27 | 無專屬；golden cycle 比對間接涵蓋 | 未覆蓋 | 實際 4–5 萬 cycle，風險極低但無勾稽 |
| S-06 | DRC/LVS 完全無誤（design.spec：DRC 0、LVS pass）；Performance=0 若 DRC/LVS 錯 | SPEC p.29,p.36 | C15（Innovus geom/conn/antenna 打包、ICV DRC clean、LVS 寬鬆篩） | 過嚴（附加項） | ICV DRC/LVS 是附加診斷（11/30 MAIN 決定，LEDGER 約 L:1272）；LVS 嚴格 812-signal alias 證明（範例 `v20 SRAM-only alias rule`）僅參考，TA 未提供 SRAM CDL |
| S-07 | VDD/VSS ring 各 2 µm、至少 1 組 stripe、follow pin、core filler、輸出 GDSII | SPEC p.28-29 | 無明列（ICV DRC 以 streamOut GDS 為輸入） | 未覆蓋 | §三 U-10 |
| S-08 | 繳交 summaryReport.rpt、SCE_postRoute(.hold).summary、SCE.geom/conn/antenna.rpt | SPEC p.31 | C15 `format 69 files a+rX, manifest diff set()`、`TASAVED` | 部分 | summaryReport.rpt 存在性無單列 |
| S-09 | ADFP：teamID_final → cvsd_hw_team055_final_vk.tar.gz 置於第一位隊員 home；COOL：team055_final_vk.tar.gz；兩邊內容相同 | SPEC p.30-33 | C15 `tar`/`format` 只驗 tar 內容 | 未覆蓋（上傳與檔名） | 檔名/階層/缺檔/內容不符扣 5 分（SPEC p.35）；§三 U-11 |
| S-10 | 報告英文單欄，含演算法、硬體、APR 截圖與 DRC/LVS、效能 | SPEC p.34 | 無 | 未覆蓋 | |
| S-11 | 截止 2026/12/22 13:59:59 (UTC+8)，逾時 0 分 | SPEC p.35 | 無 | 未覆蓋 | 凍結 12/21（GOAL_1540.md） |
| S-12 | Performance = 0 若隱藏 PAT6/PAT7（IMG02, 8–31 / 32 seams）後測失敗；Time=PAT2+PAT5+PAT7 | SPEC p.36-38 | C14 307 batch、`RTL/DC MANUAL` | 覆蓋（代理） | 隱藏圖本身不可測，以壓力集代理 |
| S-13 | design.spec 週期 = 實際模擬週期（RTL / GATE / POST-SIM） | SPEC p.36；CD:989248 | `A54`（僅宣告 POST-SIM） | 部分 | RTL/GATE 週期欄與實跑一致性靠 `RTL/DC MANUAL` |

## 二、Gate 比規則嚴（可能誤擋合規設計；封版前須以規則本文為準判斷）
| Gate | 比規則多要求什麼 | 規則實際要求 | 建議 |
|---|---|---|---|
| C5 SRAM CLK→Q max ≤ period−10 ps（1.530） | 10 ps 邊際 | 無 TA 條文；真實門檻是 Q 弧 < period 否則 VCS 取消 Q（模擬 fail，STA 看不到） | 內部保護，範例 1.534 FAIL；若精確週期 PAT0+PAT2 sim 乾淨且 Q 弧 < 1.540，可裁為警告，需 MAIN 同意 |
| C6 fixed pairs（地板 −31 ps） | 內部結構性限制（輸出 flop 捕捉） | 無條文；僅 sim/STA 通過為準 | 診斷性，不可單獨當法規 gate |
| C7 r2r setup/SPFA（含 +0.020 地板） | 宣告週期 unc-0 STA 要有 20 ps 邊際 | APR 在 SDC CYCLE 的 setup ≥ 0（A58 允許移除 0.1 unc） | 地板是 G2 裁定（DP:22-28），非 TA 規則 |
| C12 tbout > 0（+0.02） | G2 對 i_clk set_drive 悲觀約 69 ps | 模擬通過 | 以 sim 為準，C12 僅預警 |
| C13 pd aperture ≥ +20 ps | 防 STA 看不到的 X 解析 | 無條文 | v18 曾有 +18 放寬先例（memory） |
| C14 307 batch、known-CK 224/224、1 ps 精確週期 | 遠超 PAT0–7 八個 pattern | 規則只要 8 個 pattern 通過 | 刻意，為隱藏 IMG02 與 TB 捨入；1.540 無捨入問題 |
| C14 `tchk 0`（全程 vs reset 後） | 若不排除 reset 窗口 | 988484/SPEC p.27：只看 reset 後 | 查 gate 是否排除前 10 cycle / reset 內 RN tchk |
| C15 LVS 嚴格 alias（812 signals） | SRAM blackbox 全接線 1:1 證明 | design.spec「LVS pass」；TA 無 SRAM CDL | 12/13 使用者：僅參考；寬鬆篩=blackbox-only mismatch + top unmatched 0 |
| C15 ICV DRC clean | 額外 ICV runset（含 M1.S.3 等） | Innovus geom/conn/antenna 0（SPEC p.29,p.31） | 保留（歷史上 ICV 抓到真 short），但 TA 若只看三份 rpt 則屬附加 |
| A67 嚴格 100% annotation（範例 99.76% FAIL） | 全部 tcheck 註記 | A67-1「all checks annotated」；寬鬆版 RN tied high + RECREM=86 | 12/13 使用者採寬鬆；殘餘 0.24% 見 U-03 |
| C1 單字 grep（含 gzip、log） | 任何位置命中即 FAIL（含註解、`update_io_latency false`、`set_disable_timing`） | 只禁實際出貨 SDC/syn.tcl 的指令 | 命中時先人工確認是否出貨檔；`set_disable_timing`/`set_sense` 為保守禁用（Q68 未答） |
| C1 SDC constraint match | 不容許 create_generated_clock | A38-1/A47 允許（但 1.540 設計未用） | 無影響，未使用 |
| ECO TLAT non-ICG = 0 | 禁 TLATNX1+CLKAND 型 ICG | TA 只禁 latch 儲存 | MAIN 12/01 規定（M30:22），非 TA 條文 |

## 三、未被 gate 覆蓋的規則（需手動）
| 編號 | 規則 | 來源 | 手動作法 |
|---|---|---|---|
| U-01 | A57：暫時放寬（mid-flow CYCLE 改動、I/O false_path、disable、正向以外的 slackAdjust 之外之放寬）逐階段審查 | M09:15；L:8510（先前 A57 兩處命中例） | 讀 inn.cmd 全歷史（`MANUAL hits=11` 逐條判定）；確認 CYCLE 僅在 SDC 一處改、無暫改週期寫 SDF |
| U-02 | A43-1 不得並聯輸出；A43-2 不得人工改合成網表 | CD:989258 | 比對 DC 網表與 Innovus 入口網表（tool-only 鏈，DC:24）；LVS/conn 無 multi-driver |
| U-03 | A67-1 全部 check 須註記、不得 disable | M11:11 | 列出寬鬆篩放行的未註記 tcheck（範例 min 99.76%），逐項說明為 RN tied-high；確認 `-edges check_edge` 未 disable |
| U-04 | Q21：使用 1151_final_v3 修正版 1K LEF/GDS（原檔不改） | M30:10；T:10 | sha 比對 sram_1024x8_t13 LEF/GDS 與 TA v3 tar；確認 APR 用此版重繞 |
| U-05 | Q25 延伸：SRAM frame/ring 帶內放 std cell 無裁示 | M08:24；L:7683；草稿 Q-ringband-cells-20261208.md（未送） | 確認無 std cell 落在 SRAM LEF 邊界與 OVERLAP 之間；無 TA 答覆不採用 |
| U-06 | 在 GDS 位置接線的 geom OBS 違例、conn regular open 是否被扣分 | T:10；L:1591（使用者暫視可接受，TA 未明答）；草稿 Q-geom-obs-20261130.md | 單獨列帳（SRAM-OBS 類）；非 SRAM geom/conn 與 antenna 必須 0；ICV 真 short 必須 0 |
| U-07 | A38-2：STA 須在 SDC CYCLE 通過，sim 不能取代 STA；而本設計 APR CYCLE 2.90 / DC 1.90 / 宣告 1.540 | CD:988533；M30:12；CD:989248,989250 | 依 Q13/Q22/987657/989250（週期各自獨立、以 design.spec 週期評分）解讀；封版前由使用者確認接受此解讀風險 |
| U-08 | SRAM setup/hold 須出現在 SCE_syn.timing_min/max | CD:988483 | grep timing 報表含 SRAM CLK/D 檢查；缺則重跑 DC |
| U-09 | dont_use：RF*、RFRD*、TIELO；常數用 tie insertion；FF 原則 posedge | T:14 | netlist 計數 RF*/RFRD*/TIELO=0；negedge FF 僅限 Q32 修 SRAM 輸入 |
| U-10 | ring 2 µm、stripe、follow pin、core filler、GDS 產生 | SPEC p.28-29 | 查 Innovus 腳本/報表與 GDS；檔案存在 |
| U-11 | ADFP/COOL 檔名、階層、兩處內容一致；ADFP 置於第一位隊員 home | SPEC p.30-33,p.35 | 對兩份 tar 做 sha/manifest 比對；ls 確認路徑 |
| U-12 | 報告（英文單欄、4 節）、截止時間、design.spec 全欄 | SPEC p.34-35 | 人工 |
| U-13 | 新 COOL 裁示再掃描（Q25 教訓：漏裁示使全版失效） | Q25m:15；L:8058 | 封版前讀 topic 544882 最新 TA 回覆與公告 |
| U-14 | 最大 cycle 2,500,000、netlist ANTENNA 定義註解（987659） | SPEC p.27；CD:987659 | 記錄各 PAT cycle；確認 sim 可跑 |
| U-15 | QN 修正 swaptr（EDFFXL→EDFFTRXL，RN 接既有 TIEHI）因 cell 變寬，refinePlace 合法化時移動鄰近 FF（dkqa：tsv3_reg_1_ MDFFHQX1，非輸出 FF，(101.20, 926.55) N → (101.20, 930.24) FS，上移 1 row 3.69 µm，CK 同 leaf CTS_856，pins 不變；連帶 ecoRoute 重繞 4 條 bystander net：FE_OFN130227_ro_1、n28232、n59643、pqr[18]） | 989675（Innovus ECO 放置/換 cell 屬 APR 工具修改）；MAIN 12/13（swaptr 須保原 xy、CK 同 leaf、RN 只接既有 TIEHI） | 讀 run.out `W3SWAPTR`/`W3MOVEFF` 與 extra.txt `MOVED`/`BYSTANDER_REROUTE`；確認被移 FF 非輸出 FF、CK leaf 與 pins 不變、無新增 TIEHI（ECO TIEHI additions 0），且移動後 C7/C11/C14 量測已含此擺放 |

## 四、Q 編號涵蓋
- 來源中有裁示內容：Q2、Q3、Q4、Q5、Q9、Q13、Q15–Q22、Q25、Q28–Q33、Q38、Q43、Q47、Q48(=991015)、Q49、Q51（A51）、A52–A54、A56–A67、Q68（未答）。
- 僅見題目引用、無答覆原文：Q7、Q14、Q44、Q46（是 991015/991025 的提問背景）；Q24、Q34（學生題）；Q37（989129 引用）。
- **來源未見**：Q1、Q6、Q8、Q10、Q11、Q12、Q23、Q26、Q27、Q35、Q36、Q39、Q40、Q41、Q42、Q45、Q50、A55（Q52–55 僅見學生題，L:8058）、Q56 答覆（Innovus 版本；僅見學生題）。
- 上列 Q 號與 TA 回覆 entry id 的對應，12/02 前者取自 T/M30 檔，12/02 後者取自 CD；部分 A 編號（A37–A49）以 entry id 標示，因來源未給 A 編號。

## 五、封版當日手動檢查表
前置：以最新 head 的 DRAFT checks.tsv 為底（C1–C15、A54、A65/A48、Q25、ECO、A67 全 PASS 或有書面豁免）。

- [ ] 宣告週期 1.540（0.02 倍數）；design.spec 的 RTL / GATE / POST-SIM 三欄與實跑相符（A54、A52/A63、SPEC p.36）
- [ ] 出貨 SDC：TA 原文 + 只改 CYCLE；無 set_clock_latency（我方新增）、ideal_network、update_io_latency、multicycle、false_path、set_sense/disable（C1，Q19/Q21/A57/A64/A66/Q68）
- [ ] DC：TA v3 syn.tcl 僅 L46–50 改動；timing_max 10/10 MET 且 VIOLATED=0（A51、A62、DC:19-24）；SRAM setup/hold 出現在 syn.timing（988483）
- [ ] APR/SDF：SDF 以最終 CYCLE（2.90）寫出，未暫改週期（A59）；暫時 slackAdjust/target 歸零（A65/A48）；A57 逐階段審查完成（U-01）
- [ ] SDF：`-edges check_edge` 無 disable；未註記 tcheck 逐項說明（A67-1）；SRAM PERIOD 來自 worst lib（A67-2）
- [ ] Sim：外部 TA v3 TB（SHA 28435f2a）在 1.540 精確週期 PAT0–5 golden cycle、307/307、reset 後 tchk 0（S-02，988484）；RTL（週期 10）與 DC-SDF 模擬、SELFLOOP=0
- [ ] 時序 gate：C2–C13 全 PASS；若 C5/C6/C13 以內部邊際為由豁免，需 MAIN 書面同意（§二）
- [ ] SRAM：28 顆無 GDS 重疊（Q25）；原 LEF/GDS 為 v3 且未改（Q21/U-04）；ring 帶內無 std cell（U-05）
- [ ] 網表：無 latch 儲存、TLAT 僅 ICG（Q20）；RF*/RFRD*/TIELO=0（U-09）；TIEHI 為 preCTS insertion
- [ ] ECO：只有 Innovus 指令、re-fed 網表未改（989675/991025）；無並聯 driver、無人工改網表（A43）
- [ ] swaptr 鄰近 FF 移動（U-15）：被移 FF 清單、位移、CK leaf 不變、bystander 重繞清單均有 log 證據（dkqa：tsv3_reg_1_ +1 row）
- [ ] U3 (union3l qall2 .865/.8635, 12/13 X3) 手動項：(1) qcap_* instance groups 已於 post-route 刪除（僅為放置導引，非 TA 規則；刪除前後 51456/51388 inst 與 xy 完全一致、checkPlace 0）；(2) QN 修補（邏輯等價）：lj1_reg_3_ EDFFXL → QN 以 XNOR U30615→MXI2X1 (w3xor_mux)；w2_k7i_reg EDFFTRX1 → QN + INVX1 驅動原 Q net；R_237 DFFTRXL → DFFTRX1（同功能、換較大驅動，退役 DFFTRXL master，CK 同一 leaf net）；(3) ECO bystander reroute ≤8 條非 clock net（swapdff/inv/mux，ecoRoute 副作用；EXTRA_BYS8，名單寫在 extra.txt；u3865 n45652、u38635 n37717/n54503/n56615）；(4) TIEHI 101 皆為 draw 自帶 addTieHiLo（preCTS），ECO 新增 0
- [ ] DRC/LVS：Innovus geom/conn/antenna 打包無誤（SRAM-OBS 類另列帳，U-06）；ICV DRC clean；LVS 寬鬆篩（blackbox-only + top unmatched 0）通過（12/13 決定）
- [ ] APR 內容：ring 2 µm、stripe、follow pin、core filler、GDS 存在（SPEC p.28-29，U-10）
- [ ] 檔案：summaryReport.rpt、SCE_postRoute(.hold).summary、geom/conn/antenna.rpt 在位（SPEC p.31）；69 檔 manifest 無差（C15）
- [ ] 兩份 tar（ADFP cvsd_hw_team055_final_vk、COOL team055_final_vk）內容一致，ADFP 置於第一位隊員 home（SPEC p.30-33）
- [ ] 報告（英文單欄 4 節，SPEC p.34）完成
- [ ] 重讀 COOL topic 544882 與公告：封版前無新裁示（U-13）；A38-2 解讀風險使用者已確認（U-07）
- [ ] GitHub Release + tag；main 在同一步更新到 PRIMARY；新週期封版展示給使用者
- [ ] 截止前完成：2026/12/22 13:59:59（UTC+8），凍結 12/21

- union8 syn.tcl (inside lines 46–50, 12/02 user ruling: unforbidden commands allowed): `set_register_merging [get_cells -hier -filter full_name=~*cwq_fq*] false` + `set_size_only` on the same cells. Not an SDC change; only prevents DC from merging the copy registers. To verify at seal: diff the syn.tcl change against TA v3 syn.tcl is exactly this line.
