# Polymarket Lab

一套專注於預測市場（Prediction Market）的量化研究平台。

本專案初期以 Polymarket 為主要資料來源，目標是建立一套符合專業量化研究標準的研究基礎設施，用於：

- 資料蒐集（Data Collection）
- 時間序列管理（Time Series Management）
- 機率校準（Probability Calibration）
- Edge（市場錯價）偵測
- 統計驗證（Statistical Validation）
- 策略回測（Backtesting）
- 模擬交易（Paper Trading）

本專案現階段不進行自動實盤交易。

---

# 專案理念

大多數量化專案失敗的原因不是程式能力不足，而是：

- 資料保存不完整
- 產生資料洩漏（Look-Ahead Bias）
- 過度擬合（Overfitting）
- 回測設計不當
- 缺乏機率校準
- 對市場微結構理解不足

因此本專案遵循以下研究流程：

```text
Data
|
v
Probability
|
v
Calibration
|
v
Edge
|
v
Validation
|
v
Execution
```

只有在前五個環節通過驗證後，才考慮部署交易策略。

---

# 研究問題

本專案希望回答以下問題：

## 機率層面

- 市場價格是否等於真實機率？
- 預測市場是否存在系統性偏誤？
- 預測機率是否需要校準？
- 哪種校準方法效果最好？

## Edge層面

- 是否存在穩定且可重複驗證的市場錯價？
- 哪類型事件最容易發生錯價？
- 錯價是否具有持續性？

## 策略層面

- Edge是否能轉換為實際獲利？
- 是否能通過嚴格的時間序列驗證？
- 是否能承受真實市場摩擦成本？

---

# 系統架構

```text
Polymarket

-> Data Collection

-> Database

-> Feature Engineering

-> Probability Models

-> Calibration

-> Edge Detection

-> Backtesting

-> Validation

-> Paper Trading

-> Live Trading (Future)
```

---

# 專案結構

```text
polymarket-lab/

├── data/
│
├── configs/
│
├── database/
│   ├── connection.py
│   ├── init_db.py
│   └── models.py
│
├── collectors/
│   ├── market_collector.py
│   ├── price_collector.py
│   ├── trade_collector.py
│   └── macro_collector.py
│
├── indicators/
│   ├── momentum.py
│   ├── volatility.py
│   ├── volume.py
│   └── liquidity.py
│
├── strategies/
│   ├── volume_breakout.py
│   ├── momentum_strategy.py
│   ├── mean_reversion.py
│   ├── edge_strategy.py
│   └── cross_market.py
│
├── analyzers/
│   ├── edge_scanner.py
│   ├── probability_gap.py
│   ├── calibration.py
│   └── signal_generator.py
│
├── backtest/
│   ├── engine.py
│   ├── metrics.py
│   ├── validation.py
│   └── report.py
│
├── dashboard/
│   └── streamlit_app.py
│
├── notebooks/
│
├── logs/
│
├── tests/
│
├── README.md
├── requirements.txt
└── main.py
```

---

# Data Layer

## Event Metadata

保存市場基本資訊：

```text
market_id
event_id
title
description
category
created_time
close_time
resolution_time
status
```

用途：

- 事件分類
- 事件生命週期分析
- Time Decay研究

---

## Market State

保存市場狀態：

```text
timestamp
best_bid
best_ask
mid_price
spread
volume
liquidity
```

用途：

- 流動性分析
- Spread分析
- 市場效率研究

---

## Trade Flow

保存逐筆成交資訊：

```text
timestamp
price
size
side
```

用途：

- Order Flow分析
- Toxic Flow分析
- Flow Edge研究

---

## Orderbook

第一階段：

```text
Best Bid
Best Ask
```

第二階段：

```text
Level 5 Depth
```

第三階段：

```text
Full Orderbook Snapshot
```

用途：

- 市場微結構分析
- 流動性建模
- 滑價估計

---

# Probability Layer

本專案核心假設：

```text
市場價格 ≠ 真實機率
```

價格可能受到以下因素影響：

- 流動性不足
- 資訊傳遞延遲
- 投資人情緒
- 羊群效應
- 做市機制
- 市場結構偏差

---

# Calibration Layer

## 必備評估指標

### Brier Score

衡量機率預測誤差。

```text
越低越好
```

---

### Log Loss

衡量機率預測品質。

懲罰過度自信的錯誤預測。

```text
越低越好
```

---

### Expected Calibration Error (ECE)

衡量校準品質。

```text
越低越好
```

---

### Calibration
