# Test Cases — Northgate Retail BI

**Author:** Erinder Simakaj  
**Last updated:** 2026-12-14

Each test has a unique ID, a description, the query or action to run, and the expected outcome. Run these after every deploy.

---

## SQL Layer Tests

### TC-S01 — DIM_DATE row count
**Purpose:** Confirm date dimension covers exactly 731 days (2 fiscal years, including both endpoint dates).

```sql
SELECT COUNT(*) AS actual FROM dim_date;
-- Expected: 731
```

### TC-S02 — DIM_DATE no duplicate dates
**Purpose:** No calendar date appears more than once.

```sql
SELECT cal_date, COUNT(*) FROM dim_date GROUP BY cal_date HAVING COUNT(*) > 1;
-- Expected: 0 rows
```

### TC-S03 — DIM_DATE ISO day-of-week correctness
**Purpose:** Spot-check that ISO DOW = 1 for a known Monday, 7 for a known Sunday.

```sql
SELECT cal_date, day_of_week_iso, day_name
  FROM dim_date
 WHERE cal_date IN (DATE '2024-04-01', DATE '2024-04-07');
-- Expected: 2024-04-01 (Monday) → 1, 2024-04-07 (Sunday) → 7
```

### TC-S04 — DIM_DATE fiscal year labelling
**Purpose:** April 2024 is FY2025; March 2025 is also FY2025; April 2025 is FY2026.

```sql
SELECT cal_date, fiscal_year
  FROM dim_date
 WHERE cal_date IN (DATE '2024-04-01', DATE '2025-03-31', DATE '2025-04-01');
-- Expected: 2024-04-01 → 2025, 2025-03-31 → 2025, 2025-04-01 → 2026
```

### TC-S05 — FACT_SALES arithmetic integrity
**Purpose:** `NET_AMOUNT = GROSS_AMOUNT − DISCOUNT_AMOUNT` on every row.

```sql
SELECT COUNT(*) FROM fact_sales
 WHERE ABS(net_amount - (gross_amount - discount_amount)) > 0.01;
-- Expected: 0
```

### TC-S06 — FACT_SALES no negative quantities
**Purpose:** All QTY values are positive.

```sql
SELECT COUNT(*) FROM fact_sales WHERE qty <= 0;
-- Expected: 0
```

### TC-S07 — FACT_SALES no future dates
**Purpose:** No transaction is dated after today.

```sql
SELECT COUNT(*) FROM fact_sales f
  JOIN dim_date d ON d.date_key = f.date_key
 WHERE d.cal_date > TRUNC(SYSDATE);
-- Expected: 0
```

### TC-S08 — FACT_INVENTORY snapshot coverage
**Purpose:** Each Sunday snapshot covers all 12 stores × 400 active SKUs = 4 800 rows.

```sql
SELECT snapshot_date_key, COUNT(*) AS cnt
  FROM fact_inventory
 GROUP BY snapshot_date_key
HAVING COUNT(*) <> 4800;
-- Expected: 0 rows
```

### TC-S09 — FACT_INVENTORY grain uniqueness
**Purpose:** Composite PK (snapshot_date_key, store_key, product_key) is unique.

```sql
SELECT snapshot_date_key, store_key, product_key, COUNT(*)
  FROM fact_inventory
 GROUP BY snapshot_date_key, store_key, product_key
HAVING COUNT(*) > 1;
-- Expected: 0 rows
```

### TC-S10 — MV_SALES_MONTHLY vs FACT_SALES net sales
**Purpose:** Materialised view totals match the base fact table.

```sql
SELECT ABS(SUM(mv.net_sales) - SUM(fs.net_amount)) AS delta
  FROM mv_sales_monthly mv
 CROSS JOIN (SELECT SUM(net_amount) AS net_amount FROM fact_sales) fs;
-- Expected: delta < 0.01
```

### TC-S11 — DQ_LOG FAIL checks all pass on clean data
**Purpose:** After running `EXEC pkg_dw_refresh.refresh_all`, all FAIL-severity DQ checks show PASS status.

```sql
SELECT check_name, status
  FROM dq_log
 WHERE run_id = (SELECT MAX(run_id) FROM etl_run_log WHERE status = 'SUCCESS')
   AND severity = 'FAIL';
-- Expected: all rows show STATUS = 'PASS'
```

---

## DAX Layer Tests (Power BI)

### TC-P01 — Net Sales grand total
**Expected:** Matches `SELECT SUM(net_amount) FROM fact_sales` from the database.

### TC-P02 — YoY Growth % on a known month
**Expected:** For April 2025, YoY Growth % = (April 2025 sales − April 2024 sales) / |April 2024 sales|. Verify the calculation against the SQL query:
```sql
SELECT SUM(CASE WHEN d.cal_year=2025 AND d.cal_month=4 THEN fs.net_amount ELSE 0 END) AS fy26,
       SUM(CASE WHEN d.cal_year=2024 AND d.cal_month=4 THEN fs.net_amount ELSE 0 END) AS fy25
  FROM fact_sales fs JOIN dim_date d ON d.date_key = fs.date_key;
```

### TC-P03 — Closing On Hand is NOT a sum across time
**Expected:** When the year slicer shows all data, `Closing On Hand` should equal the most recent Sunday's on-hand total, **not** the sum of all Sundays.
Reference SQL:
```sql
SELECT SUM(on_hand_qty)
  FROM fact_inventory
 WHERE snapshot_date_key = (SELECT MAX(snapshot_date_key) FROM fact_inventory);
```

### TC-P04 — RLS isolation
**Expected:** When signed in as a regional manager user, the `REGION` slicer is hidden and only their region's stores appear in visuals.

---

## Tableau Layer Tests

### TC-T01 — Net Sales matches database
**Expected:** Tableau's `Net Sales` field total equals the SQL `SUM(net_amount)` benchmark.

### TC-T02 — LOD inventory semi-additive correctness
**Expected:** `Last Snapshot On Hand (FIXED)` for a store-product pair equals the value in the database for `MAX(snapshot_date_key)`. Spot-check five store-product combinations.

### TC-T03 — YoY table calculation direction
**Expected:** `LOOKUP(SUM([Net Amount]), -12)` returns the value from 12 months ago on a monthly axis. Verify with a known month pair from the SQL data.

### TC-T04 — RLS via user filter
**Expected:** Connecting as a user mapped to the "North" region shows only North stores. No South/East/West data visible.

---

## VBA / Excel Tests

### TC-E01 — Missing environment variable
**Expected:** When `RETAIL_DW_PWD` is not set, running StockExtract shows the informative error message and exits without opening any database connection.

### TC-E02 — Non-Monday date rejected
**Expected:** Entering a Wednesday date in cell B1 prompts the user with the corrected Monday date before proceeding.

### TC-E03 — Invalid SKU highlighted
**Expected:** A SKU not in the SKUS reference sheet is highlighted red and the export is blocked until corrected.

### TC-E04 — Negative on-hand blocked
**Expected:** A row with `CLOSING_ON_HAND = -5` is highlighted in dark red and the export is blocked.

### TC-E05 — Valid data exports cleanly
**Expected:** A fully valid EXTRACT sheet produces a date-stamped CSV in the same folder as the workbook, with the correct column headers.
