-- =============================================================================
-- ITEC 400 Assignment II — Team 1 (Emirates Drive Motors EDW & PMO Analytics)
-- File: sql/01_schema_ddl.sql
-- Target DBMS: PostgreSQL 19.0 (database: emirates_drive_edw)
-- Architecture: Multi-layer (oltp, staging, dw) Fact Constellation Schema
-- =============================================================================

BEGIN;

DROP SCHEMA IF EXISTS dw CASCADE;
DROP SCHEMA IF EXISTS staging CASCADE;
DROP SCHEMA IF EXISTS oltp CASCADE;

CREATE SCHEMA oltp;
CREATE SCHEMA staging;
CREATE SCHEMA dw;

-- =============================================================================
-- 1. OLTP SOURCE MIRROR SCHEMA
-- =============================================================================
CREATE TABLE oltp.vehicle_sales (
    oltp_row_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    invoice_no      VARCHAR(40),
    sale_date       VARCHAR(30),
    vin             VARCHAR(40),
    model_code      VARCHAR(40),
    customer_id     VARCHAR(40),
    dealer_code     VARCHAR(60),
    channel_code    VARCHAR(40),
    units_sold      INTEGER,
    list_price_aed  NUMERIC(14,2),
    discount_aed    NUMERIC(14,2),
    cogs_aed        NUMERIC(14,2),
    updated_at      TIMESTAMP
);

