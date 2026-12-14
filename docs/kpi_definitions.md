# KPI Definitions — Northgate Retail BI

**Author:** Erinder Simakaj  
**Last updated:** 2026-12-14

This document is the single source of truth for all 11 KPIs. Any discrepancy between a dashboard number and this document should be resolved in favour of this document.

---

## Glossary

| Term | Definition |
|---|---|
| **Basket** | A single customer shopping visit; identified by `TXN_ID`. |
| **Line** | One SKU within a basket; each row in FACT_SALES. |
| **Snapshot date** | A Sunday; the grain of FACT_INVENTORY weekly captures. |
| **Fiscal year** | April–March, labelled by the ending calendar year. FY2025 = April 2024–March 2025. |
| **Closing on hand** | On-hand quantity at the most recent inventory snapshot within the selected period. |

---

## KPI 01 — Net Sales £

| Property | Value |
|---|---|
| Definition | Sum of `NET_AMOUNT` across all selected sale lines |
| Formula | `SUM(FACT_SALES.NET_AMOUNT)` |
| Unit | British Pounds Sterling (£) |
| Additive? | Yes — sums correctly across all dimensions and time periods |
| Source field | `FACT_SALES.NET_AMOUNT` = `GROSS_AMOUNT − DISCOUNT_AMOUNT` |

---

## KPI 02 — Gross Margin £

| Property | Value |
|---|---|
| Definition | Net sales revenue minus cost of goods sold |
| Formula | `SUM(NET_AMOUNT) − SUM(COST_AMOUNT)` |
| Unit | £ |
| Additive? | Yes |
| Source fields | `FACT_SALES.NET_AMOUNT`, `FACT_SALES.COST_AMOUNT` |

---

## KPI 03 — Gross Margin %

| Property | Value |
|---|---|
| Definition | Gross Margin as a percentage of Net Sales |
| Formula | `Gross Margin £ / Net Sales` |
| Unit | Percentage (displayed as %) |
| Additive? | No — cannot be averaged; must be recomputed from components |
| Zero-division | Returns `BLANK` / `NULL` when Net Sales = 0 |

---

## KPI 04 — Units Sold

| Property | Value |
|---|---|
| Definition | Total number of individual items sold |
| Formula | `SUM(FACT_SALES.QTY)` |
| Unit | Integer count |
| Additive? | Yes |

---

## KPI 05 — Transactions

| Property | Value |
|---|---|
| Definition | Count of distinct customer baskets (shopping visits) |
| Formula | `COUNT DISTINCT(FACT_SALES.TXN_ID)` |
| Unit | Integer count |
| Additive? | No — `DISTINCTCOUNT` cannot be summed across time; recalculate at each grain |
| Pitfall | Summing pre-aggregated transaction counts across categories will double-count baskets containing items from multiple categories |

---

## KPI 06 — Average Basket Value £

| Property | Value |
|---|---|
| Definition | Average net spend per shopping visit |
| Formula | `Net Sales / Transactions` |
| Unit | £ |
| Additive? | No — recompute from components |
| Zero-division | Returns `BLANK` when Transactions = 0 |

---

## KPI 07 — YoY Growth %

| Property | Value |
|---|---|
| Definition | Percentage change in Net Sales versus the same period in the prior fiscal year |
| Formula | `(Current Net Sales − Prior Year Net Sales) / ABS(Prior Year Net Sales)` |
| Unit | Percentage |
| Additive? | No — recompute from components |
| Prior year | Defined by `SAMEPERIODLASTYEAR` (Power BI) or `LOOKUP(expr, -12)` (Tableau, monthly axis) |
| Zero-division | Returns `BLANK` when prior-year sales = 0 |

---

## KPI 08 — Closing On Hand

| Property | Value |
|---|---|
| Definition | Stock on hand at the most recent Sunday inventory snapshot within the selected date range |
| Formula | `SUM(ON_HAND_QTY)` **at the last snapshot date only** |
| Unit | Integer (units) |
| Additive? | **Semi-additive** — sums correctly across stores and products but **must NOT be summed across time** |
| Implementation | Power BI: `LASTNONBLANK` pattern. Tableau: `FIXED LOD` anchored to `MAX(snapshot_date_key)`. |
| Pitfall | Summing `ON_HAND_QTY` across all snapshot dates produces a figure ~52× too large for a full year. |

---

## KPI 09 — Stockout Rate %

| Property | Value |
|---|---|
| Definition | Percentage of store × active-product combinations showing zero on-hand at the latest snapshot |
| Formula | `COUNT(store-product pairs with ON_HAND = 0) / COUNT(all store-product pairs)` at last snapshot |
| Unit | Percentage |
| Additive? | No — recompute at each grain |
| Benchmark | A rate above 5% typically triggers a replenishment escalation review |

---

## KPI 10 — Stock Cover Days

| Property | Value |
|---|---|
| Definition | Number of days the closing stock would last at the trailing-28-day average daily sales rate |
| Formula | `Closing On Hand / (Units sold in trailing 28 days / 28)` |
| Unit | Days (decimal) |
| Additive? | No — recompute from components |
| Zero-division | Returns `BLANK` when trailing 28-day sales = 0 (new SKU, seasonal gap) |
| Interpretation | < 7 days: urgent replenishment needed. > 90 days: possible overstock. |

---

## KPI 11 — Sell-Through %

| Property | Value |
|---|---|
| Definition | Proportion of available stock that was sold within the selected period |
| Formula | `Units Sold / (Units Sold + Closing On Hand)` |
| Unit | Percentage |
| Additive? | No — recompute from components |
| Zero-division | Returns `BLANK` when both Units Sold and Closing On Hand are 0 |
| Interpretation | High sell-through (> 80%) signals strong demand; low (< 30%) may indicate overstock or poor assortment. |
