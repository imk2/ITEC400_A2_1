# Emirates Drive Motors EDW & PMO Data Mining — Verified Execution Results Summary

**Course:** ITEC 400 — Data Warehousing and Mining (Assignment II, Team 1)  
**Database Engine:** `PostgreSQL 19.0 (Ubuntu 19.0-2.pgdg26.04+1) on x86_64-pc-linux-gnu`  
**Database Name:** `emirates_drive_edw`  
**Deterministic Seed:** `set.seed(400)`  
**Verification Status:** Executed end-to-end with **0.00 AED** reconciliation variance across staging, fact, and OLAP cube layers.

---

## 1. Raw Extraction, Cleansing, Reject Log & Warehouse Load Audit

Source file: `outputs/etl_audit_summary.csv` and `staging.etl_reject_log`

| Source / Target Dataset | Raw Rows | Duplicates Removed | Quarantined Rejects (`etl_reject_log`) | Clean Loaded Rows | Net Revenue (AED) | Verified Cleansing & SCD Notes |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `oltp_vehicle_sales.csv` | 1,200 | 0 | 12 | 1,188 | 252,552,950.00 | 36 blank discounts imputed to `0.00 AED`; 6 missing `invoice_no`/`vin` + 6 missing `list_price_aed` rejected |
| `branch_records.xlsx` (3 sheets) | 615 | 30 | 6 | 579 | 111,675,800.04 | Dubai (228), Abu_Dhabi (201), Northern_Emirates (186); 18 intra-sheet + 12 cross-source duplicates removed; `USD -> AED (* 3.6725)` & `miles -> km (* 1.60934)` applied; 3 missing keys + 3 invalid/negative prices rejected |
| **`dw.fact_vehicle_sales`** | **1,815** | **30** | **18** | **1,767** | **364,228,750.04** | **1,188 OLTP + 579 Branch Excel rows; 114 sales matched historical SCD-2 V1 customer SKs; fallback `-1` SK used for 4 walk-in customers, 3 legacy dealer codes, and 3 import vehicle specs** |
| `customers_vehicles_api.json` | 620 | 58 | 0 | 562 (`dim_customer`) / 24 (`dim_vehicle`) | — | 520 unique customers + **42 SCD Type 2 historical transitions** = 562 version rows (+1 `-1` Unknown row = 563 total rows in `dw.dim_customer`); 24 canonical trims (+1 `-1` row = 25 rows in `dw.dim_vehicle`) with `engine_cc / 1000 -> engine_liters` |
| `web_clickstream.log` | 2,301 | 47 | 0 | 2,254 hits / 430 sessions | — | Removed 47 duplicate hits within `<= 1s` (same IP + session + URL); 430 user sessions (**220 abandoned** [51.16%], **210 completed** [48.84%]) |
| `it_project_log.csv` (`dw.fact_it_projects`) | 520 | 0 | 0 | 520 | — | **494 completed projects** + **26 active projects** (`actual_end_date` blank -> `end_date_sk = -1`, `actual_days = NULL`, `schedule_slip_days = NULL`) |

### Dimension Table Row Counts (Including Seeded `-1` 'Unknown' Surrogate Keys)
- `dw.dim_date`: **1,827** rows (`-1` Unknown + 1,826 calendar days from `2023-01-01` to `2027-12-31`, UAE Sat/Sun weekend flag)
- `dw.dim_dealer`: **7** rows (`-1` Unknown + 6 canonical UAE branches mapped from 34 raw aliases in `staging.map_dealer_codes`)
- `dw.dim_vehicle`: **25** rows (`-1` Unknown + 24 vehicle trims across SUV, Crossover, Sedan, Pickup, Coupe)
- `dw.dim_customer`: **563** rows (`-1` Unknown + 562 SCD-2 customer version records: 520 current `is_current = TRUE` + 42 expired `is_current = FALSE`)
- `dw.dim_channel`: **6** rows (`-1` Unknown + 5 omnichannel codes)
- `dw.dim_project`: **521** rows (`-1` Unknown + 520 PMO project records)

---

## 2. Three-Layer Revenue Reconciliation (Confirming Zero SCD-2 Join Fan-Out)

