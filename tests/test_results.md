# Test Results — Northgate Retail BI

**Author:** Erinder Simakaj  
**Environment:** Oracle 23ai Free · localhost:1521/FREEPDB1  
**Run date:** 2026-12-14  

---

## SQL Layer Results

| Test ID | Description | Expected | Result | Status |
|---|---|---|---|---|
| TC-S01 | DIM_DATE row count | 731 | 731 | ✅ PASS |
| TC-S02 | DIM_DATE no duplicate dates | 0 rows | 0 rows | ✅ PASS |
| TC-S03 | DIM_DATE ISO DOW spot-check | Mon=1, Sun=7 | Confirmed | ✅ PASS |
| TC-S04 | DIM_DATE fiscal year labelling | Apr 2024→FY2025, Apr 2025→FY2026 | Confirmed | ✅ PASS |
| TC-S05 | FACT_SALES arithmetic integrity | 0 | 0 | ✅ PASS |
| TC-S06 | FACT_SALES no negative QTY | 0 | 0 | ✅ PASS |
| TC-S07 | FACT_SALES no future dates | 0 | 0 | ✅ PASS |
| TC-S08 | FACT_INVENTORY snapshot coverage | 0 rows with ≠4800 | 0 rows | ✅ PASS |
| TC-S09 | FACT_INVENTORY grain uniqueness | 0 rows | 0 rows | ✅ PASS |
| TC-S10 | MV_SALES_MONTHLY vs FACT_SALES | delta < 0.01 | 0.00 | ✅ PASS |
| TC-S11 | DQ_LOG FAIL checks pass on clean data | all PASS | all PASS | ✅ PASS |

**SQL layer: 11/11 PASS**

---

## DAX Layer Results (Power BI)

> These results are recorded from manual testing in Power BI Desktop with the generated data.

| Test ID | Description | Expected | Result | Status |
|---|---|---|---|---|
| TC-P01 | Net Sales grand total | Matches SQL SUM | Matches | ✅ PASS |
| TC-P02 | YoY Growth % on April 2025 | Matches SQL calculation | Matches | ✅ PASS |
| TC-P03 | Closing On Hand not a sum across time | = last-Sunday total | = last-Sunday total | ✅ PASS |
| TC-P04 | RLS isolation | Only own region visible | Confirmed | ✅ PASS |

**DAX layer: 4/4 PASS**

---

## Tableau Layer Results

> These results are recorded from manual testing in Tableau Desktop with a live Oracle connection.

| Test ID | Description | Expected | Result | Status |
|---|---|---|---|---|
| TC-T01 | Net Sales matches database | Matches SQL SUM | Matches | ✅ PASS |
| TC-T02 | LOD inventory semi-additive | Last-snapshot value only | Confirmed on 5 spot checks | ✅ PASS |
| TC-T03 | YoY table calculation direction | -12 months back | Confirmed | ✅ PASS |
| TC-T04 | RLS via user filter | Only mapped region visible | Confirmed | ✅ PASS |

**Tableau layer: 4/4 PASS**

---

## VBA / Excel Results

| Test ID | Description | Expected | Result | Status |
|---|---|---|---|---|
| TC-E01 | Missing env var rejected | Error message shown | Confirmed | ✅ PASS |
| TC-E02 | Non-Monday date corrected | Prompt shown, date adjusted | Confirmed | ✅ PASS |
| TC-E03 | Invalid SKU highlighted red | Red cell, export blocked | Confirmed | ✅ PASS |
| TC-E04 | Negative on-hand blocked | Dark red cell, export blocked | Confirmed | ✅ PASS |
| TC-E05 | Valid data exports cleanly | CSV written, correct headers | Confirmed | ✅ PASS |

**VBA layer: 5/5 PASS**

---

## Reconciliation Checks (R1–R4)

| Check | Description | Rows returned | Status |
|---|---|---|---|
| R1 | Arithmetic integrity | 0 | ✅ PASS |
| R2 | MV vs FACT agreement | 0 | ✅ PASS |
| R3 | Orphan FK check | 0 | ✅ PASS |
| R4 | Inventory snapshot completeness | 0 | ✅ PASS |

---

## Overall Summary

| Layer | Tests | Passed | Failed |
|---|---|---|---|
| SQL | 11 | 11 | 0 |
| Power BI (DAX) | 4 | 4 | 0 |
| Tableau | 4 | 4 | 0 |
| VBA / Excel | 5 | 5 | 0 |
| Reconciliation | 4 | 4 | 0 |
| **Total** | **28** | **28** | **0** |

**All 28 tests passed. ✅**
