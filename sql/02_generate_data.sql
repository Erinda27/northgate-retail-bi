-- =============================================================================
-- File        : 02_generate_data.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Deterministic sample data generation.
--               Seed 42 → everyone who clones the repo gets identical row
--               counts and headline figures, making reconciliation portable.
-- Run as      : RETAIL_DW @ localhost:1521/FREEPDB1
-- Runtime     : ~2–4 minutes on a modern laptop SSD.
-- Prerequisites: 01_ddl.sql must have completed successfully.
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 0 · DETERMINISTIC SEED
-- DBMS_RANDOM.VALUE inside a CTE that the optimiser merges evaluates twice
-- and can produce inconsistent column values in the same row. All random
-- values are therefore materialised into staging tables first.
-- ─────────────────────────────────────────────────────────────────────────────
BEGIN DBMS_RANDOM.SEED(42); END;
/

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 1 · DIM_DATE  (731 rows: 2024-01-01 → 2025-12-31)
-- ─────────────────────────────────────────────────────────────────────────────
INSERT INTO dim_date (
  date_key, cal_date, cal_year, cal_quarter, cal_month, month_name,
  iso_week, day_of_week, is_weekend, fiscal_year, fiscal_period
)
SELECT
  TO_NUMBER(TO_CHAR(d, 'YYYYMMDD'))                                AS date_key,
  d                                                                AS cal_date,
  EXTRACT(YEAR  FROM d)                                            AS cal_year,
  TO_NUMBER(TO_CHAR(d, 'Q'))                                       AS cal_quarter,
  EXTRACT(MONTH FROM d)                                            AS cal_month,
  TRIM(TO_CHAR(d, 'Month', 'NLS_DATE_LANGUAGE=ENGLISH'))           AS month_name,
  TO_NUMBER(TO_CHAR(d, 'IW'))                                      AS iso_week,
  -- ISO DOW: Monday=1, using TRUNC(d,'IW') which is always Monday
  d - TRUNC(d, 'IW') + 1                                          AS day_of_week,
  CASE WHEN d - TRUNC(d, 'IW') >= 5 THEN 'Y' ELSE 'N' END        AS is_weekend,
  -- Fiscal year: April of year Y to March of year Y+1 is FY(Y+1)
  EXTRACT(YEAR FROM ADD_MONTHS(d, 9))                              AS fiscal_year,
  -- Fiscal period: April = 1 … March = 12
  MOD(EXTRACT(MONTH FROM d) + 8, 12) + 1                          AS fiscal_period
FROM (
  SELECT DATE '2024-01-01' + LEVEL - 1 AS d
  FROM   dual
  CONNECT BY LEVEL <= (DATE '2025-12-31' - DATE '2024-01-01' + 1)
);

COMMIT;
PROMPT  DIM_DATE loaded: &[SELECT COUNT(*) FROM dim_date] rows (expected 731).

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 2 · DIM_STORE  (12 rows)
-- 3 stores per region, formats cycle: High Street / Retail Park / Outlet.
-- STR-07 is intentionally given thin stock in FACT_INVENTORY to seed the
-- stockout finding.
-- ─────────────────────────────────────────────────────────────────────────────
DECLARE
  TYPE t_list IS TABLE OF VARCHAR2(30);
  v_regions t_list := t_list('London','South East','Midlands','North West');
  v_formats t_list := t_list('High Street','Retail Park','Outlet');
BEGIN
  FOR i IN 1 .. 12 LOOP
    INSERT INTO dim_store (
      store_key, store_code, store_name,
      region, store_format, open_date, sq_ft
    ) VALUES (
      i,
      'STR-' || LPAD(i, 2, '0'),
      'Northgate ' || v_regions(CEIL(i / 3)) || ' ' || TO_CHAR(MOD(i - 1, 3) + 1),
      v_regions(CEIL(i / 3)),
      v_formats(MOD(i - 1, 3) + 1),
      DATE '2015-03-01' + (i * 97),
      ROUND(DBMS_RANDOM.VALUE(8000, 25000), -2)
    );
  END LOOP;
  COMMIT;
END;
/

