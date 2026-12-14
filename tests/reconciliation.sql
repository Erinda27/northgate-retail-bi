-- =============================================================================
-- File        : tests/reconciliation.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Four reconciliation queries (R1–R4) that validate data
--               integrity between the star schema and its reporting layer.
--               Each query must return 0 rows to pass. Run after every load.
--
-- Expected result: each query returns NO rows (zero-row result = PASS).
-- Run as: RETAIL_DW @ localhost:1521/FREEPDB1
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- R1 · ARITHMETIC INTEGRITY
-- Purpose  : Verify NET_AMOUNT = GROSS_AMOUNT - DISCOUNT_AMOUNT on every row
--            in FACT_SALES. A non-zero count means the load procedure wrote
--            inconsistent values.
-- Tolerance: ±£0.01 (floating-point rounding on price × qty operations).
-- Expected : 0 rows.
-- ─────────────────────────────────────────────────────────────────────────────
SELECT 'R1_ARITHMETIC' AS check_name,
       fs.sale_id,
       fs.gross_amount,
       fs.discount_amount,
       fs.net_amount,
       fs.gross_amount - fs.discount_amount AS expected_net,
       ABS(fs.net_amount - (fs.gross_amount - fs.discount_amount)) AS delta
  FROM fact_sales fs
 WHERE ABS(fs.net_amount - (fs.gross_amount - fs.discount_amount)) > 0.01
 ORDER BY delta DESC
 FETCH FIRST 20 ROWS ONLY;

-- ─────────────────────────────────────────────────────────────────────────────
-- R2 · MV vs. FACT AGREEMENT
-- Purpose  : Confirm that MV_SALES_MONTHLY aggregates match a direct roll-up
--            from FACT_SALES for every month present in both. A discrepancy
--            means the MV is stale or was refreshed from incomplete data.
-- Note     : UNITS_SOLD and NET_SALES are compared; TXN_COUNT is intentionally
--            excluded because the MV counts distinct transactions per month,
--            which cannot be summed across categories without double-counting.
-- Expected : 0 rows.
-- ─────────────────────────────────────────────────────────────────────────────
SELECT 'R2_MV_VS_FACT' AS check_name,
       mv.month_start_date,
       mv.store_key,
       mv.net_sales      AS mv_net_sales,
       base.net_sales    AS fact_net_sales,
       mv.units_sold     AS mv_units,
       base.units_sold   AS fact_units,
       ABS(mv.net_sales - base.net_sales) AS net_delta
  FROM mv_sales_monthly mv
  JOIN (
    SELECT TRUNC(d.cal_date, 'MM')     AS month_start_date,
           fs.store_key,
           SUM(fs.net_amount)          AS net_sales,
           SUM(fs.qty)                 AS units_sold
      FROM fact_sales fs
      JOIN dim_date d ON d.date_key = fs.date_key
     GROUP BY TRUNC(d.cal_date, 'MM'), fs.store_key
  ) base
    ON base.month_start_date = mv.month_start_date
   AND base.store_key        = mv.store_key
 WHERE ABS(mv.net_sales - base.net_sales) > 0.01
    OR mv.units_sold <> base.units_sold
 ORDER BY ABS(mv.net_sales - base.net_sales) DESC
 FETCH FIRST 20 ROWS ONLY;

-- ─────────────────────────────────────────────────────────────────────────────
-- R3 · ORPHAN FK CHECK
-- Purpose  : Identify any FACT_SALES rows whose dimension keys do not exist in
--            the corresponding dimension table. FK constraints enforce this at
--            load time, but this query provides an independent, queryable check
--            that works even if constraints are disabled for bulk load.
-- Expected : 0 rows.
-- ─────────────────────────────────────────────────────────────────────────────
SELECT 'R3_ORPHAN_FK' AS check_name,
       'FACT_SALES → DIM_DATE' AS relationship,
       COUNT(*) AS orphan_count
  FROM fact_sales fs
 WHERE NOT EXISTS (SELECT 1 FROM dim_date d WHERE d.date_key = fs.date_key)
UNION ALL
SELECT 'R3_ORPHAN_FK',
       'FACT_SALES → DIM_STORE',
       COUNT(*)
  FROM fact_sales fs
 WHERE NOT EXISTS (SELECT 1 FROM dim_store s WHERE s.store_key = fs.store_key)
UNION ALL
SELECT 'R3_ORPHAN_FK',
       'FACT_SALES → DIM_PRODUCT',
       COUNT(*)
  FROM fact_sales fs
 WHERE NOT EXISTS (SELECT 1 FROM dim_product p WHERE p.product_key = fs.product_key)
UNION ALL
SELECT 'R3_ORPHAN_FK',
       'FACT_INVENTORY → DIM_DATE',
       COUNT(*)
  FROM fact_inventory fi
 WHERE NOT EXISTS (SELECT 1 FROM dim_date d WHERE d.date_key = fi.snapshot_date_key)
