-- =============================================================================
-- File        : 01_ddl.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Full DDL for the RETAIL_DW star schema.
--               Creates dimension tables, fact tables, audit/log tables,
--               and all supporting indexes.
-- Run as      : RETAIL_DW @ localhost:1521/FREEPDB1
-- Idempotent  : No. Run against a clean schema or run 99_teardown.sql first.
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 1 · DIMENSION TABLES
-- ─────────────────────────────────────────────────────────────────────────────

-- Date dimension: 2024-01-01 → 2025-12-31 (731 rows).
-- DAY_OF_WEEK is ISO-based (1 = Monday) derived from TRUNC(d,'IW'), not from
-- TO_CHAR(d,'D'), which shifts with NLS_TERRITORY.
-- FISCAL_YEAR / FISCAL_PERIOD: April = period 1, labelled by the year the
-- fiscal year ends (April 2024 → March 2025 = FY2025).
CREATE TABLE dim_date (
  date_key       NUMBER(8)   CONSTRAINT pk_dim_date PRIMARY KEY,
  cal_date       DATE        NOT NULL CONSTRAINT uq_dim_date_cal UNIQUE,
  cal_year       NUMBER(4)   NOT NULL,
  cal_quarter    NUMBER(1)   NOT NULL,
  cal_month      NUMBER(2)   NOT NULL,
  month_name     VARCHAR2(9) NOT NULL,
  iso_week       NUMBER(2)   NOT NULL,
  day_of_week    NUMBER(1)   NOT NULL,   -- 1 = Monday (ISO)
  is_weekend     CHAR(1)     NOT NULL
                   CONSTRAINT chk_dim_date_wknd CHECK (is_weekend IN ('Y','N')),
  fiscal_year    NUMBER(4)   NOT NULL,
  fiscal_period  NUMBER(2)   NOT NULL
);

COMMENT ON TABLE  dim_date              IS 'Date dimension covering 2024-01-01 to 2025-12-31.';
COMMENT ON COLUMN dim_date.date_key     IS 'Surrogate PK in YYYYMMDD format.';
COMMENT ON COLUMN dim_date.fiscal_year  IS 'Fiscal year ending in April-March cycle, labelled by end year. e.g. April 2024 to March 2025 = 2025.';
COMMENT ON COLUMN dim_date.fiscal_period IS 'Fiscal period number. April = 1, March = 12.';
COMMENT ON COLUMN dim_date.day_of_week  IS 'ISO day of week: 1 = Monday … 7 = Sunday. NLS-independent.';

-- Store dimension: 12 stores across 4 regions.
CREATE TABLE dim_store (
  store_key     NUMBER(4)    CONSTRAINT pk_dim_store PRIMARY KEY,
  store_code    VARCHAR2(10) NOT NULL CONSTRAINT uq_store_code UNIQUE,
  store_name    VARCHAR2(60) NOT NULL,
  region        VARCHAR2(30) NOT NULL,
  store_format  VARCHAR2(20) NOT NULL,
  open_date     DATE         NOT NULL,
  sq_ft         NUMBER(6)
);

COMMENT ON TABLE  dim_store            IS '12 stores across London, South East, Midlands, North West.';
COMMENT ON COLUMN dim_store.store_code IS 'Human-readable identifier e.g. STR-07.';
COMMENT ON COLUMN dim_store.region     IS 'London | South East | Midlands | North West.';
COMMENT ON COLUMN dim_store.store_format IS 'High Street | Retail Park | Outlet.';

-- Product dimension: 400 active SKUs across 5 categories.
CREATE TABLE dim_product (
  product_key   NUMBER(6)    CONSTRAINT pk_dim_product PRIMARY KEY,
  sku           VARCHAR2(12) NOT NULL CONSTRAINT uq_sku UNIQUE,
  product_name  VARCHAR2(80) NOT NULL,
  category      VARCHAR2(30) NOT NULL,
  brand         VARCHAR2(40) NOT NULL,
  unit_price    NUMBER(10,2) NOT NULL,
  unit_cost     NUMBER(10,2) NOT NULL,
  is_active     CHAR(1)      DEFAULT 'Y' NOT NULL
                   CONSTRAINT chk_product_active CHECK (is_active IN ('Y','N'))
);

COMMENT ON TABLE  dim_product           IS '400 SKUs across Garden, Kitchen, Lighting, Outdoor Furniture, Home Decor.';
COMMENT ON COLUMN dim_product.unit_price IS 'VAT-exclusive unit selling price at time of data generation.';
COMMENT ON COLUMN dim_product.unit_cost  IS 'Landed unit cost at time of data generation.';

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 2 · FACT TABLES
-- ─────────────────────────────────────────────────────────────────────────────

