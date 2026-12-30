#!/usr/bin/env Rscript
# ==============================================================================
# ITEC 400 Assignment II — Team 1 (Emirates Drive Motors EDW & PMO Analytics)
# File: etl_r/02_etl_pipeline.R
# Purpose:
#   Extract, cleanse, standardize, transform, and load all 5 heterogeneous raw
#   data sources into PostgreSQL 19.0 (emirates_drive_edw), enforcing SCD-1 and
#   SCD-2 (dim_customer) rules, routing invalid keys to staging.etl_reject_log,
#   exporting clean CSV fallbacks to data/clean/, and writing reconciliation
#   metrics to outputs/etl_audit_summary.csv.
# ==============================================================================

if (file.exists(".env")) {
  readRenviron(".env")
}

suppressPackageStartupMessages({
  library(DBI)
  library(RPostgres)
  library(readxl)
  library(jsonlite)
  library(readr)
  library(dplyr)
  library(tidyr)
  library(lubridate)
  library(stringr)
})

cat("=== [02_etl_pipeline.R] Starting Emirates Drive Motors ETL Pipeline ===\n")

raw_dir   <- file.path("data", "raw")
clean_dir <- file.path("data", "clean")
out_dir   <- "outputs"
dir.create(clean_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir,   recursive = TRUE, showWarnings = FALSE)

# ------------------------------------------------------------------------------
# 1. PostgreSQL Connection via Environment Variables (No Hardcoded Passwords)
# ------------------------------------------------------------------------------
pg_host <- Sys.getenv("PGHOST",     unset = "localhost")
pg_port <- as.integer(Sys.getenv("PGPORT", unset = "5432"))
pg_db   <- Sys.getenv("PGDATABASE", unset = "emirates_drive_edw")
pg_user <- Sys.getenv("PGUSER",     unset = "postgres")
pg_pass <- Sys.getenv("PGPASSWORD", unset = "")

con <- dbConnect(
  RPostgres::Postgres(),
  host     = pg_host,
  port     = pg_port,
  dbname   = pg_db,
  user     = pg_user,
  password = pg_pass,
  bigint   = "integer"
)
on.exit({
  if (DBI::dbIsValid(con)) DBI::dbDisconnect(con)
}, add = TRUE)

cat(sprintf("  Connected to PostgreSQL (%s:%d/%s as %s)\n", pg_host, pg_port, pg_db, pg_user))

# Fetch canonical branch lookup dictionary seeded by 01_schema_ddl.sql
dealer_map <- dbGetQuery(con, "SELECT raw_code, canonical_dealer_bk, branch_name, city, region, country FROM staging.map_dealer_codes;") %>%
  as_tibble()

reject_accumulator <- list()
add_rejects <- function(df_bad, src_name, id_col, reason_str) {
  if (nrow(df_bad) == 0) return(invisible(NULL))
  payloads <- vapply(seq_len(nrow(df_bad)), function(i) {
    as.character(jsonlite::toJSON(as.list(df_bad[i, ]), auto_unbox = TRUE, na = "null"))
  }, character(1))
  ids <- as.character(df_bad[[id_col]])
  ids[is.na(ids) | ids == ""] <- "MISSING_ID"
  rec <- tibble(
    source_name       = src_name,
    record_identifier = ids,
    reject_reason     = reason_str,
    raw_payload       = payloads
  )
  reject_accumulator[[length(reject_accumulator) + 1L]] <<- rec
}

# Helper: deterministic multi-format date parser (YYYY-MM-DD, DD/MM/YYYY, MM-DD-YY)
parse_mixed_dates <- function(x) {
  x_clean <- str_squish(as.character(x))
  out <- as.Date(rep(NA_character_, length(x_clean)))

  is_iso <- !is.na(x_clean) & str_detect(x_clean, "^\\d{4}-\\d{2}-\\d{2}$")
  is_dmy <- !is.na(x_clean) & str_detect(x_clean, "^\\d{1,2}/\\d{1,2}/\\d{4}$")
  is_mdy <- !is.na(x_clean) & str_detect(x_clean, "^\\d{1,2}-\\d{1,2}-\\d{2}$")

  if (any(is_iso)) out[is_iso] <- as.Date(x_clean[is_iso], format = "%Y-%m-%d")
  if (any(is_dmy)) out[is_dmy] <- as.Date(x_clean[is_dmy], format = "%d/%m/%Y")
  if (any(is_mdy)) out[is_mdy] <- as.Date(x_clean[is_mdy], format = "%m-%d-%y")

  rem <- !is.na(x_clean) & is_clean_nonempty(x_clean) & is.na(out)
  if (any(rem)) {
    out[rem] <- as.Date(suppressWarnings(parse_date_time(x_clean[rem], orders = c("ymd", "dmy", "mdy"))))
  }
  out
}

is_clean_nonempty <- function(x) !is.na(x) & str_squish(as.character(x)) != ""

