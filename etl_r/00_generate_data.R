#!/usr/bin/env Rscript
# ==============================================================================
# ITEC 400 Assignment II — Team 1 (Emirates Drive Motors EDW & PMO Analytics)
# File: etl_r/00_generate_data.R
# Purpose: Deterministically generate 5 heterogeneous raw synthetic data sources
#          (>= 500 rows each, set.seed(400)) with realistic dirty data anomalies,
#          SCD Type 2 customer transitions, web funnel patterns, and PMO risk clusters.
# ==============================================================================

suppressPackageStartupMessages({
  library(readr)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(openxlsx)
  library(jsonlite)
})

set.seed(400)

raw_dir <- file.path("data", "raw")
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)

cat("=== [00_generate_data.R] Generating 5 synthetic sources (seed = 400) ===\n")

# ------------------------------------------------------------------------------
# Master Vehicle Catalog (24 canonical trims across 4 fuel types & 5 categories)
# ------------------------------------------------------------------------------
vehicle_catalog <- tibble::tribble(
  ~model_code,     ~make,        ~model,           ~trim,        ~category,   ~fuel_type, ~engine_cc, ~warranty_yrs, ~base_price_aed, ~cogs_ratio,
  "EDM-PAT-PLT-P", "Nissan",     "Patrol",         "Platinum",   "SUV",       "Petrol",   5598L,      5L,            345000,          0.79,
  "EDM-PAT-SE-H",  "Nissan",     "Patrol",         "SE Hybrid",  "SUV",       "Hybrid",   3498L,      5L,            318000,          0.78,
  "EDM-LC3-VXR-P", "Toyota",     "Land Cruiser",   "VXR",        "SUV",       "Petrol",   3445L,      5L,            372000,          0.80,
  "EDM-LC3-GR-H",  "Toyota",     "Land Cruiser",   "GR Hybrid",  "SUV",       "Hybrid",   3445L,      6L,            395000,          0.79,
  "EDM-RAV-ADV-H", "Toyota",     "RAV4",           "Adventure",  "Crossover", "Hybrid",   2487L,      5L,            142000,          0.81,
  "EDM-RAV-LE-P",  "Toyota",     "RAV4",           "LE",         "Crossover", "Petrol",   2487L,      5L,            116000,          0.83,
  "EDM-CAM-GLE-H", "Toyota",     "Camry",          "GLE Hybrid", "Sedan",     "Hybrid",   2487L,      5L,            134000,          0.81,
  "EDM-CAM-SE-P",  "Toyota",     "Camry",          "SE",         "Sedan",     "Petrol",   2487L,      5L,            119000,          0.82,
  "EDM-ALT-SV-P",  "Nissan",     "Altima",         "SV",         "Sedan",     "Petrol",   2488L,      5L,            114000,          0.83,
  "EDM-XTR-SL-H",  "Nissan",     "X-Trail",        "e-POWER SL", "Crossover", "Hybrid",   1497L,      5L,            148000,          0.80,
  "EDM-ARI-ENG-E", "Nissan",     "Ariya",          "Engage EV",  "Crossover", "Electric", 0L,         7L,            198000,          0.77,
  "EDM-BYD-HAN-E", "BYD",        "Han",            "Flagship",   "Sedan",     "Electric", 0L,         6L,            215000,          0.76,
  "EDM-BYD-AT3-E", "BYD",        "Atto 3",         "Extended",   "Crossover", "Electric", 0L,         6L,            149000,          0.78,
  "EDM-BYD-SNG-H", "BYD",        "Song Plus",      "DM-i AWD",   "SUV",       "Hybrid",   1498L,      6L,            139000,          0.78,
  "EDM-TES-MY-E",  "Tesla",      "Model Y",        "Long Range", "Crossover", "Electric", 0L,         4L,            204000,          0.77,
  "EDM-TES-M3-E",  "Tesla",      "Model 3",        "Highland",   "Sedan",     "Electric", 0L,         4L,            176000,          0.78,
  "EDM-LEX-RX-H",  "Lexus",      "RX 500h",        "F-Sport",    "SUV",       "Hybrid",   2393L,      5L,            328000,          0.77,
  "EDM-LEX-ES-H",  "Lexus",      "ES 300h",        "Premier",    "Sedan",     "Hybrid",   2487L,      5L,            226000,          0.78,
  "EDM-HIL-ADV-D", "Toyota",     "Hilux",          "GR Diesel",  "Pickup",    "Diesel",   2755L,      5L,            156000,          0.81,
  "EDM-HIL-GLX-P", "Toyota",     "Hilux",          "GLX",        "Pickup",    "Petrol",   2694L,      5L,            128000,          0.82,
  "EDM-NAV-PRO-D", "Nissan",     "Navara",         "PRO-4X",     "Pickup",    "Diesel",   2488L,      5L,            144000,          0.81,
  "EDM-F15-LAR-H", "Ford",       "F-150",          "PowerBoost", "Pickup",    "Hybrid",   3496L,      5L,            268000,          0.79,
  "EDM-MUS-GT-P",  "Ford",       "Mustang",        "GT V8",      "Coupe",     "Petrol",   5038L,      5L,            248000,          0.78,
  "EDM-SUP-GR-P",  "Toyota",     "GR Supra",       "3.0T",       "Coupe",     "Petrol",   2998L,      5L,            232000,          0.78
)

