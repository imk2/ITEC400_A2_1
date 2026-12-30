# ITEC 400 Assignment II — Enterprise Data Warehouse & PMO Data Mining Prototype

**Organisation:** Emirates Drive Motors (UAE Multi-Branch Automotive Sales & Service Network)  
**Institution:** Amity University Dubai — Fall 2026 (Evening Section)  
**Course:** ITEC 400 — Data Warehousing and Mining  
**Instructor:** Dr. Archana Pandita  
**Team:** Team 1 | **Planned Repository:** `https://github.com/imk2/ITEC400_A2_1`  
**Turnitin Deadline:** January 8, 2027 at 5:48 PM *(Internal Team Freeze: January 6, 2027)*

---

## Team 1 Roles & Responsibilities

| Member Name | Student ID | Role | Primary Deliverables |
| :--- | :--- | :--- | :--- |
| **Ahmad Salem** | `AUD31057` | Lead Architect & Integration | Q1 Fact Constellation DDL (`sql/01_schema_ddl.sql`), PostgreSQL 19.0 administration, GitHub `imk2/ITEC400_A2_1` integration, Q4 |
| **Shamil Basheer** | `AUD31033` | ETL & BI / OLAP Lead | Q2 5-source R ETL pipeline (`etl_r/02_etl_pipeline.R`), Q3 OLAP cube & 5 operations (`sql/03_olap_cube.sql`), Power BI dashboard |
| **Hasan Alhassar** | `AUD33319` | Data Mining & Research Lead | Q5 2022–2026 scholarly review, Q6 PMO K-Means/Ward.D2 clustering & Apriori mining (`mining_r/04_pmo_mining.R`), APA 7th references |

---

## Project Directory Structure

```text
.
├── .gitignore                        # Excludes .env, .Rhistory, .RData, *.Rproj.user, temp files, zip
├── README.md                         # Reproducible setup, execution order, and Git workflow guide
├── data/
│   ├── raw/                          # 5 synthetic heterogeneous data sources (>= 500 rows each, seed=400)
│   │   ├── oltp_vehicle_sales.csv
│   │   ├── branch_records.xlsx
│   │   ├── customers_vehicles_api.json
│   │   ├── web_clickstream.log
│   │   └── it_project_log.csv
│   └── clean/                        # Standardized star-schema CSVs (Power BI & mining offline fallback)
├── sql/
│   ├── 01_schema_ddl.sql             # oltp, staging, dw Fact Constellation DDL + -1 SK seeds + constraints
│   ├── 03_olap_cube.sql              # dw.mv_sales_cube + 5 OLAP queries + 3-layer reconciliation audit
│   └── emirates_drive_edw.sql        # Full PostgreSQL 19.0 pg_dump export of populated warehouse
├── etl_r/
│   ├── 00_generate_data.R            # Deterministic synthetic generator (set.seed(400))
│   ├── 02_etl_pipeline.R             # 5-source extraction, cleansing, SCD-2 & transactional load
│   └── 03_export_olap_outputs.R      # Exports CSV outputs of all 5 OLAP queries & reconciliation
├── mining_r/
│   └── 04_pmo_mining.R               # K-Means + Ward.D2 PMO risk clustering & Apriori web/PMO rule mining
├── diagrams/
│   ├── q1_constellation_erd.mmd      # Mermaid Fact Constellation ERD (importable into draw.io)
│   └── q2_etl_pipeline.mmd           # Mermaid End-to-End ETL & Analytics Architecture diagram
├── powerbi/
│   └── POWER_BI_BUILD_GUIDE.md       # Step-by-step Windows 11 Power BI Desktop (.pbix) build instructions
├── screenshots/                      # Target folder for manual Power BI, draw.io, and GitHub captures
├── outputs/                          # Executed charts (PNG), metric CSVs, OLAP outputs, RESULTS_SUMMARY.md
└── report/
    └── ITEC400_A2_1_Draft.docx       # Formatted academic draft report (all 9 remit sections + APA 7th refs)
```

---

## Prerequisites & Environment Configuration

1. **PostgreSQL 19.0** running locally on `localhost:5432` with database `emirates_drive_edw` created:
   ```sql
   CREATE DATABASE emirates_drive_edw;
   ```
