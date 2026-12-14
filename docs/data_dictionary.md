# Data Dictionary — Northgate Retail BI

**Author:** Erinder Simakaj  
**Last updated:** 2026-12-14

---

## Schema Overview

| Table | Type | Rows (generated) | Grain |
|---|---|---|---|
| `DIM_DATE` | Dimension | 731 | One row per calendar day (2 fiscal years) |
| `DIM_STORE` | Dimension | 12 | One row per physical retail store |
| `DIM_PRODUCT` | Dimension | 400 | One row per active or retired SKU |
| `FACT_SALES` | Fact | ~225 000 | One row per sale line (transaction × SKU) |
| `FACT_INVENTORY` | Fact | ~9 600 | One row per Sunday × store × active SKU |
| `ETL_RUN_LOG` | Operational | grows | One row per PKG_DW_REFRESH execution |
| `DQ_LOG` | Operational | grows | One row per DQ check per execution |

Reporting objects:

| Object | Type | Refreshed |
|---|---|---|
| `MV_SALES_MONTHLY` | Materialised View | On demand via PKG_DW_REFRESH |
| `VW_SALES_YOY` | View | Real-time |
| `VW_INVENTORY_HEALTH` | View | Real-time |

---

## DIM_DATE

| Column | Data type | Description |
|---|---|---|
| `DATE_KEY` | NUMBER(8) PK | Surrogate key in YYYYMMDD format |
| `CAL_DATE` | DATE | Calendar date |
| `DAY_OF_WEEK_ISO` | NUMBER(1) | 1 = Monday … 7 = Sunday (ISO 8601, NLS-independent) |
| `DAY_NAME` | VARCHAR2(9) | Full day name (Monday … Sunday) |
| `WEEK_START_DATE` | DATE | Monday that starts the ISO week |
| `CAL_MONTH` | NUMBER(2) | Calendar month (1–12) |
| `CAL_MONTH_NAME` | VARCHAR2(9) | Full month name |
| `CAL_YEAR` | NUMBER(4) | Calendar year |
| `FISCAL_YEAR` | NUMBER(4) | Fiscal year (April–March, labelled by ending year) |
| `FISCAL_QUARTER` | NUMBER(1) | Fiscal quarter (1–4) |
| `IS_SUNDAY` | CHAR(1) | 'Y' when the row is a Sunday inventory snapshot date |

---

## DIM_STORE

| Column | Data type | Description |
|---|---|---|
| `STORE_KEY` | NUMBER PK | Surrogate key (Oracle IDENTITY) |
| `STORE_CODE` | VARCHAR2(10) UNIQUE | Business natural key (e.g. NW-001) |
| `STORE_NAME` | VARCHAR2(100) | Display name |
| `REGION` | VARCHAR2(50) | Geographic region (North, South, East, West) |
| `STORE_FORMAT` | VARCHAR2(20) | Store format: Superstore / High-Street / Outlet |
| `OPEN_DATE` | DATE | Date the store opened |
| `IS_ACTIVE` | CHAR(1) | 'Y' = trading, 'N' = closed |

---

## DIM_PRODUCT

| Column | Data type | Description |
|---|---|---|
| `PRODUCT_KEY` | NUMBER PK | Surrogate key (Oracle IDENTITY) |
| `SKU` | VARCHAR2(20) UNIQUE | Stock-keeping unit code |
| `PRODUCT_NAME` | VARCHAR2(200) | Description |
| `CATEGORY` | VARCHAR2(50) | Merchandise category |
| `SUBCATEGORY` | VARCHAR2(50) | Sub-category |
| `UNIT_COST` | NUMBER(10,2) | Standard cost per unit £ |
| `UNIT_RRP` | NUMBER(10,2) | Recommended retail price £ |
| `IS_ACTIVE` | CHAR(1) | 'Y' = current range, 'N' = discontinued |

---

## FACT_SALES

| Column | Data type | Description |
|---|---|---|
| `SALE_ID` | NUMBER PK | Surrogate key (Oracle IDENTITY) |
| `TXN_ID` | VARCHAR2(20) | Transaction (basket) identifier |
| `DATE_KEY` | NUMBER(8) FK→DIM_DATE | Sale date |
| `STORE_KEY` | NUMBER FK→DIM_STORE | Store where sale occurred |
| `PRODUCT_KEY` | NUMBER FK→DIM_PRODUCT | Product sold |
| `CHANNEL` | VARCHAR2(10) | IN-STORE or ONLINE |
| `QTY` | NUMBER | Quantity sold (always > 0) |
| `GROSS_AMOUNT` | NUMBER(10,2) | Revenue at RRP before discounts £ |
| `DISCOUNT_AMOUNT` | NUMBER(10,2) | Total discount applied £ |
| `NET_AMOUNT` | NUMBER(10,2) | GROSS − DISCOUNT; always = GROSS − DISCOUNT (DQ check R1) |
| `COST_AMOUNT` | NUMBER(10,2) | Cost of goods sold £ |

**Key constraints:** `NET_AMOUNT = GROSS_AMOUNT − DISCOUNT_AMOUNT` (enforced by DQ check R1); `QTY > 0` (enforced by DQ check R2).

---

## FACT_INVENTORY

| Column | Data type | Description |
|---|---|---|
| `SNAPSHOT_DATE_KEY` | NUMBER(8) PK+FK→DIM_DATE | Inventory snapshot date (always a Sunday) |
| `STORE_KEY` | NUMBER PK+FK→DIM_STORE | Store |
| `PRODUCT_KEY` | NUMBER PK+FK→DIM_PRODUCT | Product |
| `ON_HAND_QTY` | NUMBER | Closing units on hand at snapshot |
| `ON_ORDER_QTY` | NUMBER | Units on purchase order not yet received |
| `REORDER_POINT` | NUMBER | Stock level that triggers replenishment |

**Primary key:** composite `(SNAPSHOT_DATE_KEY, STORE_KEY, PRODUCT_KEY)` — uniquely identifies one week × store × SKU snapshot.

**Semi-additive note:** `ON_HAND_QTY` must NOT be summed across time. Use the last-snapshot pattern described in `docs/kpi_definitions.md`.

---

## ETL_RUN_LOG

| Column | Data type | Description |
|---|---|---|
| `RUN_ID` | NUMBER PK | Surrogate key (Oracle IDENTITY) |
| `STATUS` | VARCHAR2(10) | RUNNING / SUCCESS / FAILED |
| `STARTED_AT` | TIMESTAMP | Run start time (set on INSERT) |
| `FINISHED_AT` | TIMESTAMP | Run end time (set by LOG_RUN procedure) |
| `MESSAGE` | VARCHAR2(4000) | Human-readable outcome or error |

---

## DQ_LOG

| Column | Data type | Description |
|---|---|---|
| `DQ_ID` | NUMBER PK | Surrogate key (Oracle IDENTITY) |
| `RUN_ID` | NUMBER FK→ETL_RUN_LOG | Parent run |
| `CHECK_NAME` | VARCHAR2(100) | One of: NET_AMOUNT_ARITHMETIC, QTY_POSITIVE, NO_FUTURE_DATES, NEGATIVE_MARGIN_LINES, SNAPSHOT_COMPLETE |
| `SEVERITY` | VARCHAR2(4) | FAIL (blocks MV refresh) or WARN (advisory) |
| `ROWS_FAILED` | NUMBER | Count of rows that failed this check |
| `STATUS` | VARCHAR2(4) | PASS / FAIL / WARN |
| `CHECKED_AT` | TIMESTAMP | Timestamp of this check's execution |