# ------------------------------------------------------------------------------
# Source 3 (generated first so customer & vehicle keys align):
# customers_vehicles_api.json (~620 nested JSON objects)
# - 520 unique customers (CUST-0001 .. CUST-0520)
# - 42 customers undergo SCD Type 2 change (city or loyalty_tier change over time)
# - 58 exact/near duplicate customer snapshots to test deduplication
# ------------------------------------------------------------------------------
first_names <- c("Ahmad", "Fatima", "Mohammed", "Aisha", "Omar", "Mariam", "Khalid", "Noura",
                 "Saeed", "Huda", "Tariq", "Salma", "Rashid", "Layla", "Zayed", "Reem",
                 "Hassan", "Dana", "Yousef", "Amna", "Rohan", "Priya", "Daniel", "Elena")
last_names  <- c("Al Mansoori", "Al Nuaimi", "Al Shamsi", "Al Mazrouei", "Al Suwaidi",
                 "Al Zaabi", "Al Ketbi", "Al Falasi", "Al Kaabi", "Al Muhairi",
                 "Khan", "Nair", "Haddad", "Khoury", "ferguson", "Menon")
uae_cities  <- c("Dubai", "Abu Dhabi", "Sharjah", "Al Ain", "Ras Al Khaimah", "Ajman", "Fujairah")
city_probs  <- c(0.38, 0.26, 0.14, 0.08, 0.07, 0.04, 0.03)
age_bands   <- c("18-24", "25-34", "35-44", "45-54", "55+")
segments    <- c("Retail", "Corporate Fleet", "VIP Executive", "Government")
tiers       <- c("Bronze", "Silver", "Gold", "Platinum")

n_cust <- 520L
cust_base <- tibble(
  customer_id  = sprintf("CUST-%04d", 1:n_cust),
  name         = paste(sample(first_names, n_cust, replace = TRUE),
                       str_to_title(sample(last_names, n_cust, replace = TRUE))),
  age_band     = sample(age_bands, n_cust, replace = TRUE, prob = c(0.08, 0.30, 0.32, 0.20, 0.10)),
  segment      = sample(segments, n_cust, replace = TRUE, prob = c(0.65, 0.18, 0.12, 0.05)),
  city         = sample(uae_cities, n_cust, replace = TRUE, prob = city_probs),
  loyalty_tier = sample(tiers, n_cust, replace = TRUE, prob = c(0.35, 0.35, 0.20, 0.10)),
  init_date    = as.Date("2024-01-02") + sample(0:45, n_cust, replace = TRUE)
)

# Assign each initial customer record a vehicle from the catalog (ensuring every catalog row appears >= 10 times)
veh_idx_init <- c(rep(1:nrow(vehicle_catalog), length.out = 240),
                  sample(1:nrow(vehicle_catalog), n_cust - 240, replace = TRUE))
veh_idx_init <- sample(veh_idx_init)

build_api_record <- function(cid, cname, cage, cseg, ccity, ctier, vrow, vin_str, upd_ts) {
  list(
    customer = list(
      id       = cid,
      name     = cname,
      age_band = cage,
      segment  = cseg,
      address  = list(city = ccity),
      loyalty  = list(tier = ctier)
    ),
    vehicle = list(
      vin          = vin_str,
      model_code   = vrow$model_code,
      make         = vrow$make,
      model        = vrow$model,
      trim         = vrow$trim,
      category     = vrow$category,
      specs        = list(
        fuel_type = vrow$fuel_type,
        engine_cc = as.integer(vrow$engine_cc)
      ),
      warranty_yrs = as.integer(vrow$warranty_yrs)
    ),
    updated_at = format(upd_ts, "%Y-%m-%dT%H:%M:%SZ")
  )
}

api_records <- vector("list", length = 620L)
idx_ptr <- 1L

