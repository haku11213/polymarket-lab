-- 草案：PostgreSQL (+ TimescaleDB 可選)。所有事實表 append-only。
-- recv_ts = 我們收到的時間（回測依此）；exchange_ts = 交易所時間。

CREATE TABLE sources (
  source text PRIMARY KEY,
  description text
);

CREATE TABLE event_groups (
  group_id bigserial PRIMARY KEY,
  source text NOT NULL REFERENCES sources,
  source_event_id text,
  title text,
  category text,
  UNIQUE (source, source_event_id)
);

CREATE TABLE markets (
  market_id bigserial PRIMARY KEY,
  source text NOT NULL REFERENCES sources,
  source_market_id text NOT NULL,
  first_seen_at timestamptz NOT NULL,
  UNIQUE (source, source_market_id)
);

CREATE TABLE market_versions (
  market_id bigint NOT NULL REFERENCES markets,
  known_at timestamptz NOT NULL,
  question text, description text, category text,
  end_time timestamptz, resolution_source text,
  tick_size numeric, min_order_size numeric, fee_bps numeric,
  neg_risk boolean, active boolean, closed boolean,
  raw jsonb,
  PRIMARY KEY (market_id, known_at)
);

CREATE TABLE outcomes (
  outcome_id bigserial PRIMARY KEY,
  market_id bigint NOT NULL REFERENCES markets,
  source_token_id text NOT NULL,
  label text NOT NULL,
  UNIQUE (market_id, source_token_id)
);

CREATE TABLE market_group_map (
  market_id bigint REFERENCES markets,
  group_id bigint REFERENCES event_groups,
  PRIMARY KEY (market_id, group_id)
);

CREATE TABLE book_snapshots (
  outcome_id bigint NOT NULL REFERENCES outcomes,
  recv_ts timestamptz NOT NULL,
  exchange_ts timestamptz,
  seq bigint,
  book_hash text,
  bids jsonb NOT NULL,
  asks jsonb NOT NULL,
  raw_ref text,
  PRIMARY KEY (outcome_id, recv_ts)
);

CREATE TABLE book_deltas (
  outcome_id bigint NOT NULL REFERENCES outcomes,
  recv_ts timestamptz NOT NULL,
  ingest_seq bigint NOT NULL,
  exchange_ts timestamptz,
  side text NOT NULL CHECK (side IN ('BUY','SELL')),
  price numeric NOT NULL,
  size numeric NOT NULL,                 -- 該價位新總量，0 = 刪除
  raw_ref text,
  PRIMARY KEY (outcome_id, recv_ts, ingest_seq)
);

CREATE TABLE trades (
  source text NOT NULL,
  source_trade_id text NOT NULL,
  outcome_id bigint NOT NULL REFERENCES outcomes,
  exchange_ts timestamptz NOT NULL,
  recv_ts timestamptz,
  backfilled boolean NOT NULL DEFAULT false,
  price numeric NOT NULL,
  size numeric NOT NULL,
  taker_side text,
  tx_hash text,
  PRIMARY KEY (source, source_trade_id)
);

CREATE TABLE resolutions (
  market_id bigint PRIMARY KEY REFERENCES markets,
  resolved_at timestamptz NOT NULL,
  known_at timestamptz NOT NULL,
  outcome text NOT NULL CHECK (outcome IN ('YES','NO','VOID','SPLIT','OTHER')),
  payout jsonb,
  dispute_flag boolean DEFAULT false
);

CREATE TABLE ingest_gaps (
  gap_id bigserial PRIMARY KEY,
  channel text NOT NULL,
  outcome_id bigint,
  gap_start timestamptz NOT NULL,
  gap_end timestamptz NOT NULL,
  reason text
);

CREATE TABLE trials (
  trial_id bigserial PRIMARY KEY,
  hypothesis_hash text NOT NULL,
  config jsonb NOT NULL,
  code_hash text NOT NULL,
  data_version text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  metrics jsonb
);

CREATE INDEX ON trades (outcome_id, exchange_ts);
CREATE INDEX ON book_snapshots (recv_ts);
CREATE INDEX ON market_versions (known_at);
-- TimescaleDB 可選：SELECT create_hypertable('book_deltas','recv_ts'); 同理 trades, book_snapshots