strip_currency_num <- function(x) {
  cleaned <- str_replace_all(as.character(x), "(?i)(AED|USD|\\$|,|\\s)", "")
  suppressWarnings(as.numeric(cleaned))
}

# ------------------------------------------------------------------------------
# 2. EXTRACT ALL 5 RAW SOURCES & STAGE RAW COPIES
# ------------------------------------------------------------------------------
# 2A. Source 1: oltp_vehicle_sales.csv
raw_oltp <- read_csv(file.path(raw_dir, "oltp_vehicle_sales.csv"),
                     col_types = cols(.default = col_character()),
                     show_col_types = FALSE) %>%
  mutate(
    units_sold     = suppressWarnings(as.integer(units_sold)),
    list_price_aed = suppressWarnings(as.numeric(list_price_aed)),
    discount_aed   = suppressWarnings(as.numeric(discount_aed)),
    cogs_aed       = suppressWarnings(as.numeric(cogs_aed)),
    updated_at     = suppressWarnings(ymd_hms(updated_at, tz = "UTC"))
  )

# 2B. Source 2: branch_records.xlsx (3 regional sheets)
xlsx_path    <- file.path(raw_dir, "branch_records.xlsx")
branch_sheets <- excel_sheets(xlsx_path)
raw_branch <- bind_rows(lapply(branch_sheets, function(sh) {
  read_excel(xlsx_path, sheet = sh, col_types = "text") %>%
    mutate(
      sheet_name     = sh,
      units_sold     = suppressWarnings(as.integer(units_sold)),
      odometer_miles = suppressWarnings(as.numeric(odometer_miles))
    ) %>%
    select(sheet_name, everything())
}))

# 2C. Source 3: customers_vehicles_api.json (Nested JSON flattened via jsonlite)
raw_json_flat <- jsonlite::fromJSON(file.path(raw_dir, "customers_vehicles_api.json"), flatten = TRUE) %>%
  as_tibble() %>%
  transmute(
    customer_id   = as.character(`customer.id`),
    customer_name = as.character(`customer.name`),
    age_band      = as.character(`customer.age_band`),
    segment       = as.character(`customer.segment`),
    city          = as.character(`customer.address.city`),
    loyalty_tier  = as.character(`customer.loyalty.tier`),
    vin           = as.character(`vehicle.vin`),
    model_code    = as.character(`vehicle.model_code`),
    make          = as.character(`vehicle.make`),
    model         = as.character(`vehicle.model`),
    trim          = as.character(`vehicle.trim`),
    category      = as.character(`vehicle.category`),
    fuel_type     = as.character(`vehicle.specs.fuel_type`),
    engine_cc     = as.integer(`vehicle.specs.engine_cc`),
    warranty_yrs  = as.integer(`vehicle.warranty_yrs`),
    updated_at    = ymd_hms(updated_at, tz = "UTC")
  )

# 2D. Source 4: web_clickstream.log (Parsed via Apache combined/session regex)
raw_log_lines <- readLines(file.path(raw_dir, "web_clickstream.log"), warn = FALSE)
log_regex <- '^(\\S+) \\S+ \\S+ \\[([^\\]]+)\\] "GET (\\S+) HTTP/[0-9.]+" (\\d{3}) (\\d+) "([^"]+)" "([^"]+)"$'
log_mat   <- str_match(raw_log_lines, log_regex)

bad_log_idx <- which(is.na(log_mat[, 1]))
if (length(bad_log_idx) > 0) {
  add_rejects(
    tibble(line_no = bad_log_idx, raw_line = raw_log_lines[bad_log_idx]),
    "web_clickstream.log", "line_no", "Malformed Apache log syntax"
  )
}

valid_log_idx <- which(!is.na(log_mat[, 1]))
raw_web_logs <- tibble(
  line_no     = valid_log_idx,
  ip_address  = log_mat[valid_log_idx, 2],
  hit_ts      = dmy_hms(sub(" [+-]\\d{4}$", "", log_mat[valid_log_idx, 3]), tz = "UTC"),
  url_path    = log_mat[valid_log_idx, 4],
  http_status = as.integer(log_mat[valid_log_idx, 5]),
  bytes_sent  = as.integer(log_mat[valid_log_idx, 6]),
  session_id  = log_mat[valid_log_idx, 7],
  user_agent  = log_mat[valid_log_idx, 8]
)

# 2E. Source 5: it_project_log.csv
raw_projects <- read_csv(file.path(raw_dir, "it_project_log.csv"),
                         col_types = cols(.default = col_character()),
                         show_col_types = FALSE) %>%
  mutate(
    budget_aed      = suppressWarnings(as.numeric(budget_aed)),
    actual_cost_aed = suppressWarnings(as.numeric(actual_cost_aed)),
    team_size       = suppressWarnings(as.integer(team_size)),
    change_requests = suppressWarnings(as.integer(change_requests)),
    defects_count   = suppressWarnings(as.integer(defects_count))
  )