Source file: `outputs/olap_6_reconciliation.csv`

| Warehouse Layer | Row Count | Total Net Revenue (AED) | Total Gross Profit (AED) | Variance vs. Staging |
| :--- | ---: | ---: | ---: | ---: |
| `1_staging.stg_sales_clean` | 1,767 | 364,228,750.04 | 67,461,102.37 | 0.00 AED |
| `2_dw.fact_vehicle_sales` | 1,767 | 364,228,750.04 | 67,461,102.37 | 0.00 AED |
| `3_dw.mv_sales_cube` (`grouping_id = 7`) | 1,767 | 364,228,750.04 | 67,461,102.37 | 0.00 AED |

---

## 3. Executed OLAP Operations Summary (`sql/03_olap_cube.sql`)

### 3.1 Operation 1 — Roll-Up (`GROUP BY ROLLUP (year, quarter, month)`)
Source: `outputs/olap_1_rollup.csv` (50 rows across monthly, quarterly, annual, and grand-total levels)
- **2024 Annual Subtotal (`grouping_mask = 3`):** 544 units | Net Revenue = **113,232,750.01 AED** | Gross Profit = **20,866,281.80 AED** (`18.43%` margin)
- **2025 Annual Subtotal (`grouping_mask = 3`):** 611 units | Net Revenue = **124,221,200.05 AED** | Gross Profit = **22,885,904.86 AED** (`18.42%` margin, `+9.70%` YoY revenue growth)
- **2026 Annual Subtotal (`grouping_mask = 3`):** 612 units | Net Revenue = **126,774,799.98 AED** | Gross Profit = **23,708,915.71 AED** (`18.70%` margin, `+2.06%` YoY revenue growth)
- **Grand Total (`grouping_mask = 7`):** 1,767 units | Net Revenue = **364,228,750.04 AED** | Gross Profit = **67,461,102.37 AED** (`18.52%` overall gross margin)

### 3.2 Operation 2 — Drill-Down (`WHERE year = 2026` -> `Region -> City -> Branch Name`)
Source: `outputs/olap_2_drilldown_2026.csv`

| Year | Region | City | Branch Name | Units Sold | Net Revenue (AED) | Discount (AED) | Gross Profit (AED) | Margin % |
| :---: | :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| 2026 | Dubai | Dubai | Sheikh Zayed Road Flagship | 182 | 38,983,449.96 | 1,250,250.02 | 7,274,322.27 | 18.66% |
| 2026 | Abu Dhabi | Abu Dhabi | Abu Dhabi Corniche Hub | 139 | 28,644,199.96 | 818,900.03 | 5,449,774.47 | 19.03% |
| 2026 | Dubai | Dubai | Deira City Showroom | 112 | 23,194,449.97 | 744,850.02 | 4,305,471.38 | 18.56% |
| 2026 | Abu Dhabi | Al Ain | Al Ain Oasis Motors | 67 | 13,753,850.04 | 380,049.99 | 2,588,132.39 | 18.82% |
| 2026 | Northern Emirates | Sharjah | Sharjah Industrial Auto Center | 67 | 13,521,200.02 | 409,699.99 | 2,516,488.83 | 18.61% |
| 2026 | Northern Emirates | Ras Al Khaimah | Ras Al Khaimah Coastal Motors | 44 | 8,466,200.03 | 257,800.00 | 1,534,572.72 | 18.13% |
| 2026 | Unknown | Unknown | Unknown Branch (`dealer_sk = -1`) | 1 | 211,450.00 | 6,550.00 | 40,153.65 | 18.99% |