UNION ALL
SELECT 'R3_ORPHAN_FK',
       'FACT_INVENTORY → DIM_STORE',
       COUNT(*)
  FROM fact_inventory fi
 WHERE NOT EXISTS (SELECT 1 FROM dim_store s WHERE s.store_key = fi.store_key)
UNION ALL
SELECT 'R3_ORPHAN_FK',
       'FACT_INVENTORY → DIM_PRODUCT',
       COUNT(*)
  FROM fact_inventory fi
 WHERE NOT EXISTS (SELECT 1 FROM dim_product p WHERE p.product_key = fi.product_key)
HAVING COUNT(*) > 0;

-- ─────────────────────────────────────────────────────────────────────────────
-- R4 · INVENTORY SNAPSHOT COMPLETENESS
-- Purpose  : For every Sunday in the DIM_DATE range, the inventory snapshot
--            must cover every store × active-product combination. A shortfall
--            (< 12 stores × 400 active SKUs = 4,800 rows per Sunday) means the
--            source feed dropped rows, and VW_INVENTORY_HEALTH KPIs will under-
--            report on-hand quantities and over-report stockout rates.
-- Expected : 0 rows (all Sundays fully covered, 4,800 rows each).
-- ─────────────────────────────────────────────────────────────────────────────
WITH expected_coverage AS (
  SELECT (SELECT COUNT(*) FROM dim_store)
         * (SELECT COUNT(*) FROM dim_product WHERE is_active = 'Y')
         AS rows_per_snapshot
),
sunday_counts AS (
  SELECT fi.snapshot_date_key,
         d.cal_date,
         COUNT(*) AS actual_rows
    FROM fact_inventory fi
    JOIN dim_date d ON d.date_key = fi.snapshot_date_key
   GROUP BY fi.snapshot_date_key, d.cal_date
)
SELECT 'R4_SNAPSHOT_COMPLETE' AS check_name,
       sc.snapshot_date_key,
       sc.cal_date,
       sc.actual_rows,
       ec.rows_per_snapshot AS expected_rows,
       ec.rows_per_snapshot - sc.actual_rows AS missing_rows
  FROM sunday_counts sc
 CROSS JOIN expected_coverage ec
 WHERE sc.actual_rows <> ec.rows_per_snapshot
 ORDER BY sc.cal_date;

-- ─────────────────────────────────────────────────────────────────────────────
-- SUMMARY BANNER
-- Run this after all four checks to get a one-line pass/fail per check.
-- ─────────────────────────────────────────────────────────────────────────────
SELECT check_name,
       row_count,
       CASE WHEN row_count = 0 THEN 'PASS' ELSE 'FAIL' END AS result
  FROM (
    SELECT 'R1_ARITHMETIC'    AS check_name,
           COUNT(*) AS row_count
      FROM fact_sales
     WHERE ABS(net_amount - (gross_amount - discount_amount)) > 0.01
    UNION ALL
    SELECT 'R2_MV_VS_FACT',
           COUNT(*)
      FROM mv_sales_monthly mv
      JOIN (
        SELECT TRUNC(d.cal_date,'MM') AS month_start_date, fs.store_key,
               SUM(fs.net_amount) AS net_sales, SUM(fs.qty) AS units_sold
          FROM fact_sales fs JOIN dim_date d ON d.date_key = fs.date_key
         GROUP BY TRUNC(d.cal_date,'MM'), fs.store_key
      ) base
        ON base.month_start_date = mv.month_start_date
       AND base.store_key        = mv.store_key
     WHERE ABS(mv.net_sales - base.net_sales) > 0.01
        OR mv.units_sold <> base.units_sold
    UNION ALL
    SELECT 'R3_ORPHAN_FK_TOTAL',
           ( SELECT COUNT(*) FROM fact_sales fs
              WHERE NOT EXISTS (SELECT 1 FROM dim_date    d WHERE d.date_key    = fs.date_key)
                 OR NOT EXISTS (SELECT 1 FROM dim_store   s WHERE s.store_key   = fs.store_key)
                 OR NOT EXISTS (SELECT 1 FROM dim_product p WHERE p.product_key = fs.product_key) )
           +
           ( SELECT COUNT(*) FROM fact_inventory fi
              WHERE NOT EXISTS (SELECT 1 FROM dim_date    d WHERE d.date_key    = fi.snapshot_date_key)
                 OR NOT EXISTS (SELECT 1 FROM dim_store   s WHERE s.store_key   = fi.store_key)
                 OR NOT EXISTS (SELECT 1 FROM dim_product p WHERE p.product_key = fi.product_key) )
      FROM DUAL
    UNION ALL
    SELECT 'R4_SNAPSHOT_COMPLETE',
           COUNT(*)
      FROM (
        SELECT fi.snapshot_date_key, COUNT(*) AS actual_rows
          FROM fact_inventory fi
         GROUP BY fi.snapshot_date_key
        HAVING COUNT(*) <> (SELECT COUNT(*) FROM dim_store)
                           * (SELECT COUNT(*) FROM dim_product WHERE is_active = 'Y')
      )
  )
 ORDER BY check_name;