for (i in seq_len(n_cust)) {
  cb <- cust_base[i, ]
  vr <- vehicle_catalog[veh_idx_init[i], ]
  vin_i <- sprintf("EDM%d%06d", sample(2024:2026, 1), i)
  ts_i  <- as.POSIXct(cb$init_date, tz = "UTC") + hours(sample(8:20, 1)) + minutes(sample(0:59, 1))
  api_records[[idx_ptr]] <- build_api_record(
    cb$customer_id, cb$name, cb$age_band, cb$segment, cb$city, cb$loyalty_tier, vr, vin_i, ts_i
  )
  idx_ptr <- idx_ptr + 1L
}

# 42 customers undergo genuine SCD Type 2 changes (city relocation or loyalty tier upgrade in mid-2025..early-2026)
scd2_indices <- sample(1:n_cust, 42L, replace = FALSE)
tier_upgrade <- c("Bronze" = "Silver", "Silver" = "Gold", "Gold" = "Platinum", "Platinum" = "Gold")

for (j in seq_along(scd2_indices)) {
  i  <- scd2_indices[j]
  cb <- cust_base[i, ]
  vr <- vehicle_catalog[sample(1:nrow(vehicle_catalog), 1), ]
  vin_j <- sprintf("EDM2026%06d", 5000L + j)

  new_city <- cb$city
  new_tier <- cb$loyalty_tier
  if (j %% 3 == 1) {
    # Loyalty tier change
    new_tier <- unname(tier_upgrade[cb$loyalty_tier])
  } else if (j %% 3 == 2) {
    # City relocation
    other_cities <- setdiff(c("Dubai", "Abu Dhabi", "Sharjah", "Al Ain"), cb$city)
    new_city <- sample(other_cities, 1)
  } else {
    # Both city and loyalty tier changed
    new_tier <- unname(tier_upgrade[cb$loyalty_tier])
    other_cities <- setdiff(c("Dubai", "Abu Dhabi", "Sharjah"), cb$city)
    new_city <- sample(other_cities, 1)
  }

  change_date <- as.Date("2025-05-01") + sample(0:270, 1)
  ts_j <- as.POSIXct(change_date, tz = "UTC") + hours(sample(9:21, 1)) + minutes(sample(0:59, 1))
  api_records[[idx_ptr]] <- build_api_record(
    cb$customer_id, cb$name, cb$age_band, cb$segment, new_city, new_tier, vr, vin_j, ts_j
  )
  idx_ptr <- idx_ptr + 1L
}

# 58 duplicate API snapshot objects (identical customer state re-emitted by webhook retry)
dup_indices <- sample(setdiff(1:n_cust, scd2_indices), 58L, replace = FALSE)
for (k in seq_along(dup_indices)) {
  orig_rec <- api_records[[dup_indices[k]]]
  # Add slight whitespace variation on a few duplicates to exercise trim before comparison
  if (k %% 4 == 0) {
    orig_rec$customer$address$city <- paste0(" ", orig_rec$customer$address$city, " ")
  }
  api_records[[idx_ptr]] <- orig_rec
  idx_ptr <- idx_ptr + 1L
}

# Shuffle JSON records so ETL must sort by updated_at chronologically
api_records <- api_records[sample(seq_along(api_records))]
json_path <- file.path(raw_dir, "customers_vehicles_api.json")
write_json(api_records, json_path, pretty = TRUE, auto_unbox = TRUE)
cat(sprintf("  [1/5] Wrote %s (%d nested JSON objects; 42 SCD-2 transitions, 58 duplicates)\n",
            json_path, length(api_records)))

# ------------------------------------------------------------------------------
# Source 1: oltp_vehicle_sales.csv (1,200 rows)
# - ~3% blank discounts (36 rows)
# - ~1% missing invoice_no or list_price_aed (12 rows -> routed to etl_reject_log)
# - Branch code aliases ("DXB-01", "Dubai Branch", "AUH-01", "Abu Dhabi Branch", etc.)
# - A few unknown customer_id / model_code / dealer_code rows to test -1 SK fallback
# ------------------------------------------------------------------------------
n_oltp <- 1200L
oltp_dealer_aliases <- c(
  "EDM-DXB-01", "DXB-01", "Dubai Branch", "DXB_SZR",
  "EDM-DXB-02", "DXB-02", "Deira Branch",
  "EDM-AUH-01", "AUH-01", "Abu Dhabi Branch", "AUH_CORNICHE",
  "EDM-AUH-02", "AAN-01", "Al Ain Branch",
  "EDM-NTH-01", "SHJ-01", "Sharjah Branch",
  "EDM-NTH-02", "RAK-01", "RAK Motors"
)
oltp_dealer_probs <- c(
  0.14, 0.10, 0.06, 0.04,
  0.07, 0.05, 0.04,
  0.10, 0.07, 0.05, 0.03,
  0.04, 0.03, 0.02,
  0.04, 0.03, 0.03,
  0.02, 0.02, 0.02
)

