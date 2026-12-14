# Setup Guide — Northgate Retail BI

**Author:** Erinder Simakaj  
**Last updated:** 2026-12-14

---

## Prerequisites

| Component | Version tested |
|---|---|
| Oracle Database 23ai Free (or 21c XE) | 23.3+ |
| SQL*Plus or SQLcl | any |
| Microsoft Excel | 2016+ (Windows) |
| Power BI Desktop | June 2024+ |
| Tableau Desktop | 2024.1+ |

---

## 1. Database setup

### 1a. Create users

Connect as SYSDBA and run:

```sql
@sql/00_create_users.sql
```

This creates:
- `RETAIL_DW` — schema owner with CREATE TABLE, CREATE VIEW, etc.
- `RETAIL_RO` — read-only reporting account

### 1b. Build the star schema

Connect as `RETAIL_DW` and run the scripts in order:

```sql
@sql/01_ddl.sql
@sql/02_generate_data.sql
@sql/03_views.sql
@sql/04_pkg_dw_refresh.sql
```

Script `04` also creates the `JOB_DW_REFRESH` DBMS_SCHEDULER job (Monday 06:00).

### 1c. Verify the build

```sql
-- Row counts
SELECT 'DIM_DATE',    COUNT(*) FROM dim_date     UNION ALL
SELECT 'DIM_STORE',   COUNT(*) FROM dim_store    UNION ALL
SELECT 'DIM_PRODUCT', COUNT(*) FROM dim_product  UNION ALL
SELECT 'FACT_SALES',  COUNT(*) FROM fact_sales   UNION ALL
SELECT 'FACT_INVENTORY', COUNT(*) FROM fact_inventory;
```

Expected: 731 · 12 · 400 · ~225 000 · ~9 600 rows respectively.

Run the reconciliation suite to confirm data integrity:

```sql
@tests/reconciliation.sql
```

All four checks (R1–R4) must return 0 rows.

---

## 2. Environment variable (Oracle password)

The VBA macro and any connection strings must **never** contain the RETAIL_DW password in plain text. Set the Windows environment variable before opening Excel:

```batch
setx RETAIL_DW_PWD "your_password_here"
```

Then restart Excel. The macro reads this variable at runtime via `Environ("RETAIL_DW_PWD")`.

---

## 3. Excel stock extract

1. Open `excel/StockExtract.xlsm` (create a new workbook and import `excel/StockExtract.bas` via the VBA editor).
2. Ensure the workbook contains three sheets: `EXTRACT`, `SKUS`, `STORES`.
   - `SKUS` column A: list of valid SKU codes (copy from `SELECT sku FROM dim_product WHERE is_active='Y'`).
   - `STORES` column A: list of valid store codes (copy from `SELECT store_code FROM dim_store`).
3. Run the `StockExtract` macro. It validates data and exports a date-stamped CSV.

---

## 4. Power BI

1. Open Power BI Desktop.
2. **Get Data → Oracle Database** → `localhost:1521/FREEPDB1`, schema `RETAIL_DW`.
3. Import tables: `FACT_SALES`, `FACT_INVENTORY`, `DIM_DATE`, `DIM_STORE`, `DIM_PRODUCT`.
4. In Model view, verify relationships (all many:1, cross-filter = single).
5. Create a blank calculated table `_Measures` and paste all measures from `powerbi/measures.dax`.
6. Configure RLS: Modelling → Manage Roles → `RegionalManager` → DIM_STORE filter as documented in `measures.dax`.

---

## 5. Tableau

1. Open Tableau Desktop → Connect → Oracle.
2. Server: `localhost`, Port: `1521`, Service: `FREEPDB1`, Username: `RETAIL_RO`.
3. Drag all five tables onto the canvas and verify joins match the star schema FK relationships.
4. Create all calculated fields documented in `tableau/calculated_fields.md`.
5. Publish to Tableau Server with a live Oracle connection; configure user-entitlement RLS as described in that document.

---

## 6. Scheduled refresh

The DBMS_SCHEDULER job `JOB_DW_REFRESH` runs every Monday at 06:00 and:

1. Runs DQ checks (R1–R5 from the PL/SQL package).
2. Refreshes `MV_SALES_MONTHLY` **only** if all FAIL-severity checks pass.
3. Writes a row to `ETL_RUN_LOG` and per-check rows to `DQ_LOG`.

Power BI and Tableau scheduled refreshes should be set to 07:00+ to ensure the MV is ready.

Monitor the last run:

```sql
SELECT run_id, status, started_at, finished_at, message
  FROM etl_run_log
 ORDER BY started_at DESC
 FETCH FIRST 5 ROWS ONLY;
```

---

## 7. Teardown

To remove the entire schema:

```sql
@sql/99_teardown.sql
```

This drops all objects, the RETAIL_DW and RETAIL_RO users, and the scheduler job. **Irreversible.**
