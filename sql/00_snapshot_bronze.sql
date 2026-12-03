-- Creates the dataset, the run parameters and a frozen snapshot of the source tables.
-- Run in BigQuery with location = US (the public dataset lives in US).

CREATE SCHEMA IF NOT EXISTS unit_econ OPTIONS (location = 'US');

-- ---------------------------------------------------------------------------
-- params: one row. as_of_date is derived from the data, not from CURRENT_DATE().
-- ---------------------------------------------------------------------------
CREATE OR REPLACE TABLE unit_econ.params AS
WITH d AS (
  SELECT DATE(MAX(created_at)) AS as_of_date
  FROM `bigquery-public-data.thelook_ecommerce.order_items`
)

, lm AS (
  SELECT
    as_of_date,
    -- the month of as_of_date is only used if the data ends on the last day of that month
    IF(as_of_date = LAST_DAY(as_of_date, MONTH),
       DATE_TRUNC(as_of_date, MONTH),
       DATE_SUB(DATE_TRUNC(as_of_date, MONTH), INTERVAL 1 MONTH)) AS last_full_month
  FROM d
)

SELECT
  as_of_date,
  last_full_month,
  12                                             AS ltv_horizon_months,
  'USD'                                          AS source_currency,
  'EUR'                                          AS reporting_currency,
  -- constant-currency base period = the 12 full months before the cut-off
  DATE_SUB(last_full_month, INTERVAL 11 MONTH)   AS fx_base_start,
  last_full_month                                AS fx_base_end,
  -- status thresholds (see README, section 4)
  5.0 AS scale_ratio,   3.0 AS healthy_ratio,   2.0 AS watch_ratio,
  3   AS scale_payback, 6   AS healthy_payback, 12  AS watch_payback
FROM lm;

-- ---------------------------------------------------------------------------
-- Bronze: frozen copies (column names unchanged where possible)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE TABLE unit_econ.stg_users AS
SELECT id, traffic_source, country, state, gender, age, created_at
FROM `bigquery-public-data.thelook_ecommerce.users`;

CREATE OR REPLACE TABLE unit_econ.stg_orders AS
SELECT order_id, user_id, status, created_at, num_of_item
FROM `bigquery-public-data.thelook_ecommerce.orders`;

CREATE OR REPLACE TABLE unit_econ.stg_order_items AS
SELECT id, order_id, user_id, product_id, status,
       created_at, shipped_at, delivered_at, returned_at, sale_price
FROM `bigquery-public-data.thelook_ecommerce.order_items`;

CREATE OR REPLACE TABLE unit_econ.stg_products AS
SELECT id, cost, category, brand, department, retail_price, distribution_center_id
FROM `bigquery-public-data.thelook_ecommerce.products`;
-- updated
