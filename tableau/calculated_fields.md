# Tableau Calculated Fields — Northgate Retail BI

**Author:** Erinder Simakaj

This document lists every Tableau calculated field, parameter, and table calculation required for the Northgate Retail dashboard. Each entry states its type, the expression, and the design notes that explain non-obvious choices.

---

## Parameters

### P_Date_Type
| Property | Value |
|---|---|
| Type | String |
| Allowable values | `Month`, `Quarter`, `Year` |
| Default | `Month` |

Used by several date-dimension fields to control the granularity of the time axis without rebuilding the view.

---

## Dimension Calculated Fields

### FISCAL_PERIOD_LABEL
```
// Returns the fiscal period label (e.g. "FY2025 Q1") for any calendar date.
// Fiscal year runs April–March and is labelled by the ENDING calendar year.
// April 2024 → March 2025 = FY2025.

"FY" + STR(
  IF MONTH([Cal Date]) >= 4
    THEN YEAR([Cal Date]) + 1
    ELSE YEAR([Cal Date])
  END
) + " Q" + STR(
  IF MONTH([Cal Date]) >= 4
    THEN INT((MONTH([Cal Date]) - 4) / 3) + 1
    ELSE INT((MONTH([Cal Date]) + 8) / 3) + 1
  END
)
```

### ISO_WEEK_START
```
// Returns the Monday that starts the ISO week containing [Cal Date].
// DATETRUNC('week', ...) is locale-dependent in Tableau (Mon or Sun).
// This formula is NLS-safe: it uses DATEPART('weekday') with week_start='Monday'.
[Cal Date] - (DATEPART('weekday', [Cal Date], 'Monday') - 1)
```

---

## Metric Calculated Fields

### Net Sales
```
SUM([Net Amount])
```

### Gross Margin £
```
SUM([Net Amount]) - SUM([Cost Amount])
```

### Gross Margin %
```
// ZN avoids division-by-zero in empty partitions.
ZN(SUM([Net Amount]) - SUM([Cost Amount])) / NULLIF(SUM([Net Amount]), 0)
```

### Units Sold
```
SUM([Qty])
```

### Transactions
```
// COUNTD collapses multi-line baskets to a single basket count.
COUNTD([Txn Id])
```

### Avg Basket Value
```
SUM([Net Amount]) / NULLIF(COUNTD([Txn Id]), 0)
```

---

## LOD Calculated Fields

> **LOD primer used in this project:**  
> `FIXED` ignores all view filters except dimension filters.  
> `INCLUDE` adds dimensions to the current level of detail (more granular).  
> `EXCLUDE` removes dimensions from the current level of detail (less granular).

### Store Net Sales (FIXED — for % of total)
```
// Total net sales per store, unaffected by product or date filters.
// Use as the denominator when computing each product's share of store revenue.
{ FIXED [Store Key] : SUM([Net Amount]) }
```

### Product Share of Store Revenue
```
SUM([Net Amount]) / [Store Net Sales (FIXED)]
```

### Monthly Sales per Store (INCLUDE — for drill-through)
```
// Useful when the view is at product level but you need the store-month
// subtotal to show alongside product-level rows.
{ INCLUDE [Store Key], [Month Date] : SUM([Net Amount]) }
```

### Category Avg Margin (EXCLUDE — for benchmark line)
```
// Average margin at category level, holding constant regardless of which
// individual SKUs are selected in the view. Use as a reference line.
{ EXCLUDE [Product Key] : AVG([Net Amount] - [Cost Amount]) }
```

### Last Snapshot On Hand (FIXED — semi-additive inventory)
```
// Inventory is semi-additive: on-hand quantities must NOT be summed across
// time. This LOD selects the maximum snapshot date per store-product
// combination, then sums only the on-hand at that date.
//
// Step 1 — identify the latest snapshot date in the current filter context.
{ FIXED [Store Key], [Product Key] :
    MAX(IF [Snapshot Date Key] = { FIXED : MAX([Snapshot Date Key]) }
        THEN [On Hand Qty]
        END)
}
```

> **Why not simply MAX([On Hand Qty])?** That would return the highest
> on-hand value ever recorded, not the most recent. The FIXED LOD locks
> the date to the global maximum snapshot date, ensuring the number
> represents closing stock, not peak stock.

### Stockout Flag (1 / 0)
```
// 1 when the closing on-hand is 0, 0 otherwise.
IF [Last Snapshot On Hand (FIXED)] = 0 THEN 1 ELSE 0 END
```

### Stockout Rate %
```
SUM([Stockout Flag (1 / 0)]) / COUNTD([Product Key] + "|" + STR([Store Key]))
```

---

## Table Calculations

Table calculations are order-dependent. The settings shown use **Compute Using: Date** unless stated otherwise.

### YoY Growth %
```
// Percentage change versus the same period last year.
// Requires the date axis to include BOTH the current and prior year.
(SUM([Net Amount]) - LOOKUP(SUM([Net Amount]), -12)) /
ABS(LOOKUP(SUM([Net Amount]), -12))
```
**Compute using:** Month (Date)  
**Restarting every:** Year

> `LOOKUP(expr, -12)` moves back 12 monthly periods. Use `-52` for weekly.  
> Wrap in `ISNULL` guards if the prior year may not exist in all filters.

### Running YTD Net Sales
```
// Cumulative net sales from the start of the fiscal year to the current month.
RUNNING_SUM(SUM([Net Amount]))
```
**Compute using:** Month (Date)  
**Restarting every:** Year  

### Regional Rank by Net Sales
```
// Rank of each region by net sales within the current view partition.
// Ties are broken by alphabetical region name (secondary sort).
RANK(SUM([Net Amount]), 'desc')
```
**Compute using:** Region  

### 3-Month Rolling Average Net Sales
```
// Smoothed sales trend to reduce week-to-week noise.
WINDOW_AVG(SUM([Net Amount]), -2, 0)
```
**Compute using:** Month (Date)  

---

## Notes on Semi-Additive Measures in Tableau

Tableau does not have a native "last period only" aggregation equivalent to Power BI's `LASTNONBLANK`. The recommended approach is:

1. Use a **FIXED LOD** to anchor inventory figures to the latest snapshot date at the required grain (store × product).  
2. Display inventory on a **separate worksheet** from sales, then combine views with **Dashboard Actions** so filters flow correctly.  
3. Never place `SUM([On Hand Qty])` directly on a shelf — it will sum across all snapshot dates, producing grossly inflated stock figures.

---

## Row-Level Security

Tableau RLS is enforced via **User Filters** or a **User Group** data source filter.

| Approach | Implementation |
|---|---|
| User Filter | `USERNAME()` function compared against a "user–region" mapping table joined to DIM_STORE |
| Row-level entitlement table | Join `USER_ENTITLEMENTS(username, region)` → DIM_STORE before publishing to Tableau Server |

Recommended: use a live connection to Oracle with the **user entitlement table** pattern so permissions are managed in the database, not in the workbook.
