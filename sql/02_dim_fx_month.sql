-- Constant-currency layer. PREREQUISITE: load the ECB monthly rates first
--   python scripts/load_fx.py            -> seeds/seed_fx_rates.csv
--   bq load --location=US --source_format=CSV --skip_leading_rows=1 --replace \
--     unit_econ.seed_fx_rates seeds/seed_fx_rates.csv month:DATE,eur_per_usd:FLOAT64,source:STRING
--
-- The dataset is in USD (assumed). Reporting currency is EUR. Three views of every money value:
--   USD           : as in the dataset
--   EUR_ACTUAL    : converted at the monthly average rate of the month the money moved
--   EUR_CONSTANT  : converted at ONE fixed base-period rate (average of the base window in params)
-- FX effect = EUR_ACTUAL - EUR_CONSTANT.

CREATE OR REPLACE TABLE unit_econ.dim_fx_month AS
WITH p AS (SELECT * FROM unit_econ.params)

, months AS (
  SELECT m AS month
  FROM p, UNNEST(GENERATE_DATE_ARRAY(
         (SELECT DATE_TRUNC(MIN(DATE(created_at)), MONTH) FROM unit_econ.stg_order_items),
         p.last_full_month, INTERVAL 1 MONTH)) AS m
)

, joined AS (
  SELECT mo.month, f.eur_per_usd AS rate_raw, f.source
  FROM months mo
  LEFT JOIN unit_econ.seed_fx_rates f ON f.month = mo.month
)

, filled AS (
  SELECT
    month, rate_raw, source,
    LAST_VALUE(rate_raw IGNORE NULLS) OVER (
      ORDER BY month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS eur_per_usd_actual
  FROM joined
)

, base AS (
  SELECT AVG(f.eur_per_usd_actual) AS eur_per_usd_constant
  FROM filled f, p
  WHERE f.month BETWEEN p.fx_base_start AND p.fx_base_end
)

SELECT
  f.month,
  f.eur_per_usd_actual,
  b.eur_per_usd_constant,
  SAFE_DIVIDE(f.eur_per_usd_actual, b.eur_per_usd_constant) - 1 AS fx_effect_pct,
  f.rate_raw IS NULL                                            AS is_forward_filled,
  COALESCE(f.source, 'FORWARD_FILL')                            AS source
FROM filled f CROSS JOIN base b;

-- Small helper table: drives the currency slicer in Power BI and the conversion in SQL.
CREATE OR REPLACE TABLE unit_econ.dim_currency_view AS
SELECT * FROM UNNEST([
  STRUCT('USD'          AS currency_view, 'USD (source currency)'                      AS label, 1 AS sort_order),
  STRUCT('EUR_CONSTANT',                  'EUR, constant currency (fixed base rate)',           2),
  STRUCT('EUR_ACTUAL',                    'EUR, actual monthly rates',                          3)
]);