channel_codes <- c("CH-SHOWROOM", "CH-WEB-PORTAL", "CH-MOBILE-APP", "CH-FLEET-B2B", "CH-PARTNER")
channel_probs <- c(0.42, 0.24, 0.14, 0.13, 0.07)

sale_dates_oltp <- as.Date("2024-03-01") + sample(0:1015, n_oltp, replace = TRUE)
veh_pick_oltp   <- sample(1:nrow(vehicle_catalog), n_oltp, replace = TRUE,
                          prob = c(0.06,0.07,0.05,0.07,0.08,0.05,0.07,0.05,0.04,0.06,0.04,0.03,
                                   0.04,0.05,0.04,0.03,0.04,0.03,0.02,0.02,0.01,0.03,0.01,0.01))

# Ensure SCD-2 customers appear both before and after their change dates in sales!
cust_pool_oltp <- sample(cust_base$customer_id, n_oltp, replace = TRUE)
scd2_cust_ids  <- cust_base$customer_id[scd2_indices]
cust_pool_oltp[1:42]  <- scd2_cust_ids
sale_dates_oltp[1:42] <- as.Date("2024-06-15") + sample(0:180, 42, replace = TRUE) # Historical V1 window
cust_pool_oltp[43:84] <- scd2_cust_ids
sale_dates_oltp[43:84] <- as.Date("2026-03-01") + sample(0:250, 42, replace = TRUE) # Current V2 window

# Inject 4 unknown walk-in customer_ids and 3 unknown legacy dealer_codes (to exercise -1 SK mapping)
cust_pool_oltp[85:88] <- "CUST-WALKIN-9999"

base_prices_oltp <- vehicle_catalog$base_price_aed[veh_pick_oltp]
price_jitter     <- round(runif(n_oltp, 0.96, 1.05) * base_prices_oltp / 100) * 100
disc_rate        <- sample(c(0, 0.02, 0.03, 0.05, 0.07, 0.08), n_oltp, replace = TRUE,
                           prob = c(0.15, 0.25, 0.25, 0.20, 0.10, 0.05))
discounts_oltp   <- round(price_jitter * disc_rate / 50) * 50
cogs_oltp        <- round(price_jitter * vehicle_catalog$cogs_ratio[veh_pick_oltp] * runif(n_oltp, 0.98, 1.02), 2)

oltp_df <- tibble(
  invoice_no     = sprintf("INV-%06d", 100001:(100000 + n_oltp)),
  sale_date      = format(sale_dates_oltp, "%Y-%m-%d"),
  vin            = sprintf("JN1EDM%02d%07d", veh_pick_oltp, 1:n_oltp),
  model_code     = vehicle_catalog$model_code[veh_pick_oltp],
  customer_id    = cust_pool_oltp,
  dealer_code    = sample(oltp_dealer_aliases, n_oltp, replace = TRUE, prob = oltp_dealer_probs),
  channel_code   = sample(channel_codes, n_oltp, replace = TRUE, prob = channel_probs),
  units_sold     = 1L,
  list_price_aed = price_jitter,
  discount_aed   = discounts_oltp,
  cogs_aed       = cogs_oltp,
  updated_at     = format(as.POSIXct(sale_dates_oltp, tz = "UTC") + hours(sample(9:21, n_oltp, replace = TRUE)) +
                            minutes(sample(0:59, n_oltp, replace = TRUE)), "%Y-%m-%d %H:%M:%S")
)

# 3 unknown dealer codes & 3 unknown model codes -> resolve to -1 Unknown SK without rejecting revenue
oltp_df$dealer_code[89:91] <- "LEGACY-POPUP-99"
oltp_df$model_code[92:94]  <- "EDM-IMPORT-SPEC"

# Inject ~3% blank discounts (36 rows: indices 101..136)
oltp_df$discount_aed[101:136] <- NA_real_

# Inject ~1% missing critical fields (12 rows: 6 missing invoice_no, 6 missing list_price_aed -> etl_reject_log)
oltp_df$invoice_no[151:156]     <- NA_character_
oltp_df$list_price_aed[157:162] <- NA_real_

oltp_path <- file.path(raw_dir, "oltp_vehicle_sales.csv")
write_csv(oltp_df, oltp_path, na = "")
cat(sprintf("  [2/5] Wrote %s (%d rows; 36 blank discounts, 12 critical rejects)\n",
            oltp_path, nrow(oltp_df)))