-- =============================================================================
-- 2. STAGING, AUDIT / REJECT LOG & CANONICAL LOOKUP TABLES
-- =============================================================================
CREATE TABLE staging.etl_reject_log (
    reject_id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_name       VARCHAR(60)  NOT NULL,
    record_identifier VARCHAR(120),
    reject_reason     VARCHAR(255) NOT NULL,
    raw_payload       TEXT,
    rejected_at       TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE staging.map_dealer_codes (
    raw_code            VARCHAR(60)  PRIMARY KEY,
    canonical_dealer_bk VARCHAR(20)  NOT NULL,
    branch_name         VARCHAR(100) NOT NULL,
    city                VARCHAR(50)  NOT NULL,
    region              VARCHAR(50)  NOT NULL,
    country             VARCHAR(50)  NOT NULL DEFAULT 'UAE'
);

-- Seed canonical dealer codes and messy operational aliases (stored UPPER/TRIMMED)
INSERT INTO staging.map_dealer_codes (raw_code, canonical_dealer_bk, branch_name, city, region, country) VALUES
    ('EDM-DXB-01',       'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),
    ('DXB-01',           'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),
    ('DUBAI BRANCH',     'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),
    ('DXB',              'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),
    ('DUBAI BR',         'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),
    ('DXB_SZR',          'EDM-DXB-01', 'Sheikh Zayed Road Flagship',     'Dubai',          'Dubai',             'UAE'),

    ('EDM-DXB-02',       'EDM-DXB-02', 'Deira City Showroom',            'Dubai',          'Dubai',             'UAE'),
    ('DXB-02',           'EDM-DXB-02', 'Deira City Showroom',            'Dubai',          'Dubai',             'UAE'),
    ('DEIRA BRANCH',     'EDM-DXB-02', 'Deira City Showroom',            'Dubai',          'Dubai',             'UAE'),
    ('DEIRA BR',         'EDM-DXB-02', 'Deira City Showroom',            'Dubai',          'Dubai',             'UAE'),
    ('DXB_DEIRA',        'EDM-DXB-02', 'Deira City Showroom',            'Dubai',          'Dubai',             'UAE'),

    ('EDM-AUH-01',       'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),
    ('AUH-01',           'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),
    ('ABU DHABI BRANCH', 'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),
    ('AUH',              'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),
    ('ABU DHABI BR',     'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),
    ('AUH_CORNICHE',     'EDM-AUH-01', 'Abu Dhabi Corniche Hub',         'Abu Dhabi',      'Abu Dhabi',         'UAE'),

    ('EDM-AUH-02',       'EDM-AUH-02', 'Al Ain Oasis Motors',            'Al Ain',         'Abu Dhabi',         'UAE'),
    ('AAN-01',           'EDM-AUH-02', 'Al Ain Oasis Motors',            'Al Ain',         'Abu Dhabi',         'UAE'),
    ('AL AIN BRANCH',    'EDM-AUH-02', 'Al Ain Oasis Motors',            'Al Ain',         'Abu Dhabi',         'UAE'),
    ('AL AIN BR',        'EDM-AUH-02', 'Al Ain Oasis Motors',            'Al Ain',         'Abu Dhabi',         'UAE'),
    ('AUH_ALAIN',        'EDM-AUH-02', 'Al Ain Oasis Motors',            'Al Ain',         'Abu Dhabi',         'UAE'),

    ('EDM-NTH-01',       'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),
    ('SHJ-01',           'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),
    ('SHARJAH BRANCH',   'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),
    ('SHJ',              'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),
    ('SHARJAH BR',       'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),
    ('SHJ_IND',          'EDM-NTH-01', 'Sharjah Industrial Auto Center', 'Sharjah',        'Northern Emirates', 'UAE'),

    ('EDM-NTH-02',       'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE'),
    ('RAK-01',           'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE'),
    ('RAK BRANCH',       'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE'),
    ('RAK',              'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE'),
    ('RAK MOTORS',       'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE'),
    ('RAK BR',           'EDM-NTH-02', 'Ras Al Khaimah Coastal Motors',  'Ras Al Khaimah', 'Northern Emirates', 'UAE');

-- Raw & Cleaned Staging Tables populated by 02_etl_pipeline.R
CREATE TABLE staging.stg_branch_records_raw (
    sheet_name     VARCHAR(40),
    invoice_no     TEXT,
    sale_date      TEXT,
    vin            TEXT,
    model_code     TEXT,
    customer_id    TEXT,
    dealer_code    TEXT,
    channel_code   TEXT,
    units_sold     INTEGER,
    currency       TEXT,
    list_price_raw TEXT,
    discount_raw   TEXT,
    cogs_raw       TEXT,
    odometer_miles NUMERIC(12,2)
);

CREATE TABLE staging.stg_api_customers_vehicles_raw (
    customer_id  TEXT,
    customer_name TEXT,
    age_band     TEXT,
    segment      TEXT,
    city         TEXT,
    loyalty_tier TEXT,
    vin          TEXT,
    model_code   TEXT,
    make         TEXT,
    model        TEXT,
    trim         TEXT,
    category     TEXT,
    fuel_type    TEXT,
    engine_cc    INTEGER,
    warranty_yrs INTEGER,
    updated_at   TIMESTAMP
);

CREATE TABLE staging.stg_web_clickstream_raw (
    line_no     INTEGER,
    ip_address  TEXT,
    hit_ts      TIMESTAMP,
    url_path    TEXT,
    http_status INTEGER,
    bytes_sent  INTEGER,
    session_id  TEXT,
    user_agent  TEXT
);

CREATE TABLE staging.stg_it_projects_raw (
    project_id       TEXT,
    project_name     TEXT,
    category         TEXT,
    methodology      TEXT,
    dealer_code      TEXT,
    start_date       TEXT,
    planned_end_date TEXT,
    actual_end_date  TEXT,
    budget_aed       NUMERIC(14,2),
    actual_cost_aed  NUMERIC(14,2),
    team_size        INTEGER,
    change_requests  INTEGER,
    defects_count    INTEGER,
    status           TEXT
);

-- Consolidated, deduplicated, standardized sales staging table (used for reconciliation)
CREATE TABLE staging.stg_sales_clean (
    invoice_no          VARCHAR(30)   NOT NULL,
    vin                 VARCHAR(30)   NOT NULL,
    sale_date           DATE          NOT NULL,
    model_code          VARCHAR(40)   NOT NULL,
    customer_bk         VARCHAR(30)   NOT NULL,
    canonical_dealer_bk VARCHAR(20)   NOT NULL,
    channel_bk          VARCHAR(30)   NOT NULL,
    units_sold          INTEGER       NOT NULL,
    list_price_aed      NUMERIC(14,2) NOT NULL,
    discount_aed        NUMERIC(14,2) NOT NULL,
    net_revenue_aed     NUMERIC(14,2) NOT NULL,
    cogs_aed            NUMERIC(14,2) NOT NULL,
    gross_profit_aed    NUMERIC(14,2) NOT NULL,
    vat_5pct_aed        NUMERIC(14,2) NOT NULL,
    odometer_km         NUMERIC(10,2) NOT NULL DEFAULT 0,
    source_system       VARCHAR(30)   NOT NULL,
    PRIMARY KEY (invoice_no, vin)
);

CREATE TABLE staging.stg_web_sessions_clean (
    session_id             VARCHAR(30) PRIMARY KEY,
    ip_address             VARCHAR(45) NOT NULL,
    session_start          TIMESTAMP   NOT NULL,
    session_end            TIMESTAMP   NOT NULL,
    total_hits             INTEGER     NOT NULL,
    unique_pages           INTEGER     NOT NULL,
    session_abandoned_flag BOOLEAN     NOT NULL,
    page_sequence          TEXT        NOT NULL
);

-- =============================================================================
-- 3. ENTERPRISE DATA WAREHOUSE (dw) — FACT CONSTELLATION SCHEMA
-- =============================================================================

-- 3.1 Conformed Date Dimension (Smart Integer SK YYYYMMDD; Hierarchy: Day -> Month -> Quarter -> Year)
CREATE TABLE dw.dim_date (
    date_sk     INTEGER     PRIMARY KEY,
    full_date   DATE        UNIQUE,
    day         SMALLINT    NOT NULL CHECK (date_sk = -1 OR (day BETWEEN 1 AND 31)),
    month       SMALLINT    NOT NULL CHECK (date_sk = -1 OR (month BETWEEN 1 AND 12)),
    month_name  VARCHAR(15) NOT NULL,
    quarter     SMALLINT    NOT NULL CHECK (date_sk = -1 OR (quarter BETWEEN 1 AND 4)),
    year        SMALLINT    NOT NULL CHECK (date_sk = -1 OR (year BETWEEN 2000 AND 2100)),
    is_weekend  BOOLEAN     NOT NULL
);

-- 3.2 Conformed Dealer Dimension (SCD Type 1; Hierarchy: Branch -> City -> Region -> Country)
CREATE TABLE dw.dim_dealer (
    dealer_sk   INTEGER GENERATED BY DEFAULT AS IDENTITY (START WITH 1 INCREMENT BY 1) PRIMARY KEY,
    dealer_bk   VARCHAR(20)  NOT NULL UNIQUE,
    branch_name VARCHAR(100) NOT NULL,
    city        VARCHAR(50)  NOT NULL,
    region      VARCHAR(50)  NOT NULL,
    country     VARCHAR(50)  NOT NULL
);

-- 3.3 Vehicle Dimension (SCD Type 1; Hierarchy: Trim -> Model -> Make -> Category)
CREATE TABLE dw.dim_vehicle (
    vehicle_sk    INTEGER GENERATED BY DEFAULT AS IDENTITY (START WITH 1 INCREMENT BY 1) PRIMARY KEY,
    vin_model_bk  VARCHAR(40)  NOT NULL UNIQUE,
    make          VARCHAR(50)  NOT NULL,
    model         VARCHAR(60)  NOT NULL,
    trim          VARCHAR(50)  NOT NULL,
    category      VARCHAR(40)  NOT NULL,
    fuel_type     VARCHAR(30)  NOT NULL,
    engine_liters NUMERIC(4,2) NOT NULL CHECK (engine_liters >= 0),
    warranty_yrs  INTEGER      NOT NULL CHECK (warranty_yrs >= 0)
);

-- 3.4 Customer Dimension (SCD Type 2; tracks historical city relocations & loyalty tier changes)
CREATE TABLE dw.dim_customer (
    customer_sk    INTEGER GENERATED BY DEFAULT AS IDENTITY (START WITH 1 INCREMENT BY 1) PRIMARY KEY,
    customer_bk    VARCHAR(30)  NOT NULL,
    customer_name  VARCHAR(100) NOT NULL DEFAULT 'Unknown',
    city           VARCHAR(50)  NOT NULL,
    age_band       VARCHAR(20)  NOT NULL,
    segment        VARCHAR(30)  NOT NULL,
    loyalty_tier   VARCHAR(30)  NOT NULL,
    effective_from DATE         NOT NULL,
    effective_to   DATE         NOT NULL,
    is_current     BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_customer_dates CHECK (effective_to >= effective_from)
);

CREATE UNIQUE INDEX uq_dim_customer_current
    ON dw.dim_customer (customer_bk)
    WHERE is_current = TRUE;

CREATE INDEX idx_dim_customer_bk_window
    ON dw.dim_customer (customer_bk, effective_from, effective_to);

-- 3.5 Sales Channel Dimension (SCD Type 1; Hierarchy: Sub-Channel -> Channel Type)
CREATE TABLE dw.dim_channel (
    channel_sk   INTEGER GENERATED BY DEFAULT AS IDENTITY (START WITH 1 INCREMENT BY 1) PRIMARY KEY,
    channel_bk   VARCHAR(30) NOT NULL UNIQUE,
    sub_channel  VARCHAR(60) NOT NULL,
    channel_type VARCHAR(40) NOT NULL
);

-- 3.6 IT Project Dimension (SCD Type 1; Hierarchy: Project -> Category / Methodology)
CREATE TABLE dw.dim_project (
    project_sk   INTEGER GENERATED BY DEFAULT AS IDENTITY (START WITH 1 INCREMENT BY 1) PRIMARY KEY,
    project_id   VARCHAR(30)  NOT NULL UNIQUE,
    project_name VARCHAR(120) NOT NULL,
    category     VARCHAR(50)  NOT NULL,
    methodology  VARCHAR(30)  NOT NULL,
    status       VARCHAR(30)  NOT NULL
);

-- =============================================================================
-- 4. SEED SURROGATE KEY -1 ('Unknown') IN EVERY DIMENSION + CALENDAR DATES
-- =============================================================================
INSERT INTO dw.dim_date (date_sk, full_date, day, month, month_name, quarter, year, is_weekend)
VALUES (-1, NULL, 0, 0, 'Unknown', 0, 0, FALSE);

-- Populate UAE Calendar 2023-01-01 to 2027-12-31 (UAE Weekend = Saturday & Sunday, ISODOW 6 & 7)
INSERT INTO dw.dim_date (date_sk, full_date, day, month, month_name, quarter, year, is_weekend)
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INTEGER            AS date_sk,
    d::DATE                                    AS full_date,
    EXTRACT(DAY FROM d)::SMALLINT              AS day,
    EXTRACT(MONTH FROM d)::SMALLINT            AS month,
    TRIM(TO_CHAR(d, 'Month'))                  AS month_name,
    EXTRACT(QUARTER FROM d)::SMALLINT          AS quarter,
    EXTRACT(YEAR FROM d)::SMALLINT             AS year,
    (EXTRACT(ISODOW FROM d) IN (6, 7))         AS is_weekend
FROM generate_series(DATE '2023-01-01', DATE '2027-12-31', INTERVAL '1 day') AS gs(d);

INSERT INTO dw.dim_dealer (dealer_sk, dealer_bk, branch_name, city, region, country)
VALUES (-1, 'UNKNOWN', 'Unknown Branch', 'Unknown', 'Unknown', 'Unknown');

INSERT INTO dw.dim_vehicle (vehicle_sk, vin_model_bk, make, model, trim, category, fuel_type, engine_liters, warranty_yrs)
VALUES (-1, 'UNKNOWN', 'Unknown', 'Unknown', 'Unknown', 'Unknown', 'Unknown', 0.00, 0);

INSERT INTO dw.dim_customer (customer_sk, customer_bk, customer_name, city, age_band, segment, loyalty_tier, effective_from, effective_to, is_current)
VALUES (-1, 'UNKNOWN', 'Unknown Customer', 'Unknown', 'Unknown', 'Unknown', 'Unknown', DATE '1900-01-01', DATE '9999-12-31', TRUE);

INSERT INTO dw.dim_channel (channel_sk, channel_bk, sub_channel, channel_type)
VALUES (-1, 'UNKNOWN', 'Unknown', 'Unknown');

INSERT INTO dw.dim_project (project_sk, project_id, project_name, category, methodology, status)
VALUES (-1, 'UNKNOWN', 'Unknown Project', 'Unknown', 'Unknown', 'Unknown');

-- =============================================================================
-- 5. FACT TABLES (FACT CONSTELLATION / GALAXY SCHEMA)
-- =============================================================================

-- 5.1 Fact Table 1: Vehicle Sales (Grain: 1 vehicle unit per invoice line)
CREATE TABLE dw.fact_vehicle_sales (
    sales_fact_sk    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    invoice_no       VARCHAR(30)   NOT NULL,
    vin              VARCHAR(30)   NOT NULL,
    sale_date_sk     INTEGER       NOT NULL REFERENCES dw.dim_date(date_sk),
    dealer_sk        INTEGER       NOT NULL REFERENCES dw.dim_dealer(dealer_sk),
    vehicle_sk       INTEGER       NOT NULL REFERENCES dw.dim_vehicle(vehicle_sk),
    customer_sk      INTEGER       NOT NULL REFERENCES dw.dim_customer(customer_sk),
    channel_sk       INTEGER       NOT NULL REFERENCES dw.dim_channel(channel_sk),
    units_sold       INTEGER       NOT NULL CHECK (units_sold > 0),
    list_price_aed   NUMERIC(14,2) NOT NULL CHECK (list_price_aed > 0),
    discount_aed     NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (discount_aed >= 0 AND discount_aed <= list_price_aed * units_sold),
    net_revenue_aed  NUMERIC(14,2) NOT NULL CHECK (net_revenue_aed >= 0),
    cogs_aed         NUMERIC(14,2) NOT NULL CHECK (cogs_aed >= 0),
    gross_profit_aed NUMERIC(14,2) NOT NULL,
    vat_5pct_aed     NUMERIC(14,2) NOT NULL CHECK (vat_5pct_aed >= 0),
    odometer_km      NUMERIC(10,2) NOT NULL DEFAULT 0 CHECK (odometer_km >= 0),
    source_system    VARCHAR(30)   NOT NULL,
    CONSTRAINT uq_fact_vehicle_sales_grain UNIQUE (invoice_no, vin)
);

CREATE INDEX idx_fvs_sale_date_sk ON dw.fact_vehicle_sales (sale_date_sk);
CREATE INDEX idx_fvs_dealer_sk    ON dw.fact_vehicle_sales (dealer_sk);
CREATE INDEX idx_fvs_vehicle_sk   ON dw.fact_vehicle_sales (vehicle_sk);
CREATE INDEX idx_fvs_customer_sk  ON dw.fact_vehicle_sales (customer_sk);
CREATE INDEX idx_fvs_channel_sk   ON dw.fact_vehicle_sales (channel_sk);

-- 5.2 Fact Table 2: IT Projects (Grain: 1 IT project)
CREATE TABLE dw.fact_it_projects (
    project_fact_sk    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    start_date_sk      INTEGER       NOT NULL REFERENCES dw.dim_date(date_sk),
    end_date_sk        INTEGER       NOT NULL REFERENCES dw.dim_date(date_sk),
    dealer_sk          INTEGER       NOT NULL REFERENCES dw.dim_dealer(dealer_sk),
    project_sk         INTEGER       NOT NULL UNIQUE REFERENCES dw.dim_project(project_sk),
    budget_aed         NUMERIC(14,2) NOT NULL CHECK (budget_aed > 0),
    actual_cost_aed    NUMERIC(14,2) NOT NULL CHECK (actual_cost_aed >= 0),
    cost_variance_aed  NUMERIC(14,2) NOT NULL,
    planned_days       INTEGER       NOT NULL CHECK (planned_days > 0),
    actual_days        INTEGER       CHECK (actual_days IS NULL OR actual_days > 0),
    schedule_slip_days INTEGER,
    team_size          INTEGER       NOT NULL CHECK (team_size > 0),
    change_requests    INTEGER       NOT NULL DEFAULT 0 CHECK (change_requests >= 0),
    defects_count      INTEGER       NOT NULL DEFAULT 0 CHECK (defects_count >= 0)
);

CREATE INDEX idx_fitp_start_date_sk ON dw.fact_it_projects (start_date_sk);
CREATE INDEX idx_fitp_end_date_sk   ON dw.fact_it_projects (end_date_sk);
CREATE INDEX idx_fitp_dealer_sk     ON dw.fact_it_projects (dealer_sk);
CREATE INDEX idx_fitp_project_sk    ON dw.fact_it_projects (project_sk);

COMMIT;
