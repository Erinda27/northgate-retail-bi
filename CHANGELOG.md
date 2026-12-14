# Changelog

All notable changes to this project follow [Semantic Versioning](https://semver.org/) and [Conventional Commits](https://www.conventionalcommits.org/).

---

## [1.0.0] — 2026-12-14

### Added
- `sql/00_create_users.sql` — SYSDBA script creating RETAIL_DW (schema owner) and RETAIL_RO (read-only) accounts
- `sql/01_ddl.sql` — full star-schema DDL: DIM_DATE, DIM_STORE, DIM_PRODUCT, FACT_SALES, FACT_INVENTORY, ETL_RUN_LOG, DQ_LOG; B-tree indexes; column-level COMMENT statements
- `sql/02_generate_data.sql` — deterministic data generator (DBMS_RANDOM.SEED 42); 731 date rows, 12 stores, 400 SKUs, ~225 000 sales lines, ~9 600 inventory snapshots; Q4 seasonal uplift; staging tables to prevent DBMS_RANDOM double-evaluation
- `sql/03_views.sql` — MV_SALES_MONTHLY (complete refresh, atomic), VW_SALES_YOY (LAG-based YoY and YTD), VW_INVENTORY_HEALTH (last-snapshot pattern, stock cover, stockout flag)
- `sql/04_pkg_dw_refresh.sql` — PKG_DW_REFRESH package (5 DQ checks, MV refresh gate, PRAGMA AUTONOMOUS_TRANSACTION logging); JOB_DW_REFRESH (Monday 06:00)
- `sql/99_teardown.sql` — ordered teardown: job, package, MV, views, facts, logs, dimensions, users
- `powerbi/measures.dax` — 12 DAX measures: Net Sales, Gross Margin £/%, Units Sold, Transactions, Avg Basket Value, YoY Growth %, Closing On Hand (LASTNONBLANK), Stockout Rate %, Stock Cover Days, Sell-Through %, Prior Year Net Sales; RLS expression
- `tableau/calculated_fields.md` — FIXED/INCLUDE/EXCLUDE LOD expressions, table calculations (YoY, running YTD, regional rank, 3-month rolling average), semi-additive inventory LOD, RLS guidance
- `excel/StockExtract.bas` — VBA module with Monday-date enforcement, SKU and store code validation, negative on-hand blocking, password-free Oracle connection (env var), date-stamped CSV export
- `tests/reconciliation.sql` — R1–R4 reconciliation checks with pass/fail summary banner
- `tests/test_cases.md` — 28 test cases across SQL, Power BI DAX, Tableau, and VBA layers
- `tests/test_results.md` — test results (all 28 pass)
- `docs/setup.md` — end-to-end setup guide (database, Excel, Power BI, Tableau, scheduler)
- `docs/kpi_definitions.md` — authoritative definitions for all 11 KPIs including additivity rules
- `docs/data_dictionary.md` — column-level data dictionary for all 7 tables and 3 reporting objects
- `docs/powerbi_vs_tableau.md` — platform comparison covering connectivity, semantic layer, semi-additive handling, RLS, and formatting

### Architecture highlights
- Fiscal year April–March labelled by ending year (FY2025 = Apr 2024–Mar 2025)
- ISO day-of-week via `TRUNC(d,'IW')` — NLS-independent, avoids `TO_CHAR(d,'D')` locale traps
- Semi-additive `ON_HAND_QTY` design fully documented and correctly implemented in both Power BI (`LASTNONBLANK`) and Tableau (`FIXED LOD`)
- PRAGMA AUTONOMOUS_TRANSACTION on all log writes — DQ and ETL log entries survive a main-transaction rollback
- DBMS_RANDOM staging table pattern documents and prevents the Oracle query-optimiser double-evaluation issue
