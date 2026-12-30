# Emirates Drive Motors — Power BI Desktop Build Guide (Windows 11)

**Course:** ITEC 400 — Data Warehousing and Mining (Assignment II, Team 1)  
**BI Lead:** Shamil Basheer (AUD31033)  
**Target File:** `powerbi/Emirates_Drive_EDW_Dashboard.pbix`  

> **Why this guide exists:** Power BI Desktop `.pbix` files are proprietary Windows GUI binaries that cannot be compiled headlessly on Linux. Follow these exact steps on a Windows 11 machine to build `Emirates_Drive_EDW_Dashboard.pbix` against either live **PostgreSQL 19.0** (`emirates_drive_edw`) or the offline fallback CSVs exported to `data/clean/`.

---

## Step 1: Connect Power BI Desktop to PostgreSQL 19.0 (Import Mode)

1. Open **Power BI Desktop** (Windows 11) and click **Home -> Get Data -> More... -> Database -> PostgreSQL database -> Connect**.
2. Enter the connection parameters:
   - **Server:** `localhost:5432` (or the Ubuntu host IP if connecting over LAN)
   - **Database:** `emirates_drive_edw`
   - **Data Connectivity mode:** Select **Import** (recommended for fast in-memory VertiPaq cube slicing).
3. Click **OK**. If prompted with *"Unable to connect — We encountered an error while trying to connect (Details: The remote certificate is invalid / encryption not supported)"*:
   - Go to **File -> Options and settings -> Data source settings**.
   - Select `localhost:5432;emirates_drive_edw` -> click **Edit Permissions...**.
   - **Uncheck** *"Encrypt connections"* (local PostgreSQL 19.0 development instances typically run with SSL disabled).
   - Under **Credentials**, click **Edit... -> Database**, enter User name `postgres` and your local `PGPASSWORD`, and click **Save**.
4. In the **Navigator** window, expand the `dw` schema and check all **8 Fact Constellation tables**:
   - `dw.dim_date`
   - `dw.dim_dealer`
   - `dw.dim_vehicle`
   - `dw.dim_customer`
   - `dw.dim_channel`
   - `dw.dim_project`
   - `dw.fact_vehicle_sales`
   - `dw.fact_it_projects`
5. Click **Transform Data** (Power Query Editor) to verify data types (`date_sk` = Whole Number, `full_date` = Date, `*_aed` = Fixed Decimal Number), then click **Close & Apply**.

> **Offline CSV Fallback Option:** If PostgreSQL is not running on the Windows machine, choose **Get Data -> Text/CSV** and import the 8 pre-cleaned files from `data/clean/` (`dim_date.csv`, `dim_dealer.csv`, `dim_vehicle.csv`, `dim_customer.csv`, `dim_channel.csv`, `dim_project.csv`, `fact_vehicle_sales.csv`, `fact_it_projects.csv`). They are byte-for-byte identical to the `dw` tables.

---

## Step 2: Configure Fact Constellation Relationships (Model View)

Switch to **Model View** (left sidebar), remove any incorrect auto-detected relationships on names/strings, and verify the following **1-to-Many (`1:*`) single-direction (`Dimension -> Fact`)** star relationships:

### Sales Star (`fact_vehicle_sales`)
| Dimension Table (1 Side) | Primary Key | Fact Table (* Side) | Foreign Key | Active? | Cross-Filter |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `dw.dim_date` | `date_sk` | `dw.fact_vehicle_sales` | `sale_date_sk` | **Yes** | Single |
| `dw.dim_dealer` | `dealer_sk` | `dw.fact_vehicle_sales` | `dealer_sk` | **Yes** | Single |
| `dw.dim_vehicle` | `vehicle_sk` | `dw.fact_vehicle_sales` | `vehicle_sk` | **Yes** | Single |
| `dw.dim_customer` | `customer_sk` | `dw.fact_vehicle_sales` | `customer_sk` | **Yes** | Single |
| `dw.dim_channel` | `channel_sk` | `dw.fact_vehicle_sales` | `channel_sk` | **Yes** | Single |

### PMO IT Projects Star (`fact_it_projects`)
| Dimension Table (1 Side) | Primary Key | Fact Table (* Side) | Foreign Key | Active? | Cross-Filter |
| :--- | :--- | :--- | :--- | :---: | :--- |
| `dw.dim_date` | `date_sk` | `dw.fact_it_projects` | `start_date_sk` | **Yes** | Single |
| `dw.dim_date` | `date_sk` | `dw.fact_it_projects` | `end_date_sk` | *No (Role-Playing)* | Single |
| `dw.dim_dealer` | `dealer_sk` | `dw.fact_it_projects` | `dealer_sk` | **Yes** | Single |
| `dw.dim_project` | `project_sk` | `dw.fact_it_projects` | `project_sk` | **Yes** (`1:1` or `1:*`) | Single |

*Tip:* Right-click `dw.dim_date` -> **Mark as date table** -> select `full_date` (filter out the `-1` Unknown row in visuals or keep it for active IT project tracking). Hide surrogate key columns (`*_sk`) in Report View so business users slice using clean attributes.

---

## Step 3: Create Concept Hierarchies

1. **Calendar Hierarchy (`dw.dim_date`):**
   - Right-click `year` -> **Create hierarchy** -> rename to `Calendar Hierarchy`.
   - Drag `quarter`, `month_name` (sorted by `month`), and `full_date` into `Calendar Hierarchy` in top-down order:
     `year -> quarter -> month_name -> full_date`.
2. **Geography / Dealer Hierarchy (`dw.dim_dealer`):**
   - Right-click `country` -> **Create hierarchy** -> rename to `Dealer Geography Hierarchy`.
   - Add `region`, `city`, and `branch_name` in order:
     `country -> region -> city -> branch_name`.