-- Sales fact: one row per transaction line (basket × product).
-- TXN_ID identifies a basket; multiple lines per basket are expected.
-- All amounts are VAT-exclusive.
CREATE TABLE fact_sales (
  sales_id         NUMBER GENERATED ALWAYS AS IDENTITY
                     CONSTRAINT pk_fact_sales PRIMARY KEY,
  txn_id           NUMBER(10)   NOT NULL,
  date_key         NUMBER(8)    NOT NULL
                     CONSTRAINT fk_fs_date    REFERENCES dim_date(date_key),
  store_key        NUMBER(4)    NOT NULL
                     CONSTRAINT fk_fs_store   REFERENCES dim_store(store_key),
  product_key      NUMBER(6)    NOT NULL
                     CONSTRAINT fk_fs_product REFERENCES dim_product(product_key),
  channel          VARCHAR2(6)  NOT NULL
                     CONSTRAINT chk_fs_channel CHECK (channel IN ('STORE','ONLINE')),
  qty              NUMBER(5)    NOT NULL,
  gross_amount     NUMBER(12,2) NOT NULL,
  discount_amount  NUMBER(12,2) NOT NULL,
  net_amount       NUMBER(12,2) NOT NULL,   -- gross - discount
  cost_amount      NUMBER(12,2) NOT NULL
);

COMMENT ON TABLE  fact_sales              IS 'Transaction-line grain. ~560k rows for 2024-2025.';
COMMENT ON COLUMN fact_sales.txn_id       IS 'Basket identifier. One basket may span multiple products.';
COMMENT ON COLUMN fact_sales.net_amount   IS 'gross_amount - discount_amount. VAT-exclusive.';
COMMENT ON COLUMN fact_sales.cost_amount  IS 'Landed cost of goods sold for this line.';

-- Inventory fact: one row per store × product × Sunday snapshot.
-- Semi-additive on ON_HAND_QTY: sums across stores/products, NOT across time.
CREATE TABLE fact_inventory (
  snapshot_date_key  NUMBER(8) NOT NULL
                       CONSTRAINT fk_fi_date    REFERENCES dim_date(date_key),
  store_key          NUMBER(4) NOT NULL
                       CONSTRAINT fk_fi_store   REFERENCES dim_store(store_key),
  product_key        NUMBER(6) NOT NULL
                       CONSTRAINT fk_fi_product REFERENCES dim_product(product_key),
  on_hand_qty        NUMBER(6) NOT NULL,
  on_order_qty       NUMBER(6) NOT NULL,
  reorder_point      NUMBER(6) NOT NULL,
  CONSTRAINT pk_fact_inventory
    PRIMARY KEY (snapshot_date_key, store_key, product_key)
);

COMMENT ON TABLE  fact_inventory                IS 'Weekly Sunday snapshot grain. ~500k rows for 104 weeks × 12 stores × 400 SKUs.';
COMMENT ON COLUMN fact_inventory.on_hand_qty    IS 'SEMI-ADDITIVE: sum across stores/products only. Use last-snapshot pattern across time.';
COMMENT ON COLUMN fact_inventory.reorder_point  IS 'Fixed reorder point of 10 units across all store-SKU combinations.';

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 3 · OPERATIONAL / AUDIT TABLES
-- ─────────────────────────────────────────────────────────────────────────────

CREATE TABLE etl_run_log (
  run_id       NUMBER GENERATED ALWAYS AS IDENTITY
                 CONSTRAINT pk_etl_run_log PRIMARY KEY,
  started_at   TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  finished_at  TIMESTAMP,
  status       VARCHAR2(10) NOT NULL
                 CONSTRAINT chk_etl_status CHECK (status IN ('RUNNING','SUCCESS','FAILED')),
  message      VARCHAR2(4000)
);

COMMENT ON TABLE etl_run_log IS 'One row per PKG_DW_REFRESH.REFRESH_ALL invocation. Autonomous-transaction writes survive a main-tx rollback.';

CREATE TABLE dq_log (
  dq_id        NUMBER GENERATED ALWAYS AS IDENTITY
                 CONSTRAINT pk_dq_log PRIMARY KEY,
  run_id       NUMBER NOT NULL
                 CONSTRAINT fk_dq_run REFERENCES etl_run_log(run_id),
  check_name   VARCHAR2(60) NOT NULL,
  severity     VARCHAR2(4)  NOT NULL
                 CONSTRAINT chk_dq_sev CHECK (severity IN ('FAIL','WARN')),
  rows_failed  NUMBER       NOT NULL,
  status       VARCHAR2(4)  NOT NULL
                 CONSTRAINT chk_dq_status CHECK (status IN ('PASS','FAIL','WARN')),
  checked_at   TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL
);

COMMENT ON TABLE  dq_log             IS 'One row per DQ check per refresh run.';
COMMENT ON COLUMN dq_log.severity    IS 'FAIL: blocks MV refresh. WARN: logs only.';
COMMENT ON COLUMN dq_log.rows_failed IS 'Number of rows that violated the check. 0 = PASS.';

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 4 · PERFORMANCE INDEXES
-- ─────────────────────────────────────────────────────────────────────────────
-- B-tree only: bitmap indexes suit a truly static DW but lock badly during
-- the weekly data load and cannot be built on a table receiving DML.

CREATE INDEX ix_fs_date    ON fact_sales (date_key);
CREATE INDEX ix_fs_store   ON fact_sales (store_key);
CREATE INDEX ix_fs_product ON fact_sales (product_key);
CREATE INDEX ix_fs_txn     ON fact_sales (txn_id);

CREATE INDEX ix_fi_store   ON fact_inventory (store_key);
CREATE INDEX ix_fi_product ON fact_inventory (product_key);

PROMPT ================================================================
PROMPT  DDL complete. Tables and indexes created for RETAIL_DW.
PROMPT  Next step: run 02_generate_data.sql (allow 2-4 minutes).
PROMPT ================================================================