# ------------------------------------------------------------------------------
# Source 2: branch_records.xlsx (615 rows across 3 sheets: Dubai, Abu_Dhabi, Northern_Emirates)
# - Mixed date formats (DD/MM/YYYY, MM-DD-YY, YYYY-MM-DD)
# - Duplicate (invoice_no, vin) rows (both intra-sheet and cross-source with OLTP)
# - Messy whitespace/casing ("  dxb ", "DUBAI BR", "auh ", "  SHJ_IND ")
# - Currency strings ("AED 95,000", "$38,500.00", "USD 41,200") and some USD prices
# - Mileage in miles (odometer_miles)
# ------------------------------------------------------------------------------
format_mixed_date <- function(d_vec) {
  n <- length(d_vec)
  styles <- sample(1:3, n, replace = TRUE)
  out <- character(n)
  out[styles == 1] <- format(d_vec[styles == 1], "%d/%m/%Y")
  out[styles == 2] <- format(d_vec[styles == 2], "%m-%d-%y")
  out[styles == 3] <- format(d_vec[styles == 3], "%Y-%m-%d")
  out
}

build_branch_sheet <- function(n_rows, sheet_aliases, start_inv_offset) {
  d_raw <- as.Date("2024-03-10") + sample(0:1005, n_rows, replace = TRUE)
  v_idx <- sample(1:nrow(vehicle_catalog), n_rows, replace = TRUE)
  is_usd <- runif(n_rows) < 0.18 # ~18% USD-denominated diplomatic/expat/import orders

  price_aed <- round(vehicle_catalog$base_price_aed[v_idx] * runif(n_rows, 0.94, 1.04) / 100) * 100
  disc_aed  <- round(price_aed * sample(c(0, 0.02, 0.04, 0.06), n_rows, replace = TRUE) / 50) * 50
  cogs_aed  <- round(price_aed * vehicle_catalog$cogs_ratio[v_idx] * runif(n_rows, 0.98, 1.02), 2)

  # Convert USD rows to raw USD figures (ETL converts back via * 3.6725)
  price_num <- ifelse(is_usd, round(price_aed / 3.6725, 2), price_aed)
  disc_num  <- ifelse(is_usd, round(disc_aed / 3.6725, 2), disc_aed)
  cogs_num  <- ifelse(is_usd, round(cogs_aed / 3.6725, 2), cogs_aed)

  fmt_curr <- function(val, usd_flag) {
    s <- formatC(val, format = "f", big.mark = ",", digits = 2)
    ifelse(usd_flag,
           ifelse(runif(length(val)) < 0.5, paste0("$", s), paste0("USD ", s)),
           paste0("AED ", sub("\\.00$", "", s)))
  }

  # CPO / Demo vehicles (~35%) carry mileage in miles; brand-new cars have 5-35 delivery miles
  is_cpo <- runif(n_rows) < 0.35
  miles  <- ifelse(is_cpo, round(runif(n_rows, 4500, 38000), 1), round(runif(n_rows, 6, 32), 1))

  df <- tibble(
    invoice_no     = sprintf("BR-INV-%05d", start_inv_offset + seq_len(n_rows)),
    sale_date      = format_mixed_date(d_raw),
    vin            = sprintf("JN8BRM%02d%06d", v_idx, start_inv_offset + seq_len(n_rows)),
    model_code     = paste0(" ", vehicle_catalog$model_code[v_idx], " "),
    customer_id    = sample(cust_base$customer_id, n_rows, replace = TRUE),
    dealer_code    = sample(sheet_aliases, n_rows, replace = TRUE),
    channel_code   = sample(c(" ch-showroom ", "CH-FLEET-B2B", "ch-partner", "CH-WEB-PORTAL"), n_rows, replace = TRUE),
    units_sold     = 1L,
    currency       = ifelse(is_usd, "USD", "AED"),
    list_price_raw = fmt_curr(price_num, is_usd),
    discount_raw   = fmt_curr(disc_num, is_usd),
    cogs_raw       = fmt_curr(cogs_num, is_usd),
    odometer_miles = miles
  )

  # Inject ~3% blank discounts per sheet
  blank_d <- sample(10:(n_rows - 15), max(5L, round(0.03 * n_rows)))
  df$discount_raw[blank_d] <- ""
  df
}

sheet_dxb <- build_branch_sheet(210L, c("  dxb ", "DUBAI BR", " dxb-01", "deira br ", "DXB_DEIRA"), 1000L)
sheet_auh <- build_branch_sheet(195L, c("auh ", " ABU DHABI BR ", "auh-01", " al ain br", "AAN-01 "), 3000L)
sheet_nth <- build_branch_sheet(180L, c(" shj ", "SHARJAH BR", "  shj_ind", "rak  ", " RAK MOTORS "), 5000L)

# Inject 2 invalid/missing key rows per sheet (6 total -> etl_reject_log)
sheet_dxb$invoice_no[c(3, 4)]     <- ""
sheet_auh$list_price_raw[c(3, 4)] <- ""
sheet_nth$invoice_no[3]           <- ""
sheet_nth$list_price_raw[4]       <- "AED -500"

