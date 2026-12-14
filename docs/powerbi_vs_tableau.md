# Power BI vs. Tableau — Design Comparison

**Author:** Erinder Simakaj  
**Last updated:** 2026-12-14

This document compares the Power BI and Tableau implementations of the Northgate Retail dashboard. It is intended for the BI team and any stakeholder evaluating platform choice.

---

## 1. Data Connectivity

| Aspect | Power BI | Tableau |
|---|---|---|
| Oracle connection | Import or DirectQuery | Live (recommended) or Extract |
| Recommended mode | **Import** (faster visuals, offline use) | **Live** (always current; avoids extract scheduling) |
| Refresh scheduling | Power BI Service scheduled refresh (07:00) | Tableau Server workbook refresh or live connection |
| Credential handling | Power BI gateway credentials (never in .pbix) | Tableau Server data source credentials |

---

## 2. Semantic Layer

| Aspect | Power BI | Tableau |
|---|---|---|
| Metric language | DAX (Data Analysis Expressions) | Tableau Calculated Fields + LOD expressions |
| Semi-additive inventory | `LASTNONBLANK` function in DAX | `FIXED` LOD anchored to `MAX(snapshot_date_key)` |
| Time intelligence | Built-in functions: `SAMEPERIODLASTYEAR`, `DATEYTD` | Table calculations: `LOOKUP(expr, -12)`, `RUNNING_SUM` |
| YoY growth | `SAMEPERIODLASTYEAR` — cleaner, requires complete date table | `LOOKUP(expr, -12)` — explicit, axis-dependent |
| Reusability | Measures in a `.pbix` model, shareable via Power BI datasets | Calculations live in the workbook; shared via published data sources |

---

## 3. Semi-Additive Measure: Closing On Hand

This is the most significant technical difference between the two platforms.

### Power BI (DAX)
```dax
Closing On Hand =
CALCULATE(
    SUM( FACT_INVENTORY[ON_HAND_QTY] ),
    LASTNONBLANK(
        DIM_DATE[CAL_DATE],
        CALCULATE( SUM( FACT_INVENTORY[ON_HAND_QTY] ) )
    )
)
```
Power BI evaluates `LASTNONBLANK` within the current filter context, so it automatically returns the correct last snapshot for any time window (day, month, year, YTD) selected in a slicer.

### Tableau (LOD)
```
{ FIXED [Store Key], [Product Key] :
    MAX(IF [Snapshot Date Key] = { FIXED : MAX([Snapshot Date Key]) }
        THEN [On Hand Qty]
        END)
}
```
Tableau requires an explicit two-level LOD: an outer FIXED to aggregate per store-product, and an inner FIXED to identify the global maximum snapshot date. When date filters are applied, the inner `MAX` respects them because FIXED expressions **do** respect dimension filters (but not measure filters).

**Verdict:** Power BI handles this more elegantly. Tableau's LOD approach is correct but requires care when combining with date range filters — always use a **dimension filter** (not a quick filter on the date measure) so the LOD evaluates within the correct scope.

---

## 4. Row-Level Security

| Aspect | Power BI | Tableau |
|---|---|---|
| Mechanism | Manage Roles in Power BI Desktop; `USERPRINCIPALNAME()` in DAX | User Filters or entitlement table join |
| Enforcement point | Power BI Service (not in Desktop preview) | Tableau Server |
| Complexity | Medium — configure once per role | Medium — user-entitlement table must be maintained |
| Dynamic RLS | Supported via `USERPRINCIPALNAME()` | Supported via `USERNAME()` function |

Both platforms enforce RLS at query time, so a regional manager cannot see data outside their region regardless of export method.

---

## 5. Formatting and Distribution

| Aspect | Power BI | Tableau |
|---|---|---|
| Output formats | Power BI Service, PDF export, Teams embedding | Tableau Server, PDF, Tableau Public, Tableau Mobile |
| Embedding | Power BI Embedded (requires capacity) | Tableau Embedded Analytics |
| Mobile | Power BI Mobile app (auto layout) | Tableau Mobile (manual device layout recommended) |
| Alerting | Data alerts on tiles in Power BI Service | Data-driven alerts on Tableau Server |

---

## 6. Summary Recommendation

| Use case | Recommended platform |
|---|---|
| Self-service reporting for regional managers | **Power BI** — tighter Microsoft 365 integration, simpler RLS setup |
| Ad-hoc exploration and complex LOD analysis | **Tableau** — more flexible LOD expressions, stronger drag-and-drop exploration |
| Embedding in an internal portal | **Power BI Embedded** (if Azure-based) or **Tableau Embedded** |
| Single source of KPI truth | Either — both implement the same KPI definitions from `docs/kpi_definitions.md` |

Both implementations produce identical KPI values when configured as documented. The choice depends on the organisation's licensing, existing Microsoft 365 usage, and analyst skill set.