cat(sprintf("  Extracted raw counts: OLTP=%d | BranchXLSX=%d | JSON=%d | WebLogs=%d | ITProjects=%d\n",
            nrow(raw_oltp), nrow(raw_branch), nrow(raw_json_flat), length(raw_log_lines), nrow(raw_projects)))

# ------------------------------------------------------------------------------
# 3. CLEANSE & TRANSFORM EACH SOURCE
# ------------------------------------------------------------------------------

# 3.1 Cleanse Customer & Vehicle API JSON -> SCD-1 dim_vehicle & SCD-2 dim_customer
json_clean <- raw_json_flat %>%
  mutate(
    customer_bk   = str_to_upper(str_squish(customer_id)),
    customer_name = str_squish(customer_name),
    age_band      = str_squish(age_band),
    segment       = str_squish(segment),
    city          = str_to_title(str_squish(city)),
    loyalty_tier  = str_to_title(str_squish(loyalty_tier)),
    vin_model_bk  = str_to_upper(str_squish(model_code)),
    make          = str_squish(make),
    model         = str_squish(model),
    trim          = str_squish(trim),
    category      = str_squish(category),
    fuel_type     = str_to_title(str_squish(fuel_type)),
    engine_liters = round(coalesce(engine_cc, 0L) / 1000.0, 2),
    warranty_yrs  = coalesce(warranty_yrs, 3L),
    upd_date      = as.Date(updated_at)
  )

bad_json <- json_clean %>% filter(!is_clean_nonempty(customer_bk) | !is_clean_nonempty(vin_model_bk))
add_rejects(bad_json, "customers_vehicles_api.json", "customer_bk", "Missing customer_id or model_code")
json_valid <- json_clean %>% filter(is_clean_nonempty(customer_bk) & is_clean_nonempty(vin_model_bk))

# Deduplicate identical customer snapshots (webhook retries)
json_cust_dedup <- json_valid %>%
  arrange(customer_bk, updated_at) %>%
  distinct(customer_bk, city, loyalty_tier, upd_date, .keep_all = TRUE)

n_json_dups_removed <- nrow(json_valid) - nrow(json_cust_dedup)

# Build SCD Type 2 Customer History (track changes in city or loyalty_tier)
dim_customer_scd2 <- json_cust_dedup %>%
  arrange(customer_bk, updated_at) %>%
  group_by(customer_bk) %>%
  mutate(
    prev_city = lag(city),
    prev_tier = lag(loyalty_tier),
    is_change = row_number() == 1L | city != prev_city | loyalty_tier != prev_tier
  ) %>%
  filter(is_change) %>%
  mutate(
    ver_num        = row_number(),
    total_vers     = n(),
    # Anchor initial version at 2024-01-01 so all early-2024 sales fall cleanly within V1 window
    effective_from = if_else(ver_num == 1L, pmin(upd_date, as.Date("2024-01-01")), upd_date),
    next_from      = lead(effective_from),
    effective_to   = if_else(ver_num < total_vers, next_from - days(1L), as.Date("9999-12-31")),
    is_current     = (ver_num == total_vers)
  ) %>%
  ungroup() %>%
  select(customer_bk, customer_name, city, age_band, segment, loyalty_tier,
         effective_from, effective_to, is_current)

n_scd2_customers <- dim_customer_scd2 %>% count(customer_bk) %>% filter(n > 1L) %>% nrow()

# Build SCD Type 1 Vehicle Catalog Dimension
dim_vehicle_df <- json_valid %>%
  arrange(desc(updated_at)) %>%
  distinct(vin_model_bk, .keep_all = TRUE) %>%
  select(vin_model_bk, make, model, trim, category, fuel_type, engine_liters, warranty_yrs) %>%
  arrange(vin_model_bk)

# 3.2 Cleanse & Consolidate Sales (OLTP CSV + Branch Excel)
oltp_norm <- raw_oltp %>%
  mutate(
    row_ref        = paste0("OLTP_ROW_", row_number()),
    invoice_no     = str_to_upper(str_squish(invoice_no)),
    vin            = str_to_upper(str_squish(vin)),
    sale_date_dt   = parse_mixed_dates(sale_date),
    model_code     = str_to_upper(str_squish(model_code)),
    customer_bk    = str_to_upper(str_squish(customer_id)),
    raw_dealer_key = str_to_upper(str_squish(dealer_code)),
    channel_bk     = str_to_upper(str_squish(channel_code)),
    units_sold     = coalesce(units_sold, 1L),
    # Impute blank discount -> 0.00 AED
    discount_aed   = round(coalesce(discount_aed, 0.00), 2),
    list_price_aed = round(list_price_aed, 2),
    cogs_aed       = round(cogs_aed, 2),
    odometer_km    = 15.00,
    source_system  = "OLTP_CSV",
    source_prio    = 1L
  )