# Inject intra-sheet duplicates (6 rows per sheet = 18 rows) + cross-source OLTP duplicates (12 rows)
sheet_dxb <- bind_rows(sheet_dxb, sheet_dxb[20:25, ])
sheet_auh <- bind_rows(sheet_auh, sheet_auh[20:25, ])
sheet_nth <- bind_rows(sheet_nth, sheet_nth[20:25, ])

# Add 12 cross-source duplicates copied from valid OLTP rows (with messy branch formatting)
oltp_copy <- oltp_df[201:212, ] %>%
  transmute(
    invoice_no     = invoice_no,
    sale_date      = format_mixed_date(as.Date(sale_date)),
    vin            = vin,
    model_code     = model_code,
    customer_id    = customer_id,
    dealer_code    = "  DUBAI BR ",
    channel_code   = tolower(channel_code),
    units_sold     = units_sold,
    currency       = "AED",
    list_price_raw = paste0("AED ", formatC(list_price_aed, format = "f", big.mark = ",", digits = 0)),
    discount_raw   = paste0("AED ", formatC(coalesce(discount_aed, 0), format = "f", big.mark = ",", digits = 0)),
    cogs_raw       = paste0("AED ", formatC(cogs_aed, format = "f", big.mark = ",", digits = 2)),
    odometer_miles = 12.5
  )
sheet_dxb <- bind_rows(sheet_dxb, oltp_copy)

wb <- createWorkbook()
addWorksheet(wb, "Dubai")
addWorksheet(wb, "Abu_Dhabi")
addWorksheet(wb, "Northern_Emirates")
writeData(wb, "Dubai", sheet_dxb)
writeData(wb, "Abu_Dhabi", sheet_auh)
writeData(wb, "Northern_Emirates", sheet_nth)

xlsx_path <- file.path(raw_dir, "branch_records.xlsx")
saveWorkbook(wb, xlsx_path, overwrite = TRUE)
cat(sprintf("  [3/5] Wrote %s (%d total rows across 3 sheets: Dubai=%d, Abu_Dhabi=%d, Northern_Emirates=%d)\n",
            xlsx_path, nrow(sheet_dxb) + nrow(sheet_auh) + nrow(sheet_nth),
            nrow(sheet_dxb), nrow(sheet_auh), nrow(sheet_nth)))

# ------------------------------------------------------------------------------
# Source 4: web_clickstream.log (~2,050 Apache-style log lines)
# - ~430 user sessions ending in /booking_abandoned or /booking_completed
# - Strong association patterns (e.g., /finance_calc -> /trade_in_form -> /booking_abandoned)
#   so Apriori discovers rules with lift > 1.3 (target lift ~ 1.7 - 2.2)
# - ~2% duplicate hits within 1 second (same IP + URL + timestamp)
# ------------------------------------------------------------------------------
n_sessions <- 430L
user_agents <- c(
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36",
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 Version/17.6 Safari/605.1.15",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148",
  "Mozilla/5.0 (Linux; Android 15; SM-S928B) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36"
)

log_entries <- list()
entry_idx   <- 1L

for (s in seq_len(n_sessions)) {
  sess_id <- sprintf("sess_%04d", s)
  ip_addr <- sprintf("86.96.%d.%d", sample(10:240, 1), sample(2:250, 1))
  ua_str  <- sample(user_agents, 1, prob = c(0.38, 0.20, 0.24, 0.18))
  base_ts <- as.POSIXct("2026-04-01 08:00:00", tz = "UTC") +
    days(sample(0:180, 1)) + hours(sample(0:14, 1)) + minutes(sample(0:59, 1)) + seconds(sample(0:50, 1))

  archetype <- sample(1:4, 1, prob = c(0.22, 0.16, 0.12, 0.50))

  if (archetype == 1) {
    # Finance calculator + Trade-in valuation funnel friction (~80% abandon)
    pages <- c("/home",
               sample(c("/models/suv", "/models/ev_hybrid"), 1, prob = c(0.7, 0.3)),
               "/finance_calc",
               "/trade_in_form")
    if (runif(1) < 0.45) pages <- c(pages, "/insurance_quote")
    outcome <- sample(c("/booking_abandoned", "/booking_completed"), 1, prob = c(0.80, 0.20))
    pages <- c(pages, outcome)
  } else if (archetype == 2) {
    # Credit document upload + OTP verification friction (~83% abandon)
    pages <- c("/home",
               sample(c("/models/sedan", "/models/suv"), 1),
               "/finance_calc",
               "/credit_upload",
               "/otp_verify")
    outcome <- sample(c("/booking_abandoned", "/booking_completed"), 1, prob = c(0.83, 0.17))
    pages <- c(pages, outcome)
  } else if (archetype == 3) {
    # Trade-in + Insurance quote complexity (~74% abandon)
    pages <- c("/models/suv", "/configurator_3d", "/trade_in_form", "/insurance_quote")
    outcome <- sample(c("/booking_abandoned", "/booking_completed"), 1, prob = c(0.74, 0.26))
    pages <- c(pages, outcome)
  } else {
    # Smooth 3D configurator & test-drive booking funnel (~86% complete)
    pages <- c("/home",
               sample(c("/models/ev_hybrid", "/models/suv", "/models/sedan", "/service_packages"), 1),
               "/configurator_3d")
    if (runif(1) < 0.72) pages <- c(pages, "/test_drive_slot")
    if (runif(1) < 0.18) pages <- c(pages, "/offers_ramadan")
    outcome <- sample(c("/booking_completed", "/booking_abandoned"), 1, prob = c(0.86, 0.14))
    pages <- c(pages, outcome)
  }

  cur_ts <- base_ts
  for (p in pages) {
    cur_ts <- cur_ts + seconds(sample(12:75, 1))
    status_code <- ifelse(p == "/otp_verify" && runif(1) < 0.12, 504L, 200L)
    bytes_sent  <- sample(4200:28500, 1)
    log_entries[[entry_idx]] <- list(
      ip = ip_addr, ts = cur_ts, path = p, status = status_code,
      bytes = bytes_sent, session_id = sess_id, ua = ua_str
    )
    entry_idx <- entry_idx + 1L
  }
}

