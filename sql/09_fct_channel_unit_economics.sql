-- Two gold tables:
--   fct_channel_unit_economics : one row per currency_view x cohort_month x channel (incl. 'ALL')
--   fct_channel_scorecard      : one row per currency_view x channel (incl. 'ALL'), pooled over MATURE cohorts.
--                                Keeps additive totals and per-customer cost components (used by the what-if page).
-- Status rules are evaluated in order; thresholds live in params.

-- ---------------------------------------------------------------------------
-- 1) Cohort level
-- ---------------------------------------------------------------------------
CREATE OR REPLACE TABLE unit_econ.fct_channel_unit_economics AS
WITH p AS (SELECT * FROM unit_econ.params)

, m0 AS (
  SELECT currency_view, cohort_month, acquisition_channel, cohort_size AS new_customers,
         cac_per_customer AS cac, is_mature
  FROM unit_econ.fct_cohort_ltv
  WHERE months_since_acq = 0
)

, mh AS (
  SELECT l.*
  FROM unit_econ.fct_cohort_ltv l CROSS JOIN p
  WHERE l.months_since_acq = p.ltv_horizon_months
)

, pb AS (
  SELECT currency_view, cohort_month, acquisition_channel,
         MIN(IF(is_paid_back, months_since_acq, NULL)) AS payback_months
  FROM unit_econ.fct_cohort_ltv
  GROUP BY 1, 2, 3
)

, metrics AS (
  SELECT
    m0.currency_view, m0.cohort_month, m0.acquisition_channel, m0.is_mature,
    m0.new_customers, m0.cac,
    SAFE_DIVIDE(mh.cum_gross_revenue, mh.cum_orders)                       AS aov,
    SAFE_DIVIDE(mh.cum_net_revenue - mh.cum_cogs, mh.cum_net_revenue)      AS cm1_pct,
    SAFE_DIVIDE(mh.cum_cm2, mh.cum_net_revenue)                            AS cm2_pct,
    SAFE_DIVIDE(mh.cum_returned_items, mh.cum_items)                       AS return_rate,
    mh.cum_cm2_per_customer                                                AS ltv_12m_cm2,
    SAFE_DIVIDE(mh.cum_cm2_per_customer, m0.cac)                           AS ltv_cac_ratio,
    pb.payback_months
  FROM m0
  LEFT JOIN mh ON mh.currency_view = m0.currency_view AND mh.cohort_month = m0.cohort_month
              AND mh.acquisition_channel = m0.acquisition_channel
  LEFT JOIN pb ON pb.currency_view = m0.currency_view AND pb.cohort_month = m0.cohort_month
              AND pb.acquisition_channel = m0.acquisition_channel
)

SELECT
  x.*,
  CASE
    WHEN NOT x.is_mature                                  THEN 'IMMATURE'
    WHEN x.ltv_cac_ratio IS NULL                          THEN 'N/A'
    WHEN x.ltv_cac_ratio < p.watch_ratio
      OR x.payback_months IS NULL
      OR x.payback_months > p.watch_payback               THEN 'LOSS_MAKING'
    WHEN x.ltv_cac_ratio > p.scale_ratio
     AND x.payback_months <= p.scale_payback              THEN 'SCALE'
    WHEN x.ltv_cac_ratio >= p.healthy_ratio
     AND x.payback_months <= p.healthy_payback            THEN 'HEALTHY'
    ELSE                                                       'WATCH'
  END AS status
FROM metrics x CROSS JOIN p;

-- ---------------------------------------------------------------------------
-- 2) Pooled scorecard (mature cohorts only, at the LTV horizon)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE TABLE unit_econ.fct_channel_scorecard AS
WITH p AS (SELECT * FROM unit_econ.params)

, mature AS (
  SELECT * FROM unit_econ.fct_cohort_ltv WHERE is_mature
)