3. **Vehicle Product Hierarchy (`dw.dim_vehicle`):**
   - Create `Vehicle Hierarchy`: `category -> make -> model -> trim`.

---

## Step 4: Add Core DAX Measures

Create a dedicated `_Measures` table (**Home -> Enter Data** -> name `_Measures` -> Load) and add these 6 DAX measures:

```dax
Total Net Revenue (AED) =
SUM ( 'dw fact_vehicle_sales'[net_revenue_aed] )

Total Gross Profit (AED) =
SUM ( 'dw fact_vehicle_sales'[gross_profit_aed] )

Gross Margin % =
DIVIDE ( [Total Gross Profit (AED)], [Total Net Revenue (AED)], 0 )

Discount % =
DIVIDE (
    SUM ( 'dw fact_vehicle_sales'[discount_aed] ),
    SUMX (
        'dw fact_vehicle_sales',
        'dw fact_vehicle_sales'[list_price_aed] * 'dw fact_vehicle_sales'[units_sold]
    ),
    0
)

Total Units Sold =
SUM ( 'dw fact_vehicle_sales'[units_sold] )

Avg Schedule Slip (Days) =
CALCULATE (
    AVERAGE ( 'dw fact_it_projects'[schedule_slip_days] ),
    NOT ISBLANK ( 'dw fact_it_projects'[schedule_slip_days] ),
    'dw fact_it_projects'[end_date_sk] <> -1
)
```

Format `Total Net Revenue (AED)` and `Total Gross Profit (AED)` as Currency (`AED #,##0`), `Gross Margin %` and `Discount %` as Percentage (`0.00%`), and `Avg Schedule Slip (Days)` as Decimal (`0.0`).

---

## Step 5: Build the 4 Interactive Visuals Demonstrating All 5 OLAP Operations

Place 4 KPI Cards across the top banner (`Total Net Revenue (AED)`, `Total Gross Profit (AED)`, `Discount %`, `Avg Schedule Slip (Days)`), add page-level Slicers for `dim_date[year]`, `dim_dealer[region]`, and `dim_vehicle[fuel_type]`, and build these 4 core visuals:

1. **Visual 1 — Roll-Up & Temporal Trend (Clustered Column + Line Combo Chart):**
   - **X-Axis:** `dim_date[Calendar Hierarchy]` (`year -> quarter -> month_name`).
   - **Column Y-Axis:** `[Total Net Revenue (AED)]`.
   - **Line Y-Axis:** `[Gross Margin %]`.
   - **Demonstrating Roll-Up:** Click the **Drill Up (`↑`)** arrow in the visual header to collapse monthly totals into quarterly and annual AED revenue totals (matching SQL Query 1 `GROUP BY ROLLUP`).

2. **Visual 2 — Drill-Down by UAE Branch Network (Horizontal Clustered Bar Chart):**
   - **Y-Axis:** `dim_dealer[Dealer Geography Hierarchy]` (`region -> city -> branch_name`).
   - **X-Axis:** `[Total Net Revenue (AED)]` and `[Total Gross Profit (AED)]`.
   - **Visual Filter:** Set `dim_date[year] = 2026`.
   - **Demonstrating Drill-Down:** Enable **Click to turn on Drill Down (`↓`)** and click `Dubai` or `Abu Dhabi` to expand down from Emirate Region -> City (`Abu Dhabi` vs `Al Ain`) -> Individual Showroom (`Sheikh Zayed Road Flagship`, `Deira City Showroom`, etc., matching SQL Query 2).

3. **Visual 3 — Slice & Dice Interactive Analysis (Treemap / Stacked Bar + Slicer Panel):**
   - **Category:** `dim_vehicle[category]`, **Details:** `dim_vehicle[fuel_type]`, **Values:** `[Total Net Revenue (AED)]`, **Tooltips:** `[Total Units Sold]`, `[Discount %]`.
   - **Demonstrating Slice:** Select **only** `Region = Dubai` on the Region slicer (all Years & Fuel Types unfiltered) to inspect Dubai revenue by vehicle category (matching SQL Query 3).
   - **Demonstrating Dice:** Multi-select `Year IN {2025, 2026}`, `Region IN {Dubai, Abu Dhabi}`, and `Fuel Type = Hybrid` on the three slicers simultaneously to isolate the 3-dimensional Hybrid sub-cube (matching SQL Query 4).

4. **Visual 4 — Pivot Cross-Tabulation (Matrix Visual):**
   - **Rows:** `dim_dealer[region]` (expandable to `branch_name`).
   - **Columns:** `dim_vehicle[fuel_type]` (`Petrol`, `Hybrid`, `Electric`, `Diesel`).
   - **Values:** `[Total Net Revenue (AED)]`.
   - **Demonstrating Pivot:** Enable row and column subtotals to display the 2D `Region x Fuel Type` revenue matrix (matching SQL Query 5 `crosstab()` and `SUM(...) FILTER (WHERE ...)`), and optionally swap Rows/Columns to rotate orientation.

---

## Step 6: Save & Capture Screenshots for Report Section 5 (Q3)

1. Save the workbook to `powerbi/Emirates_Drive_EDW_Dashboard.pbix`.
2. Export high-resolution screenshots to `screenshots/` for the report placeholders:
   - `screenshots/pbi_model_constellation.png` (Model View showing the Fact Constellation relationships)
   - `screenshots/pbi_olap_rollup_drilldown.png` (Visuals 1 & 2 demonstrating Roll-Up and 2026 Branch Drill-Down)
   - `screenshots/pbi_olap_slice_dice_pivot.png` (Visuals 3 & 4 demonstrating Dubai Slice, Hybrid Dice, and Fuel-Type Pivot Matrix)