log_df <- bind_rows(log_entries)

# Inject ~2% duplicate hits within 0-1 second (same IP + URL + timestamp / +0s double-click retry)
n_dups <- round(0.021 * nrow(log_df))
dup_rows <- log_df[sample(seq_len(nrow(log_df)), n_dups, replace = FALSE), ]
# Half exact same second, half +1 second retry on same IP + URL + session
dup_rows$ts <- dup_rows$ts + seconds(sample(c(0L, 1L), n_dups, replace = TRUE))

log_df <- bind_rows(log_df, dup_rows) %>% arrange(ts)

# Format as Apache-style combined/session log lines
ts_formatted <- paste0(format(log_df$ts, "%d/%b/%Y:%H:%M:%S"), " +0400")
apache_lines <- sprintf(
  '%s - - [%s] "GET %s HTTP/1.1" %d %d "%s" "%s"',
  log_df$ip, ts_formatted, log_df$path, log_df$status, log_df$bytes, log_df$session_id, log_df$ua
)

log_path <- file.path(raw_dir, "web_clickstream.log")
writeLines(apache_lines, log_path)
cat(sprintf("  [4/5] Wrote %s (%d Apache log lines across %d sessions; %d injected <=1s duplicate hits)\n",
            log_path, length(apache_lines), n_sessions, n_dups))

# ------------------------------------------------------------------------------
# Source 5: it_project_log.csv (520 rows)
# - ~5% actual_end_date blank (26 active projects)
# - 3 distinct PMO risk profiles (Low-Risk, Medium-Risk/Scope-Drift, High-Risk/Overrun)
#   engineered so K-Means yields clear elbow at k = 3 and silhouette score > 0.45
# - Includes dealer_code so fact_it_projects links to conformed dim_dealer
# ------------------------------------------------------------------------------
n_proj <- 520L
n_active <- 26L # Exactly 5.0% active projects with blank actual_end_date
n_completed <- n_proj - n_active

# Risk profile assignment for completed projects: 1 = Low-Risk (220), 2 = Medium-Risk (164), 3 = High-Risk (110)
profiles_comp <- c(rep(1L, 220L), rep(2L, 164L), rep(3L, 110L))
profiles_all  <- c(sample(profiles_comp), sample(1:3, n_active, replace = TRUE))

proj_categories <- list(
  `1` = c("BI & Analytics", "Showroom Kiosk", "Mobile App Feature", "Cloud Security"),
  `2` = c("CRM Integration", "Portal Enhancement", "DMS API Gateway", "Connected Car IoT"),
  `3` = c("ERP Core Migration", "Legacy DMS Replacement", "Warehouse Automation", "Enterprise Data Platform")
)

proj_prefixes <- c("Showroom", "ServiceBay", "FleetPortal", "EDW", "OmniChannel", "Telematics",
                   "PartsSupply", "Customer360", "EVCharging", "WarrantyHub", "FinanceAPI", "SmartDealer")
proj_suffixes <- c("Rollout", "Modernization", "Upgrade", "Integration", "Phase II", "Connector",
                   "Automation", "Gateway", "Analytics", "Sync")

dealer_pool_proj <- c("EDM-DXB-01", "DXB-01", "EDM-DXB-02", "EDM-AUH-01", "AUH-01",
                      "EDM-AUH-02", "EDM-NTH-01", "SHJ-01", "EDM-NTH-02", "RAK-01")

