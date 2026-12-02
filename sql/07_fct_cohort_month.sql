-- Grain: cohort_month x acquisition_channel x months_since_acq (0..horizon), in USD, ADDITIVE.
-- A spine guarantees one row per cell, including months with zero activity,
-- but only for calendar months that are fully observed (<= last_full_month).
-- Acquisition cost is booked on the m = 0 row (month of acquisition).

CREATE OR REPLACE TABLE unit_econ.fct_cohort_month AS
WITH p AS (SELECT * FROM unit_econ.params)

, cohorts AS (
  SELECT c.cohort_month, c.acquisition_channel, COUNT(*) AS cohort_size
  FROM unit_econ.dim_customer c CROSS JOIN p
  WHERE c.cohort_month IS NOT NULL
    AND c.cohort_month <= p.last_full_month
  GROUP BY 1, 2
)

,spine AS (
  SELECT
    co.cohort_month, co.acquisition_channel, co.cohort_size,
    m AS months_since_acq,
    DATE_ADD(co.cohort_month, INTERVAL m MONTH) AS calendar_month
  FROM cohorts co CROSS JOIN p, UNNEST(GENERATE_ARRAY(0, p.ltv_horizon_months)) AS m
  WHERE DATE_ADD(co.cohort_month, INTERVAL m MONTH) <= p.last_full_month
)

, activity AS (
  SELECT
    c.cohort_month, c.acquisition_channel,
    DATE_DIFF(e.order_month, c.cohort_month, MONTH) AS months_since_acq,
    COUNT(DISTINCT e.user_id)   AS active_customers,
    COUNT(DISTINCT e.order_id)  AS orders,
    COUNT(*)                    AS items,
    COUNTIF(e.is_returned)      AS returned_items,
    SUM(e.gross_revenue)        AS gross_revenue,
    SUM(e.net_revenue)          AS net_revenue,
    SUM(e.cogs)                 AS cogs,
    SUM(e.cogs_recovered)       AS cogs_recovered,
    SUM(e.payment_fee)          AS payment_fee,
    SUM(e.shipping_cost)        AS shipping_cost,
    SUM(e.packaging_cost)       AS packaging_cost,
    SUM(e.return_cost)          AS return_cost,
    SUM(e.cm2)                  AS cm2
  FROM unit_econ.fct_order_items_economics e
  JOIN unit_econ.dim_customer c ON c.user_id = e.user_id
  WHERE c.cohort_month IS NOT NULL
  GROUP BY 1, 2, 3
)

SELECT
  s.cohort_month, s.acquisition_channel, s.months_since_acq, s.calendar_month, s.cohort_size,
  IFNULL(a.active_customers, 0)  AS active_customers,
  IFNULL(a.orders, 0)            AS orders,
  IFNULL(a.items, 0)             AS items,
  IFNULL(a.returned_items, 0)    AS returned_items,
  IFNULL(a.gross_revenue, 0)     AS gross_revenue,
  IFNULL(a.net_revenue, 0)       AS net_revenue,
  IFNULL(a.cogs, 0)              AS cogs,
  IFNULL(a.cogs_recovered, 0)    AS cogs_recovered,
  IFNULL(a.payment_fee, 0)       AS payment_fee,
  IFNULL(a.shipping_cost, 0)     AS shipping_cost,
  IFNULL(a.packaging_cost, 0)    AS packaging_cost,
  IFNULL(a.return_cost, 0)       AS return_cost,
  IFNULL(a.cm2, 0)               AS cm2,
  IF(s.months_since_acq = 0, IFNULL(ms.total_acquisition_cost, 0), 0) AS acquisition_cost
FROM spine s
LEFT JOIN activity a
  ON a.cohort_month = s.cohort_month
  AND a.acquisition_channel = s.acquisition_channel
  AND a.months_since_acq = s.months_since_acq
LEFT JOIN unit_econ.fct_marketing_spend ms
  ON ms.month = s.cohort_month
  AND ms.acquisition_channel = s.acquisition_channel;