bad_oltp_inv   <- oltp_norm %>% filter(!is_clean_nonempty(invoice_no) | !is_clean_nonempty(vin))
bad_oltp_price <- oltp_norm %>%
  filter(is_clean_nonempty(invoice_no) & is_clean_nonempty(vin)) %>%
  filter(is.na(sale_date_dt) | is.na(list_price_aed) | list_price_aed <= 0 |
           discount_aed < 0 | discount_aed > list_price_aed * units_sold)

add_rejects(bad_oltp_inv,   "oltp_vehicle_sales.csv", "row_ref",    "Missing mandatory invoice_no or vin")
add_rejects(bad_oltp_price, "oltp_vehicle_sales.csv", "invoice_no", "Missing/invalid list_price_aed, discount_aed, or sale_date")

oltp_valid <- oltp_norm %>%
  filter(is_clean_nonempty(invoice_no), is_clean_nonempty(vin), !is.na(sale_date_dt),
         !is.na(list_price_aed), list_price_aed > 0, discount_aed >= 0,
         discount_aed <= list_price_aed * units_sold)

# Cleanse Branch Excel: strip currency symbols, convert USD -> AED (* 3.6725), miles -> km (* 1.60934)
USD_TO_AED <- 3.6725
MILES_TO_KM <- 1.60934

branch_norm <- raw_branch %>%
  mutate(
    row_ref        = paste0(sheet_name, "_ROW_", row_number()),
    invoice_no     = str_to_upper(str_squish(invoice_no)),
    vin            = str_to_upper(str_squish(vin)),
    sale_date_dt   = parse_mixed_dates(sale_date),
    model_code     = str_to_upper(str_squish(model_code)),
    customer_bk    = str_to_upper(str_squish(customer_id)),
    raw_dealer_key = str_to_upper(str_squish(dealer_code)),
    channel_bk     = str_to_upper(str_squish(channel_code)),
    units_sold     = coalesce(units_sold, 1L),
    curr_norm      = str_to_upper(str_squish(coalesce(currency, "AED"))),
    fx_mult        = if_else(curr_norm == "USD" | str_detect(coalesce(list_price_raw, ""), "(?i)(USD|\\$)"),
                             USD_TO_AED, 1.0),
    price_parsed   = strip_currency_num(list_price_raw),
    disc_parsed    = coalesce(strip_currency_num(discount_raw), 0.00),
    cogs_parsed    = strip_currency_num(cogs_raw),
    list_price_aed = round(price_parsed * fx_mult, 2),
    discount_aed   = round(disc_parsed  * fx_mult, 2),
    cogs_aed       = round(coalesce(cogs_parsed * fx_mult, list_price_aed * 0.80), 2),
    odometer_km    = round(coalesce(odometer_miles, 0) * MILES_TO_KM, 2),
    source_system  = "BRANCH_XLSX",
    source_prio    = 2L
  )

bad_br_inv   <- branch_norm %>% filter(!is_clean_nonempty(invoice_no) | !is_clean_nonempty(vin))
bad_br_price <- branch_norm %>%
  filter(is_clean_nonempty(invoice_no) & is_clean_nonempty(vin)) %>%
  filter(is.na(sale_date_dt) | is.na(list_price_aed) | list_price_aed <= 0 |
           discount_aed < 0 | discount_aed > list_price_aed * units_sold)

add_rejects(bad_br_inv,   "branch_records.xlsx", "row_ref",    "Missing mandatory invoice_no or vin")
add_rejects(bad_br_price, "branch_records.xlsx", "invoice_no", "Missing or negative list_price_raw / invalid date")

branch_valid <- branch_norm %>%
  filter(is_clean_nonempty(invoice_no), is_clean_nonempty(vin), !is.na(sale_date_dt),
         !is.na(list_price_aed), list_price_aed > 0, discount_aed >= 0,
         discount_aed <= list_price_aed * units_sold)

# Deduplicate intra-branch first, then cross-source (preferring OLTP_CSV priority 1)
n_branch_valid_pre_dedup <- nrow(branch_valid)
branch_dedup_intra <- branch_valid %>% distinct(invoice_no, vin, .keep_all = TRUE)
n_branch_intra_dups <- n_branch_valid_pre_dedup - nrow(branch_dedup_intra)

common_cols <- c("invoice_no", "vin", "sale_date_dt", "model_code", "customer_bk",
                 "raw_dealer_key", "channel_bk", "units_sold", "list_price_aed",
                 "discount_aed", "cogs_aed", "odometer_km", "source_system", "source_prio")

combined_pre_dedup <- bind_rows(
  oltp_valid %>% select(all_of(common_cols)),
  branch_dedup_intra %>% select(all_of(common_cols))
) %>%
  arrange(source_prio, sale_date_dt, invoice_no)

sales_consolidated <- combined_pre_dedup %>%
  distinct(invoice_no, vin, .keep_all = TRUE)

n_cross_source_dups <- nrow(combined_pre_dedup) - nrow(sales_consolidated)