2. **R (>= 4.3) / RStudio** with required CRAN packages:
   ```r
   install.packages(c(
     "DBI", "RPostgres", "readxl", "openxlsx", "jsonlite",
     "readr", "dplyr", "tidyr", "lubridate", "stringr",
     "cluster", "factoextra", "ggplot2", "arules", "arulesViz"
   ))
   ```
3. **Database Credentials (`.env` — Never Commit to Git):**  
   Create a local `.env` file in the project root (ignored by `.gitignore`):
   ```ini
   PGHOST=localhost
   PGPORT=5432
   PGDATABASE=emirates_drive_edw
   PGUSER=postgres
   PGPASSWORD=your_local_postgres_password
   ```
   *(Alternatively, export `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, and `PGPASSWORD` directly in your shell environment.)*

---

## Exact Reproducible Execution Order

Run all commands from the project root directory in the following order:

```bash
# Step 1: Generate all 5 heterogeneous raw synthetic sources (set.seed(400))
Rscript etl_r/00_generate_data.R

# Step 2: Build oltp, staging, and dw Fact Constellation schemas in PostgreSQL 19.0
set -a && source .env && set +a
psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1 -f sql/01_schema_ddl.sql

# Step 3: Run the R ETL pipeline (cleansing, conversions, SCD-1/SCD-2, fact load, CSV audit)
Rscript etl_r/02_etl_pipeline.R

# Step 4: Build dw.mv_sales_cube and execute all 5 OLAP operations + 3-layer reconciliation
psql -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" -v ON_ERROR_STOP=1 -f sql/03_olap_cube.sql > outputs/olap_sql_console_output.txt
Rscript etl_r/03_export_olap_outputs.R

# Step 5: Run PMO Data Mining (K-Means + Ward.D2 clustering & Apriori association rule mining)
Rscript mining_r/04_pmo_mining.R

# Step 6: Export full PostgreSQL 19.0 database dump for submission packaging
pg_dump -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" --no-owner --no-privileges -f sql/emirates_drive_edw.sql
```

After running Steps 1–6, inspect `outputs/RESULTS_SUMMARY.md` for all verified audit counts, reconciliation figures, OLAP summaries, cluster silhouettes, and top Apriori rules, then follow `powerbi/POWER_BI_BUILD_GUIDE.md` on Windows 11 to build the `.pbix` dashboard.

---

## Git & GitHub Collaboration Workflow (`github.com/imk2/ITEC400_A2_1`)

Initialize the standalone repository directly inside this workspace root (verify `.env` is excluded via `git status` before staging):

```bash
# 1. Lead Architect (Ahmad Salem) initializes repo & pushes main baseline + Q1 schema branch
git init -b main
git remote add origin https://github.com/imk2/ITEC400_A2_1.git
git add .gitignore README.md
git commit -m "chore: initialize ITEC400_A2_1 project structure and gitignore"
git push -u origin main

# Feature Branch 1 — Schema & Architecture (Ahmad Salem - AUD31057)
git checkout -b feat/q1-schema-constellation
git add sql/01_schema_ddl.sql diagrams/q1_constellation_erd.mmd
git commit -m "feat(schema): implement PostgreSQL 19.0 Fact Constellation DDL and -1 SK seeds"
git push -u origin feat/q1-schema-constellation

# Feature Branch 2 — ETL Pipeline, OLAP Cube & Power BI Guide (Shamil Basheer - AUD31033)
git checkout main
git checkout -b feat/q2-q3-etl-olap
git add etl_r/ data/raw/ data/clean/ sql/03_olap_cube.sql diagrams/q2_etl_pipeline.mmd powerbi/
git commit -m "feat(etl-olap): add 5-source R ETL pipeline with SCD-2 customer load and 5 OLAP cube queries"
git push -u origin feat/q2-q3-etl-olap

# Feature Branch 3 — PMO Clustering & Apriori Web Mining (Hasan Alhassar - AUD33319)
git checkout main
git checkout -b feat/q5-q6-pmo-mining
git add mining_r/ outputs/ report/
git commit -m "feat(mining): add PMO K-Means/Ward.D2 clustering, Apriori web rules, and draft report"
git push -u origin feat/q5-q6-pmo-mining
```

Merge each feature branch into `main` via reviewed GitHub Pull Requests (`PR #1 -> PR #2 -> PR #3`), verifying zero revenue discrepancy in `outputs/olap_6_reconciliation.csv` before tagging `v1.0-submission`.