, at_h AS (
  SELECT
    m.currency_view, m.acquisition_channel,
    COUNT(*)                       AS cohorts,
    SUM(m.cohort_size)             AS customers,
    SUM(m.cum_orders)              AS orders_total,
    SUM(m.cum_items)               AS items_total,
    SUM(m.cum_returned_items)      AS returned_items_total,
    SUM(m.cum_gross_revenue)       AS gross_revenue_total,
    SUM(m.cum_net_revenue)         AS net_revenue_total,
    SUM(m.cum_cogs)                AS cogs_total,
    SUM(m.cum_cogs_recovered)      AS cogs_recovered_total,
    SUM(m.cum_payment_fee)         AS payment_fee_total,
    SUM(m.cum_shipping_cost)       AS shipping_total,
    SUM(m.cum_packaging_cost)      AS packaging_total,
    SUM(m.cum_return_cost)         AS return_cost_total,
    SUM(m.cum_cm2)                 AS cm2_total,
    SUM(m.cum_acquisition_cost)    AS acquisition_cost_total
  FROM mature m CROSS JOIN p
  WHERE m.months_since_acq = p.ltv_horizon_months
  GROUP BY 1, 2
)

, curve AS (
  SELECT currency_view, acquisition_channel, months_since_acq,
         SUM(cum_cm2) AS cum_cm2, SUM(cum_acquisition_cost) AS cum_acq
  FROM mature
  GROUP BY 1, 2, 3
)

, pb AS (
  SELECT currency_view, acquisition_channel,
         MIN(IF(cum_cm2 >= cum_acq, months_since_acq, NULL)) AS payback_months
  FROM curve
  GROUP BY 1, 2
)

, metrics AS (
  SELECT
    a.*,
    SAFE_DIVIDE(a.acquisition_cost_total, a.customers)                   AS cac,
    SAFE_DIVIDE(a.cm2_total, a.customers)                                AS ltv_12m_cm2,
    SAFE_DIVIDE(a.cm2_total, a.acquisition_cost_total)                   AS ltv_cac_ratio,
    pb.payback_months,
    SAFE_DIVIDE(a.gross_revenue_total, a.orders_total)                   AS aov,
    SAFE_DIVIDE(a.net_revenue_total - a.cogs_total, a.net_revenue_total) AS cm1_pct,
    SAFE_DIVIDE(a.cm2_total, a.net_revenue_total)                        AS cm2_pct,
    SAFE_DIVIDE(a.returned_items_total, a.items_total)                   AS return_rate,
    -- per-customer components (feed the what-if simulator)
    SAFE_DIVIDE(a.gross_revenue_total, a.customers)                      AS gross_revenue_pc,
    SAFE_DIVIDE(a.net_revenue_total, a.customers)                        AS net_revenue_pc,
    SAFE_DIVIDE(a.cogs_total, a.customers)                               AS cogs_pc,
    SAFE_DIVIDE(a.cogs_recovered_total, a.customers)                     AS cogs_recovered_pc,
    SAFE_DIVIDE(a.payment_fee_total, a.customers)                        AS payment_fee_pc,
    SAFE_DIVIDE(a.shipping_total, a.customers)                           AS shipping_pc,
    SAFE_DIVIDE(a.packaging_total, a.customers)                          AS packaging_pc,
    SAFE_DIVIDE(a.return_cost_total, a.customers)                        AS return_cost_pc
  FROM at_h a
  LEFT JOIN pb ON pb.currency_view = a.currency_view AND pb.acquisition_channel = a.acquisition_channel
)

SELECT
  x.*,
  CASE
    WHEN x.ltv_cac_ratio IS NULL                          THEN 'N/A'
    WHEN x.ltv_cac_ratio < p.watch_ratio
      OR x.payback_months IS NULL
      OR x.payback_months > p.watch_payback               THEN 'LOSS_MAKING'
    WHEN x.ltv_cac_ratio > p.scale_ratio
     AND x.payback_months <= p.scale_payback              THEN 'SCALE'
    WHEN x.ltv_cac_ratio >= p.healthy_ratio
     AND x.payback_months <= p.healthy_payback            THEN 'HEALTHY'
    ELSE                                                       'WATCH'
  END AS status
FROM metrics x CROSS JOIN p;