-- =============================================================================
-- File        : 03_views.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Reporting layer: one materialised view and two regular views
--               that feed Power BI, Tableau, and the Excel VBA extract.
--
-- (1) MV_SALES_MONTHLY   – monthly aggregate, refreshed by PKG_DW_REFRESH
-- (2) VW_SALES_YOY       – store-month performance with YoY and regional rank
-- (3) VW_INVENTORY_HEALTH – latest snapshot inventory with 28-day sales context
--
-- Run as: RETAIL_DW @ localhost:1521/FREEPDB1
-- Prerequisites: 01_ddl.sql and 02_generate_data.sql complete.
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- (1) MV_SALES_MONTHLY
-- ─────────────────────────────────────────────────────────────────────────────
-- PURPOSE:
--   Lightweight monthly aggregate used by VW_SALES_YOY and optionally by
--   Power BI to reduce query volume on FACT_SALES. Refreshed COMPLETE ON DEMAND
--   by PKG_DW_REFRESH, which only refreshes if all FAIL-severity DQ checks pass.
--
-- PITFALL — BASKET DOUBLE-COUNT:
--   TXN_COUNT is a DISTINCT count at the store/category/month grain.
--   Summing TXN_COUNT across categories DOUBLE-COUNTS baskets that span
--   categories (a basket with a Garden line and a Kitchen line counts as 1
--   basket but appears in both rows). Basket-level KPIs (Avg Basket Value,
--   Transactions total) MUST be calculated from FACT_SALES directly, never
--   from this MV. Test case TC04 documents and validates this behaviour.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE MATERIALIZED VIEW mv_sales_monthly
  BUILD IMMEDIATE
  REFRESH COMPLETE ON DEMAND
AS
SELECT
  d.cal_year,
  d.cal_month,
  d.fiscal_year,
  d.fiscal_period,
  s.store_key,
  s.store_code,
  s.region,
  p.category,
  SUM(f.net_amount)                   AS net_sales,
  SUM(f.net_amount - f.cost_amount)   AS gross_margin,
  SUM(f.discount_amount)              AS discount_amount,
  SUM(f.qty)                          AS units_sold,
  COUNT(DISTINCT f.txn_id)            AS txn_count   -- DO NOT SUM ACROSS CATEGORIES
FROM   fact_sales f
JOIN   dim_date    d ON d.date_key    = f.date_key
JOIN   dim_store   s ON s.store_key   = f.store_key
JOIN   dim_product p ON p.product_key = f.product_key
GROUP BY
  d.cal_year, d.cal_month, d.fiscal_year, d.fiscal_period,
  s.store_key, s.store_code, s.region, p.category;

COMMENT ON MATERIALIZED VIEW mv_sales_monthly IS
  'Monthly aggregate refreshed on demand. TXN_COUNT cannot be summed across categories — use FACT_SALES for basket-level KPIs.';

