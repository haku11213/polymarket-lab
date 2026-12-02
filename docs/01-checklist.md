# 01 清單：工具 / 陷阱 / 指標（請先確認）

## 1. 四個環節，頂尖團隊實際用什麼

### 1.1 資料儲存與時間序列（Orderbook + 成交流）
| 要做的事 | 常用工具 | 白話原因 |
|---|---|---|
| 原始資料永遠不改 | Parquet 檔（按日期/市場分區）+ 物件儲存 (S3/MinIO)；原始 JSON 照存 | 出錯可以從頭重算 |
| 查詢與分析 | DuckDB、Polars、PyArrow | 不用把整包資料讀進記憶體 |
| 時序資料庫 | PostgreSQL + TimescaleDB（或 ClickHouse） | 壓縮好、可按時間分區 |
| 即時收集 | `asyncio` + `websockets`、`httpx`；訊息先進 Redis Streams / NATS / Kafka 再落盤 | 高併發不掉資料 |
| 重建 Orderbook | 「快照 + 增量(delta)」；每則訊息存 `recv_ts`（本機收到時間）與 `exchange_ts`；用 hash/序號檢查缺漏 | 回測才能知道「當時當刻」看得到什麼 |
| 時間點正確 (PIT) | 所有表都有 `valid_from / known_at`（bitemporal）；用 `ASOF JOIN`（DuckDB/Polars `join_asof`） | 避免偷看未來 |
| 資料品質 | Pandera / Great Expectations 驗證 schema | 壞資料進不來 |
| 排程 | Prefect 或 Dagster；版本管理 DVC / lakeFS | 可重現 |

### 1.2 機率校準與基準率
- 模型：Platt scaling、Isotonic regression、Beta calibration、Bayesian logistic、Hierarchical（分類別）Bayes（PyMC / Stan）。
- 套件：`scikit-learn`、`statsmodels`、`scipy`、`PyMC`、`netcal`、`properscoring`。
- 基準率：同類別、同價格區間、同剩餘時間的歷史「實際發生率」；用 Wilson / Beta 區間估信賴區間，樣本少就縮向全體均值（shrinkage）。
- 檢定：Hosmer–Lemeshow、Spiegelhalter Z、可靠度圖 (reliability diagram) + bootstrap 區間。
- 注意「Favourite–longshot bias」：低價合約常被高估。

### 1.3 Edge 偵測
- 公平價：中間價、微價格 (microprice)、深度加權價；扣掉手續費與價差後才算 Edge。
- 模型：Logit 空間的線性/Logit 回歸、梯度提升（LightGBM）、Kalman filter（把價格當有雜訊的機率訊號）、Hawkes process（成交群聚）。
- 微觀結構：訂單流不平衡 (OFI)、Kyle's λ、Amihud、VPIN。
- 因果：事件研究 (event study)、Diff-in-Diff、Synthetic control、工具變數、Double ML（`econml`、`DoubleML`）。
- 多重比較：Benjamini–Hochberg (FDR)、Holm、White Reality Check、Hansen SPA。

### 1.4 防過擬合的回測驗證
- Walk-forward（滾動/擴張窗）。
- Purged K-Fold + Embargo、CPCV（Combinatorial Purged CV）（López de Prado）。
- Deflated Sharpe Ratio、Probability of Backtest Overfitting (PBO)、Minimum Track Record Length。
- Bootstrap：Stationary / Block bootstrap（`arch`）；Permutation test；Placebo test（打亂時間、打亂標籤、假結算日）。
- 工具：`vectorbt`（只做粗篩）、自建事件驅動引擎（細測）、`quantstats` / `empyrical` 做績效、`mlfinlab` 概念（需自行實作）。

## 2. 如何客觀判斷「好或壞」

