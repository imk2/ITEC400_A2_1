#!/usr/bin/env Rscript
# ==============================================================================
# ITEC 400 Assignment II — Team 1 (Emirates Drive Motors EDW & PMO Analytics)
# File: etl_r/03_export_olap_outputs.R
# Purpose: Export CSV result tables for all 5 OLAP operations and the 3-layer
#          reconciliation query defined in sql/03_olap_cube.sql to outputs/.
# ==============================================================================

if (file.exists(".env")) {
  readRenviron(".env")
}

suppressPackageStartupMessages({
  library(DBI)
  library(RPostgres)
  library(readr)
})

out_dir <- "outputs"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

con <- dbConnect(
  RPostgres::Postgres(),
  host     = Sys.getenv("PGHOST",     unset = "localhost"),
  port     = as.integer(Sys.getenv("PGPORT", unset = "5432")),
  dbname   = Sys.getenv("PGDATABASE", unset = "emirates_drive_edw"),
  user     = Sys.getenv("PGUSER",     unset = "postgres"),
  password = Sys.getenv("PGPASSWORD", unset = ""),
  bigint   = "integer"
)
on.exit(if (DBI::dbIsValid(con)) DBI::dbDisconnect(con), add = TRUE)

queries <- list(
  olap_1_rollup = "
    SELECT
        CASE WHEN GROUPING(d.year) = 1 THEN 'GRAND_TOTAL' ELSE d.year::TEXT END        AS year_level,
        CASE WHEN GROUPING(d.quarter) = 1 THEN 'ALL_QUARTERS' ELSE 'Q' || d.quarter END AS quarter_level,
        CASE WHEN GROUPING(d.month) = 1 THEN 'ALL_MONTHS' ELSE LPAD(d.month::TEXT, 2, '0') END AS month_level,
        GROUPING(d.year, d.quarter, d.month)                                           AS grouping_mask,
        SUM(f.units_sold)                                                              AS units_sold,
        ROUND(SUM(f.net_revenue_aed), 2)                                               AS net_revenue_aed,
        ROUND(SUM(f.gross_profit_aed), 2)                                              AS gross_profit_aed,
        ROUND(100.0 * SUM(f.gross_profit_aed) / NULLIF(SUM(f.net_revenue_aed), 0), 2)  AS margin_pct
    FROM dw.fact_vehicle_sales f
    JOIN dw.dim_date d ON f.sale_date_sk = d.date_sk
    GROUP BY ROLLUP (d.year, d.quarter, d.month)
    ORDER BY GROUPING(d.year), d.year, GROUPING(d.quarter), d.quarter, GROUPING(d.month), d.month;
  ",
  olap_2_drilldown_2026 = "
    SELECT
        d.year                                                                         AS sale_year,
        dl.region                                                                      AS region,
        dl.city                                                                        AS city,
        dl.branch_name                                                                 AS branch_name,
        SUM(f.units_sold)                                                              AS units_sold,
        ROUND(SUM(f.net_revenue_aed), 2)                                               AS net_revenue_aed,
        ROUND(SUM(f.discount_aed), 2)                                                  AS discount_aed,
        ROUND(SUM(f.gross_profit_aed), 2)                                              AS gross_profit_aed,
        ROUND(100.0 * SUM(f.gross_profit_aed) / NULLIF(SUM(f.net_revenue_aed), 0), 2)  AS margin_pct
    FROM dw.fact_vehicle_sales f
    JOIN dw.dim_date   d  ON f.sale_date_sk = d.date_sk
    JOIN dw.dim_dealer dl ON f.dealer_sk    = dl.dealer_sk
    WHERE d.year = 2026
    GROUP BY d.year, dl.region, dl.city, dl.branch_name
    ORDER BY net_revenue_aed DESC;
  ",
  olap_3_slice_dubai = "
    SELECT
        dl.region                                                                      AS sliced_region,
        v.category                                                                     AS vehicle_category,
        SUM(f.units_sold)                                                              AS units_sold,
        ROUND(SUM(f.net_revenue_aed), 2)                                               AS net_revenue_aed,
        ROUND(SUM(f.gross_profit_aed), 2)                                              AS gross_profit_aed,
        ROUND(AVG(f.net_revenue_aed), 2)                                               AS avg_selling_price_aed,
        ROUND(100.0 * SUM(f.gross_profit_aed) / NULLIF(SUM(f.net_revenue_aed), 0), 2)  AS margin_pct
    FROM dw.fact_vehicle_sales f
    JOIN dw.dim_dealer  dl ON f.dealer_sk  = dl.dealer_sk
    JOIN dw.dim_vehicle v  ON f.vehicle_sk = v.vehicle_sk
    WHERE dl.region = 'Dubai'
    GROUP BY dl.region, v.category
    ORDER BY net_revenue_aed DESC;
  ",
  olap_4_dice_hybrid = "
    SELECT
        d.year                                                                         AS sale_year,
        dl.region                                                                      AS region,
        v.category                                                                     AS vehicle_category,
        v.fuel_type                                                                    AS fuel_type,
        SUM(f.units_sold)                                                              AS units_sold,
        ROUND(SUM(f.net_revenue_aed), 2)                                               AS net_revenue_aed,
        ROUND(SUM(f.gross_profit_aed), 2)                                              AS gross_profit_aed,
        ROUND(100.0 * SUM(f.gross_profit_aed) / NULLIF(SUM(f.net_revenue_aed), 0), 2)  AS margin_pct
    FROM dw.fact_vehicle_sales f
    JOIN dw.dim_date    d  ON f.sale_date_sk = d.date_sk
    JOIN dw.dim_dealer  dl ON f.dealer_sk    = dl.dealer_sk
    JOIN dw.dim_vehicle v  ON f.vehicle_sk   = v.vehicle_sk
    WHERE d.year IN (2025, 2026)
      AND dl.region IN ('Dubai', 'Abu Dhabi')
      AND v.fuel_type = 'Hybrid'
    GROUP BY d.year, dl.region, v.category, v.fuel_type
    ORDER BY d.year, dl.region, net_revenue_aed DESC;
  ",
  olap_5a_pivot_crosstab = "
    SELECT
        region,
        COALESCE(petrol_aed,   0.00) AS petrol_revenue_aed,
        COALESCE(hybrid_aed,   0.00) AS hybrid_revenue_aed,
        COALESCE(electric_aed, 0.00) AS electric_revenue_aed,
        COALESCE(diesel_aed,   0.00) AS diesel_revenue_aed,
        COALESCE(unknown_aed,  0.00) AS unknown_revenue_aed
    FROM crosstab(
        $$
        SELECT
            dl.region::TEXT,
            v.fuel_type::TEXT,
            ROUND(SUM(f.net_revenue_aed), 2)
        FROM dw.fact_vehicle_sales f
        JOIN dw.dim_dealer  dl ON f.dealer_sk  = dl.dealer_sk
        JOIN dw.dim_vehicle v  ON f.vehicle_sk = v.vehicle_sk
        GROUP BY dl.region, v.fuel_type
        ORDER BY 1, 2
        $$,
        $$
        VALUES ('Petrol'::TEXT), ('Hybrid'::TEXT), ('Electric'::TEXT), ('Diesel'::TEXT), ('Unknown'::TEXT)
        $$
    ) AS ct (
        region       TEXT,
        petrol_aed   NUMERIC(14,2),
        hybrid_aed   NUMERIC(14,2),
        electric_aed NUMERIC(14,2),
        diesel_aed   NUMERIC(14,2),
        unknown_aed  NUMERIC(14,2)
    )
    ORDER BY (COALESCE(petrol_aed,0) + COALESCE(hybrid_aed,0) + COALESCE(electric_aed,0) + COALESCE(diesel_aed,0) + COALESCE(unknown_aed,0)) DESC;
  ",
  olap_5b_pivot_filter = "
    SELECT
        dl.region                                                                           AS region,
        ROUND(COALESCE(SUM(f.net_revenue_aed) FILTER (WHERE v.fuel_type = 'Petrol'),   0), 2) AS petrol_revenue_aed,
        ROUND(COALESCE(SUM(f.net_revenue_aed) FILTER (WHERE v.fuel_type = 'Hybrid'),   0), 2) AS hybrid_revenue_aed,
        ROUND(COALESCE(SUM(f.net_revenue_aed) FILTER (WHERE v.fuel_type = 'Electric'), 0), 2) AS electric_revenue_aed,
        ROUND(COALESCE(SUM(f.net_revenue_aed) FILTER (WHERE v.fuel_type = 'Diesel'),   0), 2) AS diesel_revenue_aed,
        ROUND(COALESCE(SUM(f.net_revenue_aed) FILTER (WHERE v.fuel_type = 'Unknown'),  0), 2) AS unknown_revenue_aed,
        ROUND(SUM(f.net_revenue_aed), 2)                                                    AS total_net_revenue_aed
    FROM dw.fact_vehicle_sales f
    JOIN dw.dim_dealer  dl ON f.dealer_sk  = dl.dealer_sk
    JOIN dw.dim_vehicle v  ON f.vehicle_sk = v.vehicle_sk
    GROUP BY dl.region
    ORDER BY total_net_revenue_aed DESC;
  ",
  olap_6_reconciliation = "
    SELECT
        '1_staging.stg_sales_clean' AS layer_name,
        COUNT(*)::BIGINT            AS row_count,
        ROUND(SUM(net_revenue_aed), 2) AS total_net_revenue_aed,
        ROUND(SUM(gross_profit_aed), 2) AS total_gross_profit_aed
    FROM staging.stg_sales_clean
    UNION ALL
    SELECT
        '2_dw.fact_vehicle_sales'   AS layer_name,
        COUNT(*)::BIGINT            AS row_count,
        ROUND(SUM(net_revenue_aed), 2) AS total_net_revenue_aed,
        ROUND(SUM(gross_profit_aed), 2) AS total_gross_profit_aed
    FROM dw.fact_vehicle_sales
    UNION ALL
    SELECT
        '3_dw.mv_sales_cube (Grand Total: grouping_id=7)' AS layer_name,
        invoice_lines::BIGINT       AS row_count,
        total_net_revenue_aed       AS total_net_revenue_aed,
        total_gross_profit_aed      AS total_gross_profit_aed
    FROM dw.mv_sales_cube
    WHERE grp_year = 1 AND grp_region = 1 AND grp_category = 1
    ORDER BY layer_name;
  "
)

for (nm in names(queries)) {
  res <- dbGetQuery(con, queries[[nm]])
  csv_file <- file.path(out_dir, paste0(nm, ".csv"))
  write_csv(res, csv_file, na = "")
  cat(sprintf("  [03_export_olap_outputs.R] Wrote %s (%d rows)\n", csv_file, nrow(res)))
}
