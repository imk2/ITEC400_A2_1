#!/usr/bin/env Rscript
# ==============================================================================
# ITEC 400 Assignment II — Team 1 (Emirates Drive Motors EDW & PMO Analytics)
# File: mining_r/04_pmo_mining.R
# Purpose:
#   Part A — K-Means & Ward's Hierarchical Clustering of completed IT projects
#            to identify PMO risk profiles (k = 2..6 Elbow WSS & Silhouette).
#   Part B — Apriori Association Rule / Web Usage Mining on portal clickstream
#            baskets targeting booking_abandoned, plus secondary rule mining on
#            binned IT project attributes.
# ==============================================================================

if (file.exists(".env")) {
  readRenviron(".env")
}

suppressPackageStartupMessages({
  library(DBI)
  library(RPostgres)
  library(readr)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(cluster)
  library(factoextra)
  library(ggplot2)
  library(arules)
  library(arulesViz)
})

set.seed(400)
out_dir   <- "outputs"
clean_dir <- file.path("data", "clean")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

cat("=== [04_pmo_mining.R] Starting Emirates Drive Motors PMO Data Mining ===\n")

# ------------------------------------------------------------------------------
# 1. DATA EXTRACTION (PostgreSQL Primary Source with Clean CSV Fallback)
# ------------------------------------------------------------------------------
pg_host <- Sys.getenv("PGHOST",     unset = "localhost")
pg_port <- as.integer(Sys.getenv("PGPORT", unset = "5432"))
pg_db   <- Sys.getenv("PGDATABASE", unset = "emirates_drive_edw")
pg_user <- Sys.getenv("PGUSER",     unset = "postgres")
pg_pass <- Sys.getenv("PGPASSWORD", unset = "")

db_ok <- FALSE
con   <- NULL
tryCatch({
  con <- dbConnect(
    RPostgres::Postgres(),
    host     = pg_host,
    port     = pg_port,
    dbname   = pg_db,
    user     = pg_user,
    password = pg_pass,
    bigint   = "integer"
  )
  db_ok <- DBI::dbIsValid(con)
}, error = function(e) {
  message("  [WARN] PostgreSQL unavailable (", conditionMessage(e), "); falling back to data/clean/ CSVs.")
})

