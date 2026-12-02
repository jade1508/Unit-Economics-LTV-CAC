-- Grain: currency_view x cohort_month x acquisition_channel (incl. 'ALL') x months_since_acq.
-- Money is converted month by month: each row is converted at the rate of the calendar month in
-- which the money moved. Acquisition cost is converted at the rate of the acquisition month.
-- Additive cumulative columns are kept so Power BI can pool any selection of cohorts/channels
-- with DIVIDE(SUM(cum_x), SUM(cohort_size)).

CREATE OR REPLACE TABLE unit_econ.fct_cohort_ltv AS
WITH p AS (SELECT * FROM unit_econ.params)

, conv AS (
  SELECT
    v.currency_view, f.month,
    CASE v.currency_view
      WHEN 'USD'          THEN 1.0
      WHEN 'EUR_ACTUAL'   THEN f.eur_per_usd_actual
      WHEN 'EUR_CONSTANT' THEN f.eur_per_usd_constant
    END AS fx
  FROM unit_econ.dim_currency_view v                  -- created inside 02_dim_fx_month
  CROSS JOIN unit_econ.dim_fx_month f                 -- ECB rates, uploaded seed_fx_rates.csv generated from load_fx.py (run on colab)
)

, converted AS (
  SELECT
    cm.cohort_month, cm.acquisition_channel, cm.months_since_acq, cv.currency_view,
    cm.cohort_size, cm.active_customers, cm.orders, cm.items, cm.returned_items,
    cm.gross_revenue * cv.fx        AS gross_revenue,
    cm.net_revenue * cv.fx          AS net_revenue,
    cm.cogs * cv.fx                 AS cogs,
    cm.cogs_recovered * cv.fx       AS cogs_recovered,
    cm.payment_fee * cv.fx          AS payment_fee,
    cm.shipping_cost * cv.fx        AS shipping_cost,
    cm.packaging_cost * cv.fx       AS packaging_cost,
    cm.return_cost * cv.fx          AS return_cost,
    cm.cm2 * cv.fx                  AS cm2,
    cm.acquisition_cost * cv.fx     AS acquisition_cost
  FROM unit_econ.fct_cohort_month cm
  JOIN conv cv ON cv.month = cm.calendar_month
)

, rolled AS (
  SELECT * FROM converted
  UNION ALL
  SELECT
    cohort_month, 'ALL' AS acquisition_channel, months_since_acq, currency_view,
    SUM(cohort_size), SUM(active_customers), SUM(orders), SUM(items), SUM(returned_items),
    SUM(gross_revenue), SUM(net_revenue), SUM(cogs), SUM(cogs_recovered), SUM(payment_fee),
    SUM(shipping_cost), SUM(packaging_cost), SUM(return_cost), SUM(cm2),
    SUM(acquisition_cost)
  FROM converted
  GROUP BY cohort_month, months_since_acq, currency_view
)

, cum AS (
  SELECT
    *,
    SUM(orders)              OVER w AS cum_orders,
    SUM(items)               OVER w AS cum_items,
    SUM(returned_items)      OVER w AS cum_returned_items,
    SUM(gross_revenue)       OVER w AS cum_gross_revenue,
    SUM(net_revenue)         OVER w AS cum_net_revenue,
    SUM(cogs)                OVER w AS cum_cogs,
    SUM(cogs_recovered)      OVER w AS cum_cogs_recovered,
    SUM(payment_fee)         OVER w AS cum_payment_fee,
    SUM(shipping_cost)       OVER w AS cum_shipping_cost,
    SUM(packaging_cost)      OVER w AS cum_packaging_cost,
    SUM(return_cost)         OVER w AS cum_return_cost,
    SUM(cm2)                 OVER w AS cum_cm2,
    SUM(acquisition_cost)    OVER w AS cum_acquisition_cost
  FROM rolled
  WINDOW w AS (
    PARTITION BY currency_view, cohort_month, acquisition_channel
    ORDER BY months_since_acq
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
)

SELECT
  c.currency_view, c.cohort_month, c.acquisition_channel, c.months_since_acq,
  c.cohort_size, c.active_customers,
  SAFE_DIVIDE(c.active_customers, c.cohort_size)                 AS retention_rate,
  c.cum_orders, c.cum_items, c.cum_returned_items,
  c.cum_gross_revenue, c.cum_net_revenue, c.cum_cogs, c.cum_cogs_recovered,
  c.cum_payment_fee, c.cum_shipping_cost, c.cum_packaging_cost, c.cum_return_cost,
  c.cum_cm2, c.cum_acquisition_cost,
  SAFE_DIVIDE(c.cum_net_revenue, c.cohort_size)                  AS cum_revenue_per_customer,
  SAFE_DIVIDE(c.cum_net_revenue - c.cum_cogs, c.cohort_size)     AS cum_cm1_per_customer,
  SAFE_DIVIDE(c.cum_cm2, c.cohort_size)                          AS cum_cm2_per_customer,
  SAFE_DIVIDE(c.cum_acquisition_cost, c.cohort_size)             AS cac_per_customer,
  SAFE_DIVIDE(c.cum_cm2 - c.cum_acquisition_cost, c.cohort_size) AS cum_cm3_simulated_cac_per_customer,
  c.cum_cm2 >= c.cum_acquisition_cost                            AS is_paid_back,
  DATE_ADD(c.cohort_month, INTERVAL p.ltv_horizon_months MONTH) <= p.last_full_month AS is_mature
FROM cum c CROSS JOIN p;