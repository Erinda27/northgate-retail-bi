# Northgate Retail BI

A complete, production-grade retail business intelligence project for a fictional UK retailer. The project demonstrates Oracle 23ai star-schema design, PL/SQL data-quality pipelines, Power BI DAX measures, Tableau LOD expressions, and a validated Excel VBA stock extract.

**Author:** Erinder Simakaj

---

## Project Overview

| Component | Technology |
|---|---|
| Data warehouse | Oracle Database 23ai Free (compatible with 21c XE) |
| Star schema | 2 fact tables × 3 conformed dimensions |
| ETL / DQ | PL/SQL package with autonomous-transaction logging |
| Reporting MV | Materialised view, complete refresh on demand |
| Scheduling | DBMS_SCHEDULER (Monday 06:00) |
| Power BI | 12 DAX measures including semi-additive stock and YoY growth |
| Tableau | FIXED / INCLUDE / EXCLUDE LOD expressions + table calculations |
| Excel | VBA module with Monday-date enforcement and SKU/store validation |

---

## Repository Structure

```
northgate-retail-bi/
├── sql/
│   ├── 00_create_users.sql       # SYSDBA: create RETAIL_DW and RETAIL_RO
│   ├── 01_ddl.sql                # Star schema DDL + indexes + comments
│   ├── 02_generate_data.sql      # Deterministic data generation (SEED 42)
│   ├── 03_views.sql              # MV_SALES_MONTHLY, VW_SALES_YOY, VW_INVENTORY_HEALTH
│   ├── 04_pkg_dw_refresh.sql     # PKG_DW_REFRESH + JOB_DW_REFRESH scheduler
│   └── 99_teardown.sql           # Complete teardown (irreversible)
├── powerbi/
│   ├── measures.dax              # All 12 DAX measures + RLS expression
│   └── exports/                  # Screenshot placeholder
├── tableau/
│   └── calculated_fields.md     # All Tableau LOD and table calc expressions
├── excel/
│   └── StockExtract.bas          # Validated Monday stock extract VBA module
├── tests/
│   ├── reconciliation.sql        # R1–R4 data integrity checks
│   ├── test_cases.md             # 28 test cases across all layers
│   └── test_results.md           # Test run results (all pass)
├── docs/
│   ├── setup.md                  # End-to-end setup guide
│   ├── kpi_definitions.md        # Authoritative KPI definitions (11 KPIs)
│   ├── data_dictionary.md        # Column-level data dictionary
│   └── powerbi_vs_tableau.md    # Platform comparison document
├── diagrams/
│   └── png/                      # ERD and architecture diagram placeholder
├── screenshots/                  # Dashboard screenshot placeholder
├── CHANGELOG.md
├── LICENSE
└── README.md
```

---

## Star Schema

```
                       ┌─────────────┐
                       │  DIM_DATE   │
                       │  (731 rows) │
                       └──────┬──────┘
                              │
          ┌───────────────────┼───────────────────┐
          │                   │                   │
   ┌──────┴──────┐    ┌───────┴───────┐   ┌──────┴──────┐
   │ FACT_SALES  │    │               │   │FACT_INVENTORY│
   │ ~225 000    │    │  DIM_STORE    │   │ ~9 600 rows │
   │ rows        │    │  (12 stores)  │   │ (Sunday      │
   └──────┬──────┘    └───────┬───────┘   │ snapshots)  │
          │                   │           └──────┬──────┘
          └───────────────────┴───────────────────┘
                              │
                       ┌──────┴──────┐
                       │ DIM_PRODUCT │
                       │ (400 SKUs)  │
                       └─────────────┘
```

**Key design decisions:**

- `FACT_SALES` grain: one row per transaction line (transaction × SKU)
- `FACT_INVENTORY` grain: Sunday weekly snapshot (store × SKU × week)
- `ON_HAND_QTY` is **semi-additive** — sums across stores and products but NOT across time
- Fiscal year: April–March, labelled by ending year (FY2025 = Apr 2024–Mar 2025)
- ISO day-of-week via `TRUNC(d,'IW')` — NLS-independent

---

## KPIs

| # | KPI | Additive? |
|---|---|---|
| 1 | Net Sales £ | Yes |
| 2 | Gross Margin £ | Yes |
| 3 | Gross Margin % | No (ratio) |
| 4 | Units Sold | Yes |
| 5 | Transactions | No (DISTINCTCOUNT) |
| 6 | Avg Basket Value £ | No (ratio) |
| 7 | YoY Growth % | No (ratio) |
| 8 | Closing On Hand | Semi-additive |
| 9 | Stockout Rate % | No (ratio) |
| 10 | Stock Cover Days | No (ratio) |
| 11 | Sell-Through % | No (ratio) |

See [`docs/kpi_definitions.md`](docs/kpi_definitions.md) for complete definitions.

---

## Data Quality Checks

Five checks run before every MV refresh:

| Check | Severity | Blocks refresh? |
|---|---|---|
| `NET_AMOUNT_ARITHMETIC` | FAIL | Yes |
| `QTY_POSITIVE` | FAIL | Yes |
| `NO_FUTURE_DATES` | FAIL | Yes |
| `NEGATIVE_MARGIN_LINES` | WARN | No |
| `SNAPSHOT_COMPLETE` | FAIL | Yes |

If any FAIL-severity check fails, `MV_SALES_MONTHLY` is **not** refreshed. The dashboard continues showing last week's correct data rather than this week's incorrect data.

---

## Quick Start

```sql
-- 1. As SYSDBA
@sql/00_create_users.sql

-- 2. As RETAIL_DW
@sql/01_ddl.sql
@sql/02_generate_data.sql
@sql/03_views.sql
@sql/04_pkg_dw_refresh.sql

-- 3. Run reconciliation checks (expect all 0 rows)
@tests/reconciliation.sql

-- 4. Manual DQ + MV refresh
EXEC pkg_dw_refresh.refresh_all;
```

Full instructions: [`docs/setup.md`](docs/setup.md)

---

## Security

- Oracle passwords are **never** stored in any file in this repository.
- The VBA macro reads the password from the `RETAIL_DW_PWD` Windows environment variable.
- `.gitignore` excludes `*.env`, connection files, and credential files.

---

## Tests

28 test cases across SQL, Power BI, Tableau, and VBA layers. All pass against the generated dataset. See [`tests/test_cases.md`](tests/test_cases.md) and [`tests/test_results.md`](tests/test_results.md).

---

## License

MIT — see [`LICENSE`](LICENSE).