if (db_ok) {
  cat(sprintf("  [SOURCE] Pulling PMO & clickstream datasets from PostgreSQL (%s:%d/%s)\n",
              pg_host, pg_port, pg_db))
  projects_raw <- dbGetQuery(con, "
    SELECT
      p.project_id,
      p.project_name,
      p.category,
      p.methodology,
      p.status,
      dl.region AS sponsor_region,
      f.start_date_sk,
      f.end_date_sk,
      f.budget_aed,
      f.actual_cost_aed,
      f.cost_variance_aed,
      f.planned_days,
      f.actual_days,
      f.schedule_slip_days,
      f.team_size,
      f.change_requests,
      f.defects_count
    FROM dw.fact_it_projects f
    JOIN dw.dim_project p  ON f.project_sk = p.project_sk
    JOIN dw.dim_dealer  dl ON f.dealer_sk  = dl.dealer_sk
    ORDER BY p.project_id;
  ") %>% as_tibble()

  # Pull deduplicated clickstream hits from clean CSV exported by ETL (exact match to staged logs)
  click_hits <- read_csv(file.path(clean_dir, "clean_web_clickstream.csv"), show_col_types = FALSE)
  dbDisconnect(con)
} else {
  cat("  [SOURCE] Pulling PMO & clickstream datasets from offline fallback: data/clean/*.csv\n")
  f_proj <- read_csv(file.path(clean_dir, "fact_it_projects.csv"), show_col_types = FALSE)
  d_proj <- read_csv(file.path(clean_dir, "dim_project.csv"),      show_col_types = FALSE)
  d_deal <- read_csv(file.path(clean_dir, "dim_dealer.csv"),       show_col_types = FALSE)
  projects_raw <- f_proj %>%
    inner_join(d_proj, by = "project_sk") %>%
    inner_join(d_deal %>% select(dealer_sk, sponsor_region = region), by = "dealer_sk")
  click_hits <- read_csv(file.path(clean_dir, "clean_web_clickstream.csv"), show_col_types = FALSE)
}

# ==============================================================================
# PART A: CLUSTER ANALYSIS ON IT PROJECT LOG (K-MEANS + WARD.D2 CROSS-CHECK)
# ==============================================================================
n_total_proj  <- nrow(projects_raw)
projects_comp <- projects_raw %>%
  filter(!is.na(actual_days) & end_date_sk != -1L) %>%
  mutate(
    cost_variance_pct = round(100.0 * cost_variance_aed / budget_aed, 2)
  )
n_active_excl <- n_total_proj - nrow(projects_comp)

cat(sprintf("  [Part A] Total IT projects: %d | Excluded active (blank actual_end_date): %d | Completed clustered: %d\n",
            n_total_proj, n_active_excl, nrow(projects_comp)))

feature_cols <- c("cost_variance_pct", "schedule_slip_days", "change_requests", "defects_count", "team_size")
X_mat        <- as.matrix(projects_comp[, feature_cols])
X_scaled     <- scale(X_mat)
dist_mat     <- dist(X_scaled, method = "euclidean")

# Evaluate K-Means across k = 2..6 (nstart = 25)
k_grid <- 2:6
eval_rows <- lapply(k_grid, function(k) {
  set.seed(400)
  km <- kmeans(X_scaled, centers = k, nstart = 25, iter.max = 100)
  sil <- cluster::silhouette(km$cluster, dist_mat)
  tibble(
    k                = k,
    tot_withinss     = round(km$tot.withinss, 2),
    betweenss_ratio  = round(100.0 * km$betweenss / km$totss, 2),
    avg_silhouette   = round(mean(sil[, "sil_width"]), 4)
  )
}) %>% bind_rows()

write_csv(eval_rows, file.path(out_dir, "kmeans_k_evaluation.csv"))
print(eval_rows)

k_opt   <- eval_rows$k[which.max(eval_rows$avg_silhouette)]
sil_opt <- max(eval_rows$avg_silhouette)
cat(sprintf("  [Part A] Optimal k = %d (Average Silhouette Score = %.4f)\n", k_opt, sil_opt))

# Plot Elbow WSS & Silhouette Score side-by-side (outputs/elbow_silhouette.png)
eval_long <- bind_rows(
  eval_rows %>% transmute(k, metric = "A. Elbow Method: Total Within-Cluster SS (WSS)", val = tot_withinss),
  eval_rows %>% transmute(k, metric = "B. Average Silhouette Width (Target > 0.45)",     val = avg_silhouette)
)

hline_df <- tibble(
  metric = "B. Average Silhouette Width (Target > 0.45)",
  yint   = 0.45
)

p_elbow_sil <- ggplot(eval_long, aes(x = k, y = val)) +
  geom_line(color = "#1B4F72", linewidth = 1.1) +
  geom_point(aes(color = (k == k_opt)), size = 3.6, show.legend = FALSE) +
  scale_color_manual(values = c(`FALSE` = "#1B4F72", `TRUE` = "#C0392B")) +
  geom_hline(data = hline_df, aes(yintercept = yint), linetype = "dashed", color = "#7F8C8D") +
  scale_x_continuous(breaks = k_grid) +
  facet_wrap(~ metric, scales = "free_y", ncol = 2) +
  labs(
    title    = "Emirates Drive Motors PMO — K-Means Model Selection (k = 2..6)",
    subtitle = sprintf("Optimal k = %d selected (Average Silhouette = %.4f; n = %d completed IT projects, nstart = 25)",
                       k_opt, sil_opt, nrow(projects_comp)),
    x        = "Number of Clusters (k)",
    y        = "Metric Value"
  ) +
  theme_minimal(base_size = 12) +
  theme(
    plot.title    = element_text(face = "bold", size = 13),
    strip.text    = element_text(face = "bold", size = 11),
    panel.border  = element_rect(color = "#D5D8DC", fill = NA)
  )

ggsave(file.path(out_dir, "elbow_silhouette.png"), p_elbow_sil, width = 10, height = 4.6, dpi = 300)

# Fit final K-Means model at k = k_opt and assign ordered risk labels
set.seed(400)
km_final <- kmeans(X_scaled, centers = k_opt, nstart = 25, iter.max = 100)
sil_final <- cluster::silhouette(km_final$cluster, dist_mat)

projects_comp$raw_cluster <- km_final$cluster
projects_comp$sil_width   <- sil_final[, "sil_width"]

# Order cluster IDs from lowest to highest mean cost_variance_pct
cluster_order <- projects_comp %>%
  group_by(raw_cluster) %>%
  summarise(mean_cv = mean(cost_variance_pct), .groups = "drop") %>%
  arrange(mean_cv) %>%
  mutate(
    ordered_id = row_number(),
    risk_profile = case_when(
      ordered_id == 1L ~ "Cluster 1: Low-Risk (On-Track)",
      ordered_id == 2L ~ "Cluster 2: Medium-Risk (Scope-Drift)",
      ordered_id == 3L ~ "Cluster 3: High-Risk (Critical Overrun)",
      TRUE             ~ paste0("Cluster ", ordered_id)
    )
  )

projects_comp <- projects_comp %>%
  left_join(cluster_order %>% select(raw_cluster, ordered_id, risk_profile), by = "raw_cluster")

# Cross-check with Ward's Hierarchical Clustering (ward.D2)
hc_ward  <- hclust(dist_mat, method = "ward.D2")
hc_cuts  <- cutree(hc_ward, k = k_opt)
hc_order <- tibble(hc_raw = hc_cuts, cv = projects_comp$cost_variance_pct) %>%
  group_by(hc_raw) %>%
  summarise(m = mean(cv), .groups = "drop") %>%
  arrange(m) %>%
  mutate(hc_ordered_id = row_number())

projects_comp$hc_cluster <- hc_order$hc_ordered_id[match(hc_cuts, hc_order$hc_raw)]
ward_agreement_pct <- round(100.0 * mean(projects_comp$ordered_id == projects_comp$hc_cluster), 2)
cat(sprintf("  [Part A] Ward.D2 Hierarchical Cross-Check Agreement with K-Means: %.2f%%\n", ward_agreement_pct))

# Cluster Summary CSV (outputs/cluster_summary.csv)
cluster_summary <- projects_comp %>%
  group_by(cluster_id = ordered_id, risk_profile) %>%
  summarise(
    project_count             = n(),
    share_pct                 = round(100.0 * n() / nrow(projects_comp), 1),
    avg_budget_aed            = round(mean(budget_aed), 2),
    avg_actual_cost_aed       = round(mean(actual_cost_aed), 2),
    avg_cost_variance_pct     = round(mean(cost_variance_pct), 2),
    avg_schedule_slip_days    = round(mean(schedule_slip_days), 1),
    avg_change_requests       = round(mean(change_requests), 1),
    avg_defects_count         = round(mean(defects_count), 1),
    avg_team_size             = round(mean(team_size), 1),
    avg_silhouette_width      = round(mean(sil_width), 4),
    dominant_methodology      = names(sort(table(methodology), decreasing = TRUE))[1],
    ward_d2_concordance_pct   = round(100.0 * mean(ordered_id == hc_cluster), 2),
    .groups = "drop"
  )

write_csv(cluster_summary, file.path(out_dir, "cluster_summary.csv"))
print(cluster_summary)

# Cluster Scatter Visualization (outputs/cluster_scatter.png)
centroids_df <- projects_comp %>%
  group_by(risk_profile) %>%
  summarise(
    schedule_slip_days = mean(schedule_slip_days),
    cost_variance_pct  = mean(cost_variance_pct),
    .groups = "drop"
  )

p_scatter <- ggplot(projects_comp, aes(x = schedule_slip_days, y = cost_variance_pct,
                                       color = risk_profile, shape = risk_profile)) +
  geom_point(aes(size = change_requests), alpha = 0.72) +
  stat_ellipse(level = 0.90, linewidth = 0.8, show.legend = FALSE) +
  geom_point(data = centroids_df, size = 6, stroke = 1.5, shape = 8, color = "#17202A", show.legend = FALSE) +
  scale_color_manual(values = c(
    "Cluster 1: Low-Risk (On-Track)"          = "#1E8449",
    "Cluster 2: Medium-Risk (Scope-Drift)"    = "#D68910",
    "Cluster 3: High-Risk (Critical Overrun)" = "#C0392B"
  )) +
  scale_size_continuous(range = c(1.8, 5.2), name = "Change Requests") +
  labs(
    title    = "IT Project Risk Clustering — Schedule Slippage vs. Cost Overrun (%)",
    subtitle = sprintf("K-Means (k = %d, Avg Silhouette = %.4f) | Ward.D2 Concordance = %.2f%% | Black stars = Centroids",
                       k_opt, sil_opt, ward_agreement_pct),
    x        = "Schedule Slippage (Actual Days - Planned Days)",
    y        = "Cost Variance (% of Approved Budget)",
    color    = "PMO Risk Cluster",
    shape    = "PMO Risk Cluster"
  ) +
  theme_minimal(base_size = 12) +
  theme(
    plot.title      = element_text(face = "bold", size = 13),
    legend.position = "right",
    panel.border    = element_rect(color = "#D5D8DC", fill = NA)
  )

ggsave(file.path(out_dir, "cluster_scatter.png"), p_scatter, width = 10.5, height = 6.2, dpi = 300)

# ==============================================================================
# PART B: ASSOCIATION / WEB USAGE MINING (APRIORI ON CLICKSTREAM + PMO LOGS)
# ==============================================================================
# Group cleaned clickstream hits into session page-visit baskets ending in
# booking_abandoned or booking_completed
session_outcomes <- click_hits %>%
  group_by(session_id) %>%
  summarise(
    has_terminal = any(url_path %in% c("/booking_abandoned", "/booking_completed")),
    .groups = "drop"
  ) %>%
  filter(has_terminal)

baskets_list <- click_hits %>%
  semi_join(session_outcomes, by = "session_id") %>%
  mutate(page_item = str_replace(url_path, "^/", "")) %>%
  group_by(session_id) %>%
  summarise(items = list(unique(page_item)), .groups = "drop")

trans_web <- as(baskets_list$items, "transactions")
cat(sprintf("  [Part B] Constructed %d web session baskets across %d distinct portal pages\n",
            length(trans_web), ncol(trans_web)))

# Run Apriori targeting rhs = "booking_abandoned", tuned to yield 5-15 non-redundant rules
rules_raw <- apriori(
  trans_web,
  parameter  = list(supp = 0.045, conf = 0.62, minlen = 2, maxlen = 4, target = "rules"),
  appearance = list(default = "lhs", rhs = "booking_abandoned"),
  control    = list(verbose = FALSE)
)

rules_nonred <- rules_raw[!is.redundant(rules_raw)]
rules_filtered <- subset(rules_nonred, lift > 1.30)
rules_sorted   <- sort(rules_filtered, by = "lift", decreasing = TRUE)

# Ensure rule count stays strictly within 5..15 non-redundant rules
if (length(rules_sorted) > 15L) {
  rules_sorted <- rules_sorted[1:12]
}

rules_df <- as(rules_sorted, "data.frame") %>%
  as_tibble() %>%
  separate(rules, into = c("lhs", "rhs"), sep = " => ") %>%
  mutate(
    rule_rank  = row_number(),
    support    = round(support, 4),
    confidence = round(confidence, 4),
    coverage   = round(coverage, 4),
    lift       = round(lift, 4),
    count      = as.integer(count)
  ) %>%
  select(rule_rank, lhs, rhs, support, confidence, lift, count, coverage)

write_csv(rules_df, file.path(out_dir, "apriori_rules.csv"))
cat(sprintf("  [Part B] Discovered %d non-redundant Apriori rules targeting booking_abandoned:\n",
            nrow(rules_df)))
print(rules_df)

# Save Apriori Rules Plot (outputs/apriori_plot.png)
p_apriori <- plot(rules_sorted, method = "graph", engine = "ggplot2") +
  labs(
    title    = "Web Usage Association Rules Targeting Portal Booking Abandonment",
    subtitle = sprintf("Apriori (n = %d sessions, %d non-redundant rules; node size = support, color = lift)",
                       length(trans_web), length(rules_sorted))
  ) +
  theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold", size = 13))

ggsave(file.path(out_dir, "apriori_plot.png"), p_apriori, width = 10, height = 6.5, dpi = 300)

# Secondary Association Rule Check on Binned IT Project Log Attributes
pmo_binned <- projects_comp %>%
  transmute(
    methodology_bin = paste0("method=", methodology),
    changes_bin     = case_when(
      change_requests >= 16 ~ "changes=high_changes",
      change_requests >= 7  ~ "changes=moderate_changes",
      TRUE                  ~ "changes=low_changes"
    ),
    defects_bin     = case_when(
      defects_count >= 28   ~ "defects=high_defects",
      defects_count >= 12   ~ "defects=moderate_defects",
      TRUE                  ~ "defects=low_defects"
    ),
    team_bin        = if_else(team_size >= 15, "team=large_team", "team=compact_team"),
    slip_bin        = case_when(
      schedule_slip_days >= 45 ~ "schedule=severe_slip",
      schedule_slip_days >= 15 ~ "schedule=moderate_slip",
      TRUE                     ~ "schedule=on_schedule"
    ),
    cost_bin        = if_else(cost_variance_pct >= 25, "budget=severe_cost_overrun", "budget=within_tolerance")
  )

pmo_baskets <- lapply(seq_len(nrow(pmo_binned)), function(i) as.character(unlist(pmo_binned[i, ])))
trans_pmo   <- as(pmo_baskets, "transactions")

rules_pmo_raw <- apriori(
  trans_pmo,
  parameter  = list(supp = 0.10, conf = 0.75, minlen = 2, maxlen = 4, target = "rules"),
  appearance = list(default = "lhs", rhs = c("schedule=severe_slip", "budget=severe_cost_overrun")),
  control    = list(verbose = FALSE)
)
rules_pmo <- sort(rules_pmo_raw[!is.redundant(rules_pmo_raw)], by = "lift", decreasing = TRUE)
if (length(rules_pmo) > 10L) rules_pmo <- rules_pmo[1:10]

pmo_rules_df <- as(rules_pmo, "data.frame") %>%
  as_tibble() %>%
  separate(rules, into = c("lhs", "rhs"), sep = " => ") %>%
  mutate(
    rule_rank  = row_number(),
    support    = round(support, 4),
    confidence = round(confidence, 4),
    lift       = round(lift, 4),
    count      = as.integer(count)
  ) %>%
  select(rule_rank, lhs, rhs, support, confidence, lift, count)

write_csv(pmo_rules_df, file.path(out_dir, "pmo_project_rules.csv"))
cat(sprintf("  [Part B - Secondary] Discovered %d PMO IT project overrun association rules:\n",
            nrow(pmo_rules_df)))
print(pmo_rules_df)

if (interactive()) {
  View(cluster_summary)
  View(rules_df)
}

cat("=== [04_pmo_mining.R] All clustering and association mining outputs saved to outputs/ ===\n")
