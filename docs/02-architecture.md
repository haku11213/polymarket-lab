# 02 架構設計與第一階段計畫

## 1. 目錄結構

```
polymarket-lab/
├── data/                       # 不進 git（用 DVC / 物件儲存）
│   ├── raw/                    # L0：原始，只增不改。raw/<source>/<channel>/dt=YYYY-MM-DD/*.jsonl.zst
│   ├── normalized/             # L1：統一 schema 的 Parquet（markets, trades, book_snapshots, book_deltas, resolutions）
│   ├── features/               # L2：特徵/訊號，每個版本一個資料夾 features/<name>/v<N>/
│   ├── backtests/              # 回測輸出：runs/<run_id>/{config.yaml,trades.parquet,metrics.json}
│   └── reports/                # 評估報告（HTML/MD）
├── src/pmlab/
│   ├── adapters/               # 每個市場一個資料夾：polymarket/, (kalshi/, manifold/ ...)
│   │   ├── base.py             # MarketAdapter 抽象介面
│   │   └── polymarket/{gamma.py,clob_rest.py,clob_ws.py,mapper.py}
│   ├── ingest/                 # 收集器、重連、序號檢查、寫 raw
│   ├── storage/                # 寫入/讀取、分區、schema 版本
│   ├── normalize/              # raw → normalized（純函式、可重跑）
│   ├── book/                   # Orderbook 重建、撮合模擬（回測與即時共用）
│   ├── features/               # 特徵（必須宣告 as_of 參數，禁止讀未來）
│   ├── models/                 # 校準、機率模型、edge 估計
│   ├── backtest/               # 引擎、費用模型、衝擊模型、倉位/風控、結算
│   ├── validation/             # walk-forward、purged CV、placebo、FDR、DSR
│   ├── reports/                # 報告生成
│   ├── tools/                  # Model-friendly API（見 §4）
│   └── cli.py
├── sql/schema.sql
├── tests/{unit,pit,golden,sim}/ # pit = 時間點洩漏測試；golden = 已知答案
├── configs/                    # YAML：資料源、費用、風控、實驗
└── docs/
```

規則：①層與層只能單向依賴（raw→normalized→features→backtest）；②每層輸出帶 `schema_version` 與 `code_hash`；③策略不得直接讀 raw。

## 2. Schema 設計重點（完整見 `sql/schema.sql`）

核心概念：**事實 append-only + 兩種時間**
- `exchange_ts`：交易所說的時間；`recv_ts`：我們收到的時間。回測以 `recv_ts` 為準（再加模擬延遲）。
- 事件元數據（標題、結算規則、結束時間）會被修改 → 用 `market_versions` 存每個版本與 `known_at`，不覆蓋。
- Orderbook：每 N 秒/每次重連存完整快照 `book_snapshots`，中間存 `book_deltas`（含序號與 hash）。重建任一時刻 t = 取 t 之前最近快照 + 套用 `recv_ts <= t` 的 delta。重建後與官方 hash 比對。
- 成交：`trades` 唯一鍵 (source, trade_id)，冪等寫入，避免重複。
- 結算：`resolutions` 單獨一張，含 `resolved_at`、`outcome`（含 void/50-50）、`dispute_flag`。
- 事件群組：`event_groups` 與 `market_group_map`，用於相關性風控（同事件/同主題）。
- 多市場擴充：所有表都有 `source`（'polymarket'...）與 `market_id`（內部穩定 ID）+ `source_market_id`。

## 3. Adapter 介面

```python
class MarketAdapter(Protocol):
    source: str
    def list_markets(self, since: datetime) -> Iterable[RawMarket]: ...
    def fetch_trades(self, market_id: str, start: datetime, end: datetime) -> Iterable[RawTrade]: ...
    def fetch_book_snapshot(self, token_id: str) -> RawBook: ...
    def stream(self, token_ids: list[str]) -> AsyncIterator[RawMessage]: ...   # WebSocket
    def to_normalized(self, raw: RawMessage) -> NormalizedRecord: ...          # 純函式
    fee_model: FeeModel      # 各平台手續費
    tick_rule: TickRule      # 最小跳動單位
    settlement_rule: SettlementRule
```
新增市場 = 新增一個 adapter + 對應 mapper，上游引擎不用改。Polymarket 資料源：Gamma API（市場/事件元數據）、CLOB REST（Orderbook、價格歷史）、CLOB WebSocket market channel（即時簿與成交）、Data API（成交）。細節以官方文件為準，實作前需再核對。

## 4. Model-friendly 工具介面（不讀整包資料）

原則：每個工具**回傳摘要 + 小樣本 + 資料位置**，有 `limit`、`as_of`，結果不超過固定大小；全部可由 Python 與 CLI 呼叫，輸出 JSON。

CLI：
```
pmlab catalog markets --category politics --status open --limit 20
pmlab describe market <market_id>                # 元數據、資料涵蓋時段、缺漏率
pmlab book at <market_id> --ts 2025-01-01T12:00:00Z --depth 10   # 當時當刻簿
pmlab liquidity <market_id> --start .. --end .. --size 500      # 吃 $500 的平均滑價
pmlab query "SELECT ..." --max-rows 100          # DuckDB 唯讀，強制 LIMIT
pmlab calibrate --category sports --horizon 24h  # 校準曲線摘要
pmlab hypothesis run configs/hypo_overreaction.yaml
pmlab backtest run configs/strat.yaml --run-id auto
pmlab backtest show <run_id> --section metrics|trades|failures
pmlab validate leakage --feature <name>          # PIT 測試
pmlab health ingest                              # 缺漏率、延遲
```
Python：`pmlab.tools.catalog / describe / book_at / liquidity / query / calibrate / run_hypothesis / run_backtest / get_report`，每個函式有 docstring、型別與 JSON-schema，可直接當作 LLM tool。

## 5. 第一階段實作計畫（資料搜集與儲存）

| 步驟 | 內容 | 驗收 |
|---|---|---|
| 1 | 專案骨架、`pyproject.toml`、pre-commit、CI | CI 綠 |
| 2 | `sql/schema.sql` + Parquet schema（Pandera） | 空表建立成功 |
| 3 | Polymarket Gamma 元數據收集（含 `market_versions`） | 重跑冪等 |
| 4 | CLOB REST 歷史成交與價格歷史回補 | 與官方筆數對帳 |
| 5 | WebSocket 收集器：重連、心跳、序號檢查、寫 raw（zstd jsonl） | 24h 缺漏率 < 0.1% |
| 6 | Normalizer：raw → Parquet（純函式） | 同 raw 兩次輸出 hash 相同 |
| 7 | Orderbook 重建器 + 與官方快照對帳 | 重建誤差 = 0 |
| 8 | `catalog/describe/book/query/health` 工具 | 可在不讀整包資料下回答問題 |
| 9 | PIT 與資料品質測試 | 全過 |

第一階段不做策略與回測（見 03）。