proj_rows <- vector("list", n_proj)

for (p in seq_len(n_proj)) {
  prof <- profiles_all[p]
  is_act <- (p > n_completed)

  cat_p <- sample(proj_categories[[as.character(prof)]], 1)
  if (prof == 1L) {
    meth_p       <- sample(c("Agile Scrum", "Kanban", "Hybrid"), 1, prob = c(0.58, 0.30, 0.12))
    budget_p     <- round(runif(1, 95000, 340000), -2)
    cost_var_pct <- rnorm(1, mean = 0.012, sd = 0.028)
    planned_d    <- sample(45:110, 1)
    slip_d       <- round(rnorm(1, mean = 1.0, sd = 3.5))
    team_p       <- sample(4:8, 1)
    changes_p    <- pmax(0L, round(rnorm(1, mean = 2.0, sd = 1.1)))
    defects_p    <- pmax(0L, round(rnorm(1, mean = 4.5, sd = 1.8)))
  } else if (prof == 2L) {
    meth_p       <- sample(c("Hybrid", "Agile Scrum", "Waterfall"), 1, prob = c(0.52, 0.26, 0.22))
    budget_p     <- round(runif(1, 360000, 820000), -2)
    cost_var_pct <- rnorm(1, mean = 0.185, sd = 0.036)
    planned_d    <- sample(115:190, 1)
    slip_d       <- round(rnorm(1, mean = 28.0, sd = 5.5))
    team_p       <- sample(10:14, 1)
    changes_p    <- pmax(4L, round(rnorm(1, mean = 11.5, sd = 2.0)))
    defects_p    <- pmax(8L, round(rnorm(1, mean = 20.0, sd = 3.2)))
  } else {
    meth_p       <- sample(c("Waterfall", "Hybrid", "Agile Scrum"), 1, prob = c(0.68, 0.24, 0.08))
    budget_p     <- round(runif(1, 880000, 1950000), -2)
    cost_var_pct <- rnorm(1, mean = 0.495, sd = 0.062)
    planned_d    <- sample(195:300, 1)
    slip_d       <- round(rnorm(1, mean = 74.0, sd = 9.0))
    team_p       <- sample(17:24, 1)
    changes_p    <- pmax(15L, round(rnorm(1, mean = 25.5, sd = 3.0)))
    defects_p    <- pmax(28L, round(rnorm(1, mean = 46.5, sd = 5.5)))
  }

  if (is_act) {
    start_d   <- as.Date("2026-06-01") + sample(0:150, 1)
    plan_end  <- start_d + days(planned_d)
    act_end   <- NA_character_
    # Active projects have partial spend accrued so far (55%-90% of budget)
    act_cost  <- round(budget_p * runif(1, 0.55, 0.90), 2)
    status_p  <- "In Progress"
  } else {
    start_d   <- as.Date("2024-01-10") + sample(0:720, 1)
    plan_end  <- start_d + days(planned_d)
    actual_d  <- max(15L, planned_d + slip_d)
    act_end   <- format(start_d + days(actual_d), "%Y-%m-%d")
    act_cost  <- round(budget_p * (1 + cost_var_pct), 2)
    status_p  <- ifelse(prof == 3L && runif(1) < 0.15, "Completed - Escalated", "Completed")
  }

  proj_rows[[p]] <- tibble(
    project_id       = sprintf("PRJ-%04d", p),
    project_name     = sprintf("%s %s #%03d", sample(proj_prefixes, 1), sample(proj_suffixes, 1), p),
    category         = cat_p,
    methodology      = meth_p,
    dealer_code      = sample(dealer_pool_proj, 1),
    start_date       = format(start_d, "%Y-%m-%d"),
    planned_end_date = format(plan_end, "%Y-%m-%d"),
    actual_end_date  = act_end,
    budget_aed       = budget_p,
    actual_cost_aed  = act_cost,
    team_size        = as.integer(team_p),
    change_requests  = as.integer(changes_p),
    defects_count    = as.integer(defects_p),
    status           = status_p
  )
}

it_proj_df <- bind_rows(proj_rows)
# Shuffle rows while preserving deterministic seed
it_proj_df <- it_proj_df[sample(seq_len(nrow(it_proj_df))), ]

proj_path <- file.path(raw_dir, "it_project_log.csv")
write_csv(it_proj_df, proj_path, na = "")
cat(sprintf("  [5/5] Wrote %s (%d rows; %d completed across 3 risk tiers, %d active with blank actual_end_date)\n",
            proj_path, nrow(it_proj_df), n_completed, n_active))

cat("=== [00_generate_data.R] All 5 synthetic raw datasets generated successfully. ===\n")