-- ─────────────────────────────────────────────────────────────────────────────
-- (2) VW_SALES_YOY
-- ─────────────────────────────────────────────────────────────────────────────
-- PURPOSE:
--   Store-month view with LAG-12 prior-year value, YTD accumulation and
--   regional rank. Used by Power BI Page 1 (trend line) and Page 2 (waterfall).
--
-- PITFALL — MISSING MONTHS:
--   LAG(..., 12) assumes no month gaps for a store (every store has a row for
--   every calendar month). This holds for the generated data. In production,
--   densify the spine against DIM_DATE before applying the LAG, otherwise a
--   gap shifts every subsequent YoY comparison by one month.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW vw_sales_yoy AS
WITH store_month AS (
  SELECT
    cal_year,
    cal_month,
    fiscal_year,
    fiscal_period,
    store_key,
    store_code,
    region,
    SUM(net_sales)       AS net_sales,
    SUM(gross_margin)    AS gross_margin,
    SUM(discount_amount) AS discount_amount,
    SUM(units_sold)      AS units_sold
  FROM   mv_sales_monthly
  GROUP BY
    cal_year, cal_month, fiscal_year, fiscal_period,
    store_key, store_code, region
),
with_analytics AS (
  SELECT
    sm.*,
    -- Prior-year same month: LAG of 12 months ordered by cal_year, cal_month
    LAG(net_sales, 12) OVER (
      PARTITION BY store_code
      ORDER BY     cal_year, cal_month
    ) AS net_sales_py,
    -- YTD within fiscal year (cumulative from fiscal_period 1)
    SUM(net_sales) OVER (
      PARTITION BY store_code, fiscal_year
      ORDER BY     fiscal_period
      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS ytd_net_sales,
    -- Regional rank by net sales (1 = highest) within year-month
    RANK() OVER (
      PARTITION BY region, cal_year, cal_month
      ORDER BY     net_sales DESC
    ) AS region_rank
  FROM store_month sm
)
SELECT
  cal_year,
  cal_month,
  fiscal_year,
  fiscal_period,
  store_key,
  store_code,
  region,
  net_sales,
  net_sales_py,
  ytd_net_sales,
  region_rank,
  gross_margin,
  discount_amount,
  units_sold,
  ROUND(
    (net_sales - net_sales_py) / NULLIF(net_sales_py, 0) * 100,
    1
  ) AS yoy_growth_pct
FROM with_analytics;

COMMENT ON TABLE vw_sales_yoy IS
  'Store-month performance with LAG-12 YoY, fiscal YTD, and regional rank. Requires a gap-free month spine per store.';

-- ─────────────────────────────────────────────────────────────────────────────
-- (3) VW_INVENTORY_HEALTH
-- ─────────────────────────────────────────────────────────────────────────────
-- PURPOSE:
--   Latest-snapshot inventory enriched with trailing 28-day sales velocity.
--   Feeds Tableau Dashboard 1 (stock health heatmap and reorder list) and
--   the Excel VBA extract for store managers.
--
-- KEY DESIGN NOTES:
--   • LAST_SNAP CTE: finds the single latest snapshot_date_key so the view
--     always shows the most recent position regardless of the current date.
--   • SALES_28 CTE: sums units sold in the 28 days prior to that snapshot.
--     Uses cal_date comparisons (not date_key arithmetic) to handle the
--     midnight-only convention: > snapshot - 28 AND <= snapshot.
--   • STOCK_COVER_DAYS: NULL when units_28d = 0 (avoid division by zero and
--     suppress misleading infinity for genuinely slow movers).
--   • IS_STOCKOUT / NEEDS_REORDER: Y/N flags for filter performance in
--     Tableau and Excel without computed column logic in those tools.
--
-- NOTE ON ORACLE DATES:
--   Every CAL_DATE is midnight (time component = 00:00:00), so <= comparisons
--   are safe. In source systems with time components, always compare with
--   >= day AND < day + 1 to avoid suppressing same-day rows and to allow
--   index use. Never wrap the indexed column in TRUNC().
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW vw_inventory_health AS
WITH last_snap AS (
  SELECT d.date_key, d.cal_date
  FROM   dim_date d
  WHERE  d.date_key = (SELECT MAX(snapshot_date_key) FROM fact_inventory)
),
sales_28 AS (
  SELECT
    f.store_key,
    f.product_key,
    SUM(f.qty) AS units_28d
  FROM   fact_sales f
  JOIN   dim_date  d  ON d.date_key = f.date_key
  CROSS JOIN last_snap ls
  WHERE  d.cal_date >  ls.cal_date - 28
    AND  d.cal_date <= ls.cal_date
  GROUP BY f.store_key, f.product_key
)
SELECT
  s.store_code,
  s.region,
  s.store_format,
  p.sku,
  p.product_name,
  p.category,
  p.brand,
  p.unit_price,
  p.unit_cost,
  i.on_hand_qty,
  i.on_order_qty,
  i.reorder_point,
  NVL(x.units_28d, 0)                                  AS units_28d,
  ROUND(NVL(x.units_28d, 0) / 28, 4)                   AS avg_daily_units,
  CASE
    WHEN NVL(x.units_28d, 0) = 0 THEN NULL
    ELSE ROUND(i.on_hand_qty / (NVL(x.units_28d, 0) / 28), 1)
  END                                                   AS stock_cover_days,
  CASE WHEN i.on_hand_qty = 0 THEN 'Y' ELSE 'N' END    AS is_stockout,
  CASE
    WHEN i.on_hand_qty + i.on_order_qty < i.reorder_point THEN 'Y'
    ELSE 'N'
  END                                                   AS needs_reorder,
  ls.cal_date                                           AS snapshot_date
FROM   fact_inventory i
JOIN   last_snap    ls ON ls.date_key   = i.snapshot_date_key
JOIN   dim_store    s  ON s.store_key   = i.store_key
JOIN   dim_product  p  ON p.product_key = i.product_key
LEFT JOIN sales_28  x  ON x.store_key   = i.store_key
                      AND x.product_key = i.product_key;

COMMENT ON TABLE vw_inventory_health IS
  'Latest-snapshot inventory with 28-day sales velocity, stockout and reorder flags. Feeds Tableau Dashboard 1 and Excel VBA extract.';

PROMPT ================================================================
PROMPT  Views created: MV_SALES_MONTHLY, VW_SALES_YOY, VW_INVENTORY_HEALTH.
PROMPT  Next step: run 04_pkg_dw_refresh.sql
PROMPT ================================================================