**資料管線好的標準**
1. 完整度：預期訊息數 vs 實收數 > 99.9%，缺口有記錄。
2. 時序：`recv_ts` 單調、延遲分佈 (p50/p99) 有監控。
3. 重現性：同一份原始資料重跑，輸出 hash 完全一樣。
4. 對帳：重建的 Orderbook 與官方快照比對，誤差 = 0。
5. PIT 測試：隨機抽樣，確認任何特徵只用 `known_at <= t` 的資料。

**回測好的標準**
1. 「已知答案」測試：丟入無 Edge 的隨機策略，期望報酬 ≈ −摩擦成本，p 值均勻分佈。
2. 「已知有 Edge」測試：人工植入訊號，必須能偵測到。
3. 回測 vs 影子模擬 (paper trading，用真實即時資料) 的成交價與損益差，需落在預設誤差帶內。
4. 加大成本 ×2 後績效仍為正（滑價敏感度）。

## 3. 致命陷阱
| 陷阱 | 白話 | 對策 |
|---|---|---|
| Look-ahead bias | 用到當時還不知道的資料（含事後修正的 metadata、事後結算結果） | bitemporal 表、`known_at` 過濾、PIT 測試 |
| 流動性幻覺 | 以中間價成交，或忽略深度只有幾十美元 | 只用當時 Orderbook 撮合，走價（walk the book） |
| 忽略價差/手續費/最小單位 (tick) | 長尾市場價差可達 5–10 ¢ | 逐檔吃單，加費用模型 |
| 自己的市場衝擊 | 你的單會推動價格 | 衝擊模型 + 部位上限 = 深度的 X% |
| 倖存者偏差 | 只看已結算/熱門市場 | 保存所有市場，含取消、無效 (50/50) 結算 |
| 結算風險 | UMA 爭議、延遲、改判 | 單獨建模，資金鎖定時間計入回報 |
| 相關性重複下注 | 10 個市場其實是同一件事（同選舉、同人物） | 事件群組、相關矩陣、群組曝險上限 |
| 多重檢定/資料挖掘 | 試 100 個假設，總會有 5 個「顯著」 | FDR、DSR、記錄所有嘗試次數 |
| 非獨立樣本 | 同一市場的連續價格不是獨立資料 | 以市場/事件為單位 cluster bootstrap |
| 時間戳混亂 | 交易所時間 vs 收到時間 | 回測只能用 `recv_ts + 延遲` |
| 價格 ≠ 機率 | 資金成本、風險溢價、對賭偏好 | 對比基準率，並計入持有期機會成本 |
| 極端事件 | 結算前跳價、跳空 | 壓力測試、隔夜/結算跳空情境 |

## 4. 必備評估指標

**機率品質**：Brier Score（含 Murphy 分解：可靠度/解析度/不確定度）、Brier Skill Score（對比市場價格）、Log Loss、ECE / MCE、校準斜率與截距、AUC（輔助）、對比「市場價」與「基準率」兩條基線。

**交易績效**：淨 PnL、每筆期望值（含信賴區間）、勝率、Profit factor、年化報酬（以資金占用計）、Sharpe / Sortino / Calmar、**Deflated Sharpe**、最大回撤與回撤持續時間、CVaR/ES、Kelly 比例與實際下注比例、換手率。

**執行品質**：有效價差 (effective spread)、實現價差 (realized spread)、Implementation shortfall、滑價 vs 下單量曲線、成交率 / 部分成交率、深度利用率、價格衝擊 (bps/$)、成交後 1/5/60 分鐘價格漂移（逆選擇）。

**穩健性**：滑價敏感度（成本 ×0.5/1/2/3）、延遲敏感度（+0.5s/2s/10s）、參數高原圖（不是單一尖峰）、PBO、CPCV 分佈、分市場類別/月份分群績效、群組曝險集中度、Placebo 通過率、p 值（FDR 校正後）。

**資料管線**：缺漏率、延遲 p50/p99、重建誤差、PIT 違規數、重跑 hash 一致率。

---
**待你確認**：①以上清單有無要增減；②儲存先用「Parquet + DuckDB」（輕量）還是直接上 PostgreSQL/Timescale；③資金規模假設（影響深度/衝擊模型）。
