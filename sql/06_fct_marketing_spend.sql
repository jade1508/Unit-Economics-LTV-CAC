-- SIMULATED acquisition spend per month x channel (USD). Deterministic: the noise is a hash of
-- (channel, month, seed), so every run gives the same numbers.
--
-- total_acquisition_cost = new_customers x simulated_cpa  +  first-order promo cost
-- The promo is treated as a marketing cost on top of the dataset price (dataset prices = list prices).

CREATE OR REPLACE TABLE unit_econ.fct_marketing_spend AS
WITH p AS (SELECT last_full_month FROM unit_econ.params)

, months AS (
  SELECT m AS month
  FROM p, UNNEST(GENERATE_DATE_ARRAY(
         (SELECT MIN(cohort_month) FROM unit_econ.dim_customer),
         p.last_full_month, INTERVAL 1 MONTH)) AS m
)

, grid AS (
  SELECT
    mo.month,
    s.traffic_source AS acquisition_channel,
    s.base_cpa, s.cpa_volatility_pct, s.first_order_discount_pct,
    -- creates a deterministic pseudo-random number (noise) in [-1, 1], offering realistic-looking month-to-month variation without sacrificing reproducibility
    (MOD(ABS(FARM_FINGERPRINT(CONCAT(s.traffic_source, '|', CAST(mo.month AS STRING), '|', CAST(s.random_seed AS STRING)))), 10001) / 10000.0 - 0.5) * 2 AS noise
  FROM months mo CROSS JOIN unit_econ.seed_channel_cpa s
)

, new_cust AS (
  SELECT cohort_month AS month, acquisition_channel, COUNT(*) AS new_customers
  FROM unit_econ.dim_customer
  WHERE cohort_month IS NOT NULL
  GROUP BY 1, 2
)

, first_rev AS (
  SELECT c.cohort_month AS month, c.acquisition_channel, SUM(o.gross_revenue) AS first_order_gross_revenue
  FROM unit_econ.fct_orders o
  JOIN unit_econ.dim_customer c ON c.user_id = o.user_id
  WHERE o.is_first_order
  GROUP BY 1, 2
)

, spend AS (
  SELECT
    g.month, g.acquisition_channel,
    IFNULL(n.new_customers, 0)                          AS new_customers,
    ROUND(g.base_cpa * (1 + g.noise * g.cpa_volatility_pct), 2) AS simulated_cpa,
    IFNULL(f.first_order_gross_revenue, 0) * g.first_order_discount_pct AS discount_cost
  FROM grid g
  LEFT JOIN new_cust n ON n.month = g.month AND n.acquisition_channel = g.acquisition_channel
  LEFT JOIN first_rev f ON f.month = g.month AND f.acquisition_channel = g.acquisition_channel
)

SELECT
  month, acquisition_channel, new_customers, simulated_cpa,
  new_customers * simulated_cpa                         AS acquisition_spend,
  discount_cost,
  new_customers * simulated_cpa + discount_cost         AS total_acquisition_cost
FROM spend;