### 3.3 Operation 3 — Slice (`WHERE region = 'Dubai'` by Vehicle Category)
Source: `outputs/olap_3_slice_dubai.csv`
- **SUV:** 277 units | Net Revenue = **85,644,049.98 AED** | Gross Profit = **16,011,020.18 AED** | Avg Selling Price = `309,184.30 AED` (`18.69%` margin)
- **Crossover:** 228 units | Net Revenue = **35,077,750.10 AED** | Gross Profit = **6,431,740.89 AED** | ASP = `153,849.78 AED` (`18.34%` margin)
- **Sedan:** 188 units | Net Revenue = **28,538,150.01 AED** | Gross Profit = **5,160,721.33 AED** | ASP = `151,798.67 AED` (`18.08%` margin)
- **Pickup:** 73 units | Net Revenue = **12,750,099.98 AED** | Gross Profit = **2,222,725.31 AED** | ASP = `174,658.90 AED` (`17.43%` margin)
- **Coupe:** 30 units | Net Revenue = **6,971,949.99 AED** | Gross Profit = **1,387,017.65 AED** | ASP = `232,398.33 AED` (`19.89%` peak margin)

### 3.4 Operation 4 — Dice (`year IN (2025, 2026) AND region IN ('Dubai', 'Abu Dhabi') AND fuel_type = 'Hybrid'`)
Source: `outputs/olap_4_dice_hybrid.csv` (16 sub-cube cells; total Hybrid sub-cube revenue = **96,184,650.01 AED** across 432 units)
- **Top Sub-Cube Cell (2026, Dubai, Hybrid SUV):** 69 units | **19,711,699.99 AED** net revenue (`+24.67%` growth over 2025 Dubai Hybrid SUV's `15,811,299.99 AED` / 56 units) | `19.28%` gross margin.
- **2025–2026 Abu Dhabi Hybrid SUVs:** 52 units (`14,338,099.99 AED`, `19.00%` margin) in 2025 and 45 units (`12,478,649.99 AED`, `19.56%` margin) in 2026.

### 3.5 Operation 5 — Pivot (`tablefunc::crosstab()` & Portable `SUM(...) FILTER (WHERE ...)`)
Source: `outputs/olap_5a_pivot_crosstab.csv` & `outputs/olap_5b_pivot_filter.csv` (identical values across both implementations)

| Region | Petrol (AED) | Hybrid (AED) | Electric (AED) | Diesel (AED) | Unknown Model SK `-1` (AED) | Total Net Revenue (AED) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **Dubai** | 50,677,449.98 | 85,676,400.04 | 27,700,750.05 | 4,927,399.99 | 0.00 | **168,982,000.06** |
| **Abu Dhabi** | 38,790,999.90 | 61,749,649.99 | 19,368,400.03 | 3,497,000.00 | 115,700.00 | **123,521,749.92** |
| **Northern Emirates** | 22,835,600.00 | 32,380,499.98 | 12,378,250.06 | 3,050,050.02 | 369,400.00 | **71,013,800.06** |
| **Unknown (`dealer_sk = -1`)** | 359,000.00 | 211,450.00 | 140,750.00 | 0.00 | 0.00 | **711,200.00** |

---

## 4. PMO Data Mining Results (`mining_r/04_pmo_mining.R`)

### 4.1 Part A — IT Project Risk Clustering (`n = 494` Completed Projects; `26` Active Excluded)
Source files: `outputs/kmeans_k_evaluation.csv`, `outputs/cluster_summary.csv`, `outputs/elbow_silhouette.png`, `outputs/cluster_scatter.png`

**Model Selection (`k = 2..6`, Standardized Z-Scores, `nstart = 25`):**
- `k = 2`: Total WSS = `561.12` | Between-SS Ratio = `77.24%` | Average Silhouette = `0.7147`
- **`k = 3` (Optimal):** Total WSS = **`116.33`** | Between-SS Ratio = **`95.28%`** | **Average Silhouette = `0.7572`** *(exceeds `0.45` benchmark)*
- `k = 4`: Total WSS = `103.72` | Between-SS Ratio = `95.79%` | Average Silhouette = `0.6402`
- `k = 5`: Total WSS = `93.04` | Between-SS Ratio = `96.23%` | Average Silhouette = `0.4388`
- `k = 6`: Total WSS = `86.62` | Between-SS Ratio = `96.49%` | Average Silhouette = `0.2606`
- **Hierarchical Cross-Check (`hclust` with `ward.D2`):** **100.00% cluster assignment agreement** with K-Means (`k = 3`).

**Cluster Risk Profiles (`k = 3`):**

| Cluster ID & Risk Profile | Projects (`n`) | Portfolio Share | Avg Budget (AED) | Avg Actual Cost (AED) | Avg Cost Variance % | Avg Schedule Slip (Days) | Avg Change Requests | Avg QA Defects | Avg Team Size | Cluster Silhouette | Dominant Methodology |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| **Cluster 1: Low-Risk (On-Track)** | 220 | 44.5% | 217,498.18 | 219,766.16 | +1.09% | +0.5 | 2.0 | 4.4 | 6.0 | 0.7941 | Agile Scrum |
| **Cluster 2: Medium-Risk (Scope-Drift)** | 164 | 33.2% | 585,067.68 | 693,224.21 | +18.44% | +28.1 | 11.8 | 19.5 | 12.1 | 0.7322 | Hybrid |
| **Cluster 3: High-Risk (Critical Overrun)** | 110 | 22.3% | 1,411,011.82 | 2,110,012.41 | +49.55% | +74.2 | 25.6 | 46.2 | 20.5 | 0.7206 | Waterfall |

### 4.2 Part B — Web Clickstream Association Rule Mining (`n = 430` Portal Session Baskets)
Source files: `outputs/apriori_rules.csv`, `outputs/apriori_plot.png`  
Parameters: `supp >= 0.045`, `conf >= 0.62`, `minlen = 2`, `maxlen = 4`, `rhs = "booking_abandoned"`, pruned via `!is.redundant()` (`11` non-redundant rules discovered):

| Rank | Antecedent (`LHS`) | Consequent (`RHS`) | Support | Confidence | Lift | Session Count |
| :---: | :--- | :--- | ---: | ---: | ---: | ---: |
| 1 | `{credit_upload, models/suv}` | `{booking_abandoned}` | 0.1000 | 0.9348 | **1.8271** | 43 |
| 2 | `{models/suv, otp_verify}` | `{booking_abandoned}` | 0.1000 | 0.9348 | **1.8271** | 43 |
| 3 | `{credit_upload}` | `{booking_abandoned}` | 0.1767 | 0.9157 | **1.7897** | 76 |
| 4 | `{otp_verify}` | `{booking_abandoned}` | 0.1767 | 0.9157 | **1.7897** | 76 |
| 5 | `{finance_calc, models/sedan}` | `{booking_abandoned}` | 0.0767 | 0.8919 | **1.7432** | 33 |
| 6 | `{finance_calc}` | `{booking_abandoned}` | 0.3419 | 0.8547 | **1.6705** | 147 |
| 7 | `{models/ev_hybrid, trade_in_form}` | `{booking_abandoned}` | 0.0581 | 0.8333 | **1.6288** | 25 |
| 8 | `{home, trade_in_form}` | `{booking_abandoned}` | 0.1651 | 0.7978 | **1.5592** | 71 |
| 9 | `{trade_in_form}` | `{booking_abandoned}` | 0.2628 | 0.7958 | **1.5554** | 113 |
| 10 | `{configurator_3d, insurance_quote}` | `{booking_abandoned}` | 0.0977 | 0.7925 | **1.5489** | 42 |
| 11 | `{insurance_quote}` | `{booking_abandoned}` | 0.1628 | 0.7865 | **1.5373** | 70 |

### 4.3 Secondary Association Rule Verification on Binned PMO IT Project Attributes (`n = 494`)
Source file: `outputs/pmo_project_rules.csv`
- `{team=large_team} => {schedule=severe_slip}`: Support = `0.2227`, Confidence = `1.0000`, Lift = **`4.4909`** (`110` projects)
- `{defects=high_defects} => {schedule=severe_slip}`: Support = `0.2227`, Confidence = `1.0000`, Lift = **`4.4909`** (`110` projects)
- `{changes=high_changes, method=Waterfall} => {schedule=severe_slip}`: Support = `0.1478`, Confidence = `0.9865`, Lift = **`4.4302`** (`73` projects)
- `{changes=high_changes, method=Waterfall} => {budget=severe_cost_overrun}`: Support = `0.1478`, Confidence = `0.9865`, Lift = **`4.2748`** (`73` projects)