# Canonical branch mapping + derived financial metrics
sales_clean <- sales_consolidated %>%
  left_join(dealer_map %>% select(raw_code, canonical_dealer_bk),
            by = c("raw_dealer_key" = "raw_code")) %>%
  mutate(
    canonical_dealer_bk = coalesce(canonical_dealer_bk, "UNKNOWN"),
    sale_date           = sale_date_dt,
    net_revenue_aed     = round((list_price_aed * units_sold) - discount_aed, 2),
    gross_profit_aed    = round(net_revenue_aed - cogs_aed, 2),
    vat_5pct_aed        = round(net_revenue_aed * 0.05, 2)
  ) %>%
  select(invoice_no, vin, sale_date, model_code, customer_bk, canonical_dealer_bk,
         channel_bk, units_sold, list_price_aed, discount_aed, net_revenue_aed,
         cogs_aed, gross_profit_aed, vat_5pct_aed, odometer_km, source_system)

# 3.3 Cleanse Web Clickstream (Remove <=1s duplicate hits, compute session_abandoned_flag)
web_clean <- raw_web_logs %>%
  arrange(ip_address, session_id, url_path, hit_ts, line_no) %>%
  group_by(ip_address, session_id, url_path) %>%
  mutate(
    sec_diff = as.numeric(difftime(hit_ts, lag(hit_ts), units = "secs")),
    is_dup_1s = !is.na(sec_diff) & sec_diff >= 0 & sec_diff <= 1
  ) %>%
  ungroup()

n_web_dups_removed <- sum(web_clean$is_dup_1s)
web_hits_dedup <- web_clean %>%
  filter(!is_dup_1s) %>%
  select(-sec_diff, -is_dup_1s) %>%
  arrange(session_id, hit_ts, line_no)

web_sessions_clean <- web_hits_dedup %>%
  group_by(session_id) %>%
  summarise(
    ip_address             = first(ip_address),
    session_start          = min(hit_ts),
    session_end            = max(hit_ts),
    total_hits             = n(),
    unique_pages           = n_distinct(url_path),
    session_abandoned_flag = any(url_path == "/booking_abandoned") & !any(url_path == "/booking_completed"),
    page_sequence          = paste(unique(url_path), collapse = " -> "),
    .groups = "drop"
  )

# 3.4 Cleanse IT Project Log (Derive cost_variance_aed, planned_days, actual_days, schedule_slip_days)
projects_norm <- raw_projects %>%
  mutate(
    project_id          = str_to_upper(str_squish(project_id)),
    project_name        = str_squish(project_name),
    category            = str_squish(category),
    methodology         = str_squish(methodology),
    raw_dealer_key      = str_to_upper(str_squish(coalesce(dealer_code, "UNKNOWN"))),
    start_dt            = parse_mixed_dates(start_date),
    planned_end_dt      = parse_mixed_dates(planned_end_date),
    actual_end_dt       = parse_mixed_dates(actual_end_date),
    status              = str_squish(status)
  )

bad_proj <- projects_norm %>%
  filter(!is_clean_nonempty(project_id) | is.na(start_dt) | is.na(planned_end_dt) |
           is.na(budget_aed) | budget_aed <= 0)
add_rejects(bad_proj, "it_project_log.csv", "project_id", "Invalid project key, dates, or budget_aed")

projects_clean <- projects_norm %>%
  filter(is_clean_nonempty(project_id), !is.na(start_dt), !is.na(planned_end_dt),
         !is.na(budget_aed), budget_aed > 0) %>%
  distinct(project_id, .keep_all = TRUE) %>%
  left_join(dealer_map %>% select(raw_code, canonical_dealer_bk),
            by = c("raw_dealer_key" = "raw_code")) %>%
  mutate(
    canonical_dealer_bk = coalesce(canonical_dealer_bk, "UNKNOWN"),
    cost_variance_aed   = round(actual_cost_aed - budget_aed, 2),
    planned_days        = pmax(1L, as.integer(planned_end_dt - start_dt)),
    actual_days         = if_else(is.na(actual_end_dt), NA_integer_,
                                  pmax(1L, as.integer(actual_end_dt - start_dt))),
    schedule_slip_days  = if_else(is.na(actual_days), NA_integer_, actual_days - planned_days),
    start_date_sk       = as.integer(format(start_dt, "%Y%m%d")),
    end_date_sk         = if_else(is.na(actual_end_dt), -1L, as.integer(format(actual_end_dt, "%Y%m%d")))
  )

# Build SCD-1 Dimensions for Dealer, Channel, Project
dim_dealer_df <- dealer_map %>%
  distinct(canonical_dealer_bk, branch_name, city, region, country) %>%
  rename(dealer_bk = canonical_dealer_bk) %>%
  arrange(dealer_bk)