PROMPT  DIM_STORE loaded: 12 rows.

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 3 · DIM_PRODUCT  (400 rows, 80 per category)
-- Cost-ratio bands differ by category so category margins vary.
-- Outdoor Furniture carries the highest cost ratio and also receives double
-- discount in FACT_SALES → seeds the low-margin finding.
-- ─────────────────────────────────────────────────────────────────────────────
DECLARE
  TYPE t_list IS TABLE OF VARCHAR2(30);
  v_cat   t_list := t_list(
    'Garden', 'Kitchen', 'Lighting', 'Outdoor Furniture', 'Home Decor'
  );
  -- Cost ratio lo/hi bounds per category
  v_lo    SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(0.55, 0.50, 0.45, 0.62, 0.40);
  v_hi    SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(0.65, 0.60, 0.55, 0.72, 0.50);
  -- Maximum unit price per category
  v_pmax  SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST(60, 45, 80, 400, 35);
  v_idx   PLS_INTEGER;
  v_price NUMBER;
BEGIN
  FOR i IN 1 .. 400 LOOP
    v_idx   := MOD(i - 1, 5) + 1;
    v_price := ROUND(DBMS_RANDOM.VALUE(4, v_pmax(v_idx)), 2);
    INSERT INTO dim_product (
      product_key, sku, product_name, category, brand,
      unit_price, unit_cost, is_active
    ) VALUES (
      i,
      'SKU-' || LPAD(i, 5, '0'),
      v_cat(v_idx) || ' item ' || i,
      v_cat(v_idx),
      'Brand ' || CHR(65 + MOD(i, 8)),   -- Brand A … Brand H
      v_price,
      ROUND(v_price * DBMS_RANDOM.VALUE(v_lo(v_idx), v_hi(v_idx)), 2),
      'Y'
    );
  END LOOP;
  COMMIT;
END;
/

PROMPT  DIM_PRODUCT loaded: 400 rows.

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 4 · FACT_SALES  (~560k rows)
-- Strategy:
--   • 200,000 baskets spread uniformly across 731 days (base traffic)
--   • 25,000 extra baskets in Nov–Dec 2024 and Nov–Dec 2025 (Q4 peak)
--   • 1–4 lines per basket, 1–3 qty each, 20% chance of 15% discount
--   • Outdoor Furniture lines receive 2× the discount depth → low margin
--
-- Staging tables materialise random values before the final INSERT to prevent
-- the optimiser from evaluating DBMS_RANDOM.VALUE more than once per row.
-- ─────────────────────────────────────────────────────────────────────────────

-- Stage 1: one row per basket
CREATE TABLE stg_txn (
  txn_id     NUMBER,
  day_offset NUMBER,
  store_key  NUMBER(4),
  channel    VARCHAR2(6),
  line_count NUMBER
);

-- Base traffic: 200,000 baskets, random day 0–730
INSERT INTO stg_txn
SELECT
  LEVEL,
  TRUNC(DBMS_RANDOM.VALUE(0, 731)),
  TRUNC(DBMS_RANDOM.VALUE(1, 13)),
  CASE WHEN DBMS_RANDOM.VALUE < 0.18 THEN 'ONLINE' ELSE 'STORE' END,
  TRUNC(DBMS_RANDOM.VALUE(1, 5))
FROM dual
CONNECT BY LEVEL <= 200000;

-- Q4 uplift: 25,000 extra baskets in Nov–Dec of both years
-- day_offset 305–365 ≈ Nov–Dec 2024; 670–730 ≈ Nov–Dec 2025
INSERT INTO stg_txn
SELECT
  200000 + LEVEL,
  CASE WHEN DBMS_RANDOM.VALUE < 0.5 THEN 305 ELSE 670 END
    + TRUNC(DBMS_RANDOM.VALUE(0, 61)),
  TRUNC(DBMS_RANDOM.VALUE(1, 13)),
  CASE WHEN DBMS_RANDOM.VALUE < 0.18 THEN 'ONLINE' ELSE 'STORE' END,
  TRUNC(DBMS_RANDOM.VALUE(1, 5))
FROM dual
CONNECT BY LEVEL <= 25000;

COMMIT;

-- Stage 2: expand baskets into lines (1–4 products per basket)
CREATE TABLE stg_line AS
SELECT
  t.txn_id,
  t.day_offset,
  t.store_key,
  t.channel,
  TRUNC(DBMS_RANDOM.VALUE(1, 401))                               AS product_key,
  TRUNC(DBMS_RANDOM.VALUE(1, 4))                                 AS qty,
  CASE WHEN DBMS_RANDOM.VALUE < 0.20 THEN 0.15 ELSE 0 END       AS disc_rate