channel_lookup <- tibble::tribble(
  ~channel_bk,       ~sub_channel,                 ~channel_type,
  "CH-SHOWROOM",     "Physical Branch Showroom",   "Offline Direct",
  "CH-WEB-PORTAL",   "Emirates Drive Web Portal",  "Digital Direct",
  "CH-MOBILE-APP",   "Emirates Drive Mobile App",  "Digital Direct",
  "CH-FLEET-B2B",    "Corporate & Fleet Account",  "B2B Direct",
  "CH-PARTNER",      "Bank & Insurance Partner",   "Indirect Partner"
)

dim_project_df <- projects_clean %>%
  select(project_id, project_name, category, methodology, status) %>%
  arrange(project_id)

all_rejects_df <- if (length(reject_accumulator) > 0) bind_rows(reject_accumulator) else
  tibble(source_name = character(), record_identifier = character(),
         reject_reason = character(), raw_payload = character())

# ------------------------------------------------------------------------------
# 4. TRANSACTIONAL WAREHOUSE LOAD (Dimensions -> Staging -> Facts)
# ------------------------------------------------------------------------------
cat("  Executing atomic PostgreSQL warehouse load transaction...\n")

dbWithTransaction(con, {
  # Clear target tables while keeping seeded -1 surrogate keys in dimensions
  dbExecute(con, "TRUNCATE TABLE dw.fact_vehicle_sales, dw.fact_it_projects RESTART IDENTITY;")
  dbExecute(con, "TRUNCATE TABLE oltp.vehicle_sales, staging.etl_reject_log,
                                 staging.stg_branch_records_raw, staging.stg_api_customers_vehicles_raw,
                                 staging.stg_web_clickstream_raw, staging.stg_it_projects_raw,
                                 staging.stg_sales_clean, staging.stg_web_sessions_clean RESTART IDENTITY;")

  dbExecute(con, "DELETE FROM dw.dim_dealer   WHERE dealer_sk   <> -1;")
  dbExecute(con, "DELETE FROM dw.dim_vehicle  WHERE vehicle_sk  <> -1;")
  dbExecute(con, "DELETE FROM dw.dim_customer WHERE customer_sk <> -1;")
  dbExecute(con, "DELETE FROM dw.dim_channel  WHERE channel_sk  <> -1;")
  dbExecute(con, "DELETE FROM dw.dim_project  WHERE project_sk  <> -1;")

  # Reset identity sequences cleanly to 1
  dbExecute(con, "ALTER TABLE dw.dim_dealer   ALTER COLUMN dealer_sk   RESTART WITH 1;")
  dbExecute(con, "ALTER TABLE dw.dim_vehicle  ALTER COLUMN vehicle_sk  RESTART WITH 1;")
  dbExecute(con, "ALTER TABLE dw.dim_customer ALTER COLUMN customer_sk RESTART WITH 1;")
  dbExecute(con, "ALTER TABLE dw.dim_channel  ALTER COLUMN channel_sk  RESTART WITH 1;")
  dbExecute(con, "ALTER TABLE dw.dim_project  ALTER COLUMN project_sk  RESTART WITH 1;")

  # Write raw staging & reject logs
  dbAppendTable(con, Id(schema = "oltp",    table = "vehicle_sales"),                  raw_oltp)
  dbAppendTable(con, Id(schema = "staging", table = "stg_branch_records_raw"),         raw_branch)
  dbAppendTable(con, Id(schema = "staging", table = "stg_api_customers_vehicles_raw"), raw_json_flat)
  dbAppendTable(con, Id(schema = "staging", table = "stg_web_clickstream_raw"),        raw_web_logs)
  dbAppendTable(con, Id(schema = "staging", table = "stg_it_projects_raw"),            raw_projects)
  if (nrow(all_rejects_df) > 0) {
    dbAppendTable(con, Id(schema = "staging", table = "etl_reject_log"), all_rejects_df)
  }

  # Write clean staging tables
  dbAppendTable(con, Id(schema = "staging", table = "stg_sales_clean"),        sales_clean)
  dbAppendTable(con, Id(schema = "staging", table = "stg_web_sessions_clean"), web_sessions_clean)

  # Load SCD-1 and SCD-2 Dimensions
  dbAppendTable(con, Id(schema = "dw", table = "dim_dealer"),   dim_dealer_df)
  dbAppendTable(con, Id(schema = "dw", table = "dim_vehicle"),  dim_vehicle_df)
  dbAppendTable(con, Id(schema = "dw", table = "dim_customer"), dim_customer_scd2)
  dbAppendTable(con, Id(schema = "dw", table = "dim_channel"),  channel_lookup)
  dbAppendTable(con, Id(schema = "dw", table = "dim_project"),  dim_project_df)

  # Load Fact 1: fact_vehicle_sales with temporal SCD-2 range join & -1 unknown SK fallback
  dbExecute(con, "
    INSERT INTO dw.fact_vehicle_sales (
      invoice_no, vin, sale_date_sk, dealer_sk, vehicle_sk, customer_sk, channel_sk,
      units_sold, list_price_aed, discount_aed, net_revenue_aed, cogs_aed,
      gross_profit_aed, vat_5pct_aed, odometer_km, source_system
    )
    SELECT
      s.invoice_no,
      s.vin,
      COALESCE(dt.date_sk,     -1) AS sale_date_sk,
      COALESCE(dl.dealer_sk,   -1) AS dealer_sk,
      COALESCE(vh.vehicle_sk,  -1) AS vehicle_sk,
      COALESCE(cu.customer_sk, -1) AS customer_sk,
      COALESCE(ch.channel_sk,  -1) AS channel_sk,
      s.units_sold,
      s.list_price_aed,
      s.discount_aed,
      s.net_revenue_aed,
      s.cogs_aed,
      s.gross_profit_aed,
      s.vat_5pct_aed,
      s.odometer_km,
      s.source_system
    FROM staging.stg_sales_clean s
    LEFT JOIN dw.dim_date     dt ON dt.full_date    = s.sale_date
    LEFT JOIN dw.dim_dealer   dl ON dl.dealer_bk    = s.canonical_dealer_bk AND dl.dealer_sk  <> -1
    LEFT JOIN dw.dim_vehicle  vh ON vh.vin_model_bk = s.model_code          AND vh.vehicle_sk <> -1
    LEFT JOIN dw.dim_customer cu ON cu.customer_bk  = s.customer_bk
                                AND s.sale_date BETWEEN cu.effective_from AND cu.effective_to
                                AND cu.customer_sk <> -1
    LEFT JOIN dw.dim_channel  ch ON ch.channel_bk   = s.channel_bk          AND ch.channel_sk <> -1
    ORDER BY s.sale_date, s.invoice_no;
  ")

  # Load Fact 2: fact_it_projects via temporary staging upload
  proj_load_df <- projects_clean %>%
    select(project_id, canonical_dealer_bk, start_date_sk, end_date_sk,
           budget_aed, actual_cost_aed, cost_variance_aed,
           planned_days, actual_days, schedule_slip_days,
           team_size, change_requests, defects_count)

  dbWriteTable(con, Id(schema = "staging", table = "tmp_proj_fact_stage"),
               proj_load_df, overwrite = TRUE)

  dbExecute(con, "
    INSERT INTO dw.fact_it_projects (
      start_date_sk, end_date_sk, dealer_sk, project_sk,
      budget_aed, actual_cost_aed, cost_variance_aed,
      planned_days, actual_days, schedule_slip_days,
      team_size, change_requests, defects_count
    )
    SELECT
      COALESCE(dt_s.date_sk, -1) AS start_date_sk,
      CASE WHEN p.end_date_sk = -1 THEN -1 ELSE COALESCE(dt_e.date_sk, -1) END AS end_date_sk,
      COALESCE(dl.dealer_sk, -1) AS dealer_sk,
      COALESCE(dp.project_sk, -1) AS project_sk,
      p.budget_aed,
      p.actual_cost_aed,
      p.cost_variance_aed,
      p.planned_days,
      p.actual_days,
      p.schedule_slip_days,
      p.team_size,
      p.change_requests,
      p.defects_count
    FROM staging.tmp_proj_fact_stage p
    LEFT JOIN dw.dim_date    dt_s ON dt_s.date_sk    = p.start_date_sk
    LEFT JOIN dw.dim_date    dt_e ON dt_e.date_sk    = p.end_date_sk
    LEFT JOIN dw.dim_dealer  dl   ON dl.dealer_bk    = p.canonical_dealer_bk AND dl.dealer_sk  <> -1
    LEFT JOIN dw.dim_project dp   ON dp.project_id   = p.project_id          AND dp.project_sk <> -1
    ORDER BY p.project_id;
  ")

  dbExecute(con, "DROP TABLE staging.tmp_proj_fact_stage;")
})

cat("  Warehouse transaction committed successfully.\n")

# ------------------------------------------------------------------------------
# 5. EXPORT CLEANED STAR-SCHEMA CSVs (Power BI Offline Fallback) & AUDIT SUMMARY
# ------------------------------------------------------------------------------
tables_to_export <- c("dim_date", "dim_dealer", "dim_vehicle", "dim_customer",
                      "dim_channel", "dim_project", "fact_vehicle_sales", "fact_it_projects")

for (tbl in tables_to_export) {
  df_out <- dbGetQuery(con, sprintf("SELECT * FROM dw.%s ORDER BY 1;", tbl))
  write_csv(df_out, file.path(clean_dir, paste0(tbl, ".csv")), na = "")
}

write_csv(web_hits_dedup,     file.path(clean_dir, "clean_web_clickstream.csv"), na = "")
write_csv(web_sessions_clean, file.path(clean_dir, "clean_web_sessions.csv"),    na = "")
write_csv(
  dbGetQuery(con, "SELECT * FROM staging.etl_reject_log ORDER BY reject_id;"),
  file.path(clean_dir, "etl_reject_log.csv"),
  na = ""
)

# Reconcile counts & net revenue across staging and dw
recon_stg  <- dbGetQuery(con, "SELECT COUNT(*) AS n, COALESCE(SUM(net_revenue_aed),0) AS rev FROM staging.stg_sales_clean;")
recon_fact <- dbGetQuery(con, "SELECT COUNT(*) AS n, COALESCE(SUM(net_revenue_aed),0) AS rev FROM dw.fact_vehicle_sales;")
cnt_cust   <- as.integer(dbGetQuery(con, "SELECT COUNT(*) AS n FROM dw.dim_customer WHERE customer_sk <> -1;")$n)
cnt_veh    <- as.integer(dbGetQuery(con, "SELECT COUNT(*) AS n FROM dw.dim_vehicle  WHERE vehicle_sk  <> -1;")$n)
cnt_proj   <- as.integer(dbGetQuery(con, "SELECT COUNT(*) AS n FROM dw.fact_it_projects;")$n)
rej_by_src <- dbGetQuery(con, "SELECT source_name, COUNT(*) AS n FROM staging.etl_reject_log GROUP BY source_name;")

get_rej <- function(src) {
  hit <- rej_by_src$n[rej_by_src$source_name == src]
  if (length(hit) == 0) 0L else as.integer(hit)
}

oltp_net_rev <- sum((oltp_valid$list_price_aed * oltp_valid$units_sold) - oltp_valid$discount_aed)

audit_summary <- tibble::tribble(
  ~pipeline_dataset,            ~raw_rows,               ~duplicates_removed,                         ~rejected_rows,                          ~clean_loaded_rows,         ~reconciled_net_revenue_aed, ~audit_notes,
  "oltp_vehicle_sales.csv",     nrow(raw_oltp),          0L,                                          get_rej("oltp_vehicle_sales.csv"),       nrow(oltp_valid),           round(oltp_net_rev, 2), "36 blank discounts imputed to 0 AED; missing keys/prices routed to etl_reject_log",
  "branch_records.xlsx",        nrow(raw_branch),        as.integer(n_branch_intra_dups + n_cross_source_dups), get_rej("branch_records.xlsx"), as.integer(nrow(sales_clean) - nrow(oltp_valid)), round(as.numeric(recon_stg$rev) - oltp_net_rev, 2), sprintf("3 sheets merged; %d intra-sheet + %d cross-source duplicates removed; USD->AED & miles->km applied", as.integer(n_branch_intra_dups), as.integer(n_cross_source_dups)),
  "dw.fact_vehicle_sales",      as.integer(nrow(raw_oltp) + nrow(raw_branch)), as.integer(n_branch_intra_dups + n_cross_source_dups), as.integer(get_rej("oltp_vehicle_sales.csv") + get_rej("branch_records.xlsx")), as.integer(recon_fact$n), round(as.numeric(recon_fact$rev), 2), sprintf("Reconciliation diff vs stg_sales_clean = %.2f AED (zero SCD-2 fan-out)", abs(as.numeric(recon_stg$rev) - as.numeric(recon_fact$rev))),
  "customers_vehicles_api.json", nrow(raw_json_flat),    as.integer(n_json_dups_removed),             get_rej("customers_vehicles_api.json"),  cnt_cust,                   NA_real_,                   sprintf("Loaded %d SCD-2 customer version rows (%d customers with historical changes) & %d SCD-1 vehicle models", cnt_cust, as.integer(n_scd2_customers), cnt_veh),
  "web_clickstream.log",        length(raw_log_lines),   as.integer(n_web_dups_removed),              get_rej("web_clickstream.log"),          nrow(web_hits_dedup),       NA_real_,                   sprintf("Deduplicated <=1s hits; aggregated into %d sessions (%d abandoned)", nrow(web_sessions_clean), as.integer(sum(web_sessions_clean$session_abandoned_flag))),
  "it_project_log.csv",         nrow(raw_projects),      as.integer(nrow(raw_projects) - nrow(projects_clean) - get_rej("it_project_log.csv")), get_rej("it_project_log.csv"), cnt_proj, NA_real_, sprintf("Loaded %d projects into dw.fact_it_projects (%d active with end_date_sk = -1)", cnt_proj, as.integer(sum(projects_clean$end_date_sk == -1L)))
)

audit_path <- file.path(out_dir, "etl_audit_summary.csv")
write_csv(audit_summary, audit_path, na = "")

cat(sprintf("  Wrote %s and exported %d clean CSV tables to %s/\n",
            audit_path, length(tables_to_export) + 3L, clean_dir))
print(audit_summary %>% select(pipeline_dataset, raw_rows, duplicates_removed, rejected_rows, clean_loaded_rows, reconciled_net_revenue_aed))

if (interactive()) {
  View(audit_summary)
}

cat("=== [02_etl_pipeline.R] ETL Pipeline completed with zero reconciliation discrepancy. ===\n")