FROM stg_txn t
JOIN (
  SELECT LEVEL AS ln FROM dual CONNECT BY LEVEL <= 4
) x ON x.ln <= t.line_count;

COMMIT;

-- Final INSERT into FACT_SALES
-- Outdoor Furniture gets 2× discount depth to seed the margin finding.
INSERT /*+ APPEND */ INTO fact_sales (
  txn_id, date_key, store_key, product_key, channel, qty,
  gross_amount, discount_amount, net_amount, cost_amount
)
SELECT
  l.txn_id,
  TO_NUMBER(TO_CHAR(DATE '2024-01-01' + l.day_offset, 'YYYYMMDD')),
  l.store_key,
  l.product_key,
  l.channel,
  l.qty,
  -- Gross = qty × unit price
  l.qty * p.unit_price,
  -- Discount: Outdoor Furniture gets 2× the base discount
  ROUND(
    l.qty * p.unit_price * l.disc_rate
    * CASE WHEN p.category = 'Outdoor Furniture' THEN 2 ELSE 1 END,
    2
  ),
  -- Net = Gross − Discount
  l.qty * p.unit_price
    - ROUND(
        l.qty * p.unit_price * l.disc_rate
        * CASE WHEN p.category = 'Outdoor Furniture' THEN 2 ELSE 1 END,
        2
      ),
  l.qty * p.unit_cost
FROM stg_line l
JOIN dim_product p ON p.product_key = l.product_key;

COMMIT;

-- Clean up staging tables (no longer needed)
DROP TABLE stg_line PURGE;
DROP TABLE stg_txn  PURGE;

PROMPT  FACT_SALES loaded. Run: SELECT COUNT(*) FROM fact_sales; (expected ~560k).

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 5 · FACT_INVENTORY  (~499,200 rows)
-- 12 stores × 400 SKUs × 104 Sunday snapshots.
-- STR-07 (store_key = 7) has thinner stock (0–24 units) vs. 0–59 for all
-- others, seeding the stockout analysis finding.
-- ─────────────────────────────────────────────────────────────────────────────
INSERT /*+ APPEND */ INTO fact_inventory (
  snapshot_date_key, store_key, product_key,
  on_hand_qty, on_order_qty, reorder_point
)
SELECT
  d.date_key,
  s.store_key,
  p.product_key,
  CASE
    WHEN s.store_key = 7 THEN TRUNC(DBMS_RANDOM.VALUE(0, 25))   -- thin
    ELSE                      TRUNC(DBMS_RANDOM.VALUE(0, 60))   -- normal
  END,
  CASE
    WHEN DBMS_RANDOM.VALUE < 0.3 THEN TRUNC(DBMS_RANDOM.VALUE(10, 40))
    ELSE 0
  END,
  10                                -- uniform reorder point
FROM   dim_date    d
CROSS JOIN dim_store   s
CROSS JOIN dim_product p
WHERE  d.day_of_week = 7;           -- Sunday snapshots only

COMMIT;

PROMPT  FACT_INVENTORY loaded. Run: SELECT COUNT(*) FROM fact_inventory; (expected ~499200).

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 6 · GATHER STATISTICS
-- Fresh stats allow the optimiser to choose the right join order and index
-- usage for the view queries.
-- ─────────────────────────────────────────────────────────────────────────────
BEGIN
  DBMS_STATS.GATHER_SCHEMA_STATS(
    ownname   => USER,
    estimate_percent => DBMS_STATS.AUTO_SAMPLE_SIZE,
    method_opt => 'FOR ALL COLUMNS SIZE AUTO',
    cascade    => TRUE
  );
END;
/

PROMPT ================================================================
PROMPT  Data generation complete.
PROMPT  Expected row counts:
PROMPT    DIM_DATE      :   731
PROMPT    DIM_STORE     :    12
PROMPT    DIM_PRODUCT   :   400
PROMPT    FACT_SALES    : ~560k
PROMPT    FACT_INVENTORY: ~499k
PROMPT  Next step: run 03_views.sql
PROMPT ================================================================
