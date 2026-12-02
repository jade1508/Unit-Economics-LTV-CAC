-- Queries only (no tables). Run after 00-10 and read the results BEFORE trusting the dashboard.
-- Each block says what a healthy result looks like.

-- D1. Channels in the data that have no seed row (expect 0 rows)
SELECT u.traffic_source, COUNT(*) AS users
FROM unit_econ.stg_users u
LEFT JOIN unit_econ.seed_channel_cpa s ON s.traffic_source = u.traffic_source
WHERE s.traffic_source IS NULL
GROUP BY 1;

-- D2. Row reconciliation: non-cancelled items in staging vs economics table (expect diff = 0)
SELECT
  (SELECT COUNT(*) FROM unit_econ.stg_order_items WHERE status != 'Cancelled') AS stg_items,
  (SELECT COUNT(*) FROM unit_econ.fct_order_items_economics)                   AS econ_items,
  (SELECT COUNT(*) FROM unit_econ.stg_order_items WHERE status != 'Cancelled')
  - (SELECT COUNT(*) FROM unit_econ.fct_order_items_economics)                 AS diff;

-- D3. Revenue reconciliation: price of non-cancelled, non-returned items (expect diff ~ 0)
SELECT
  (SELECT SUM(sale_price) FROM unit_econ.stg_order_items WHERE status NOT IN ('Cancelled', 'Returned')) AS stg_net_revenue,
  (SELECT SUM(net_revenue) FROM unit_econ.fct_order_items_economics)                                       AS econ_net_revenue;

-- D4. Contribution-margin identity (expect max_abs_diff < 1e-6)
SELECT MAX(ABS(cm2
               - (net_revenue - cogs - payment_fee - shipping_cost - packaging_cost - return_cost))) AS max_abs_diff
FROM unit_econ.fct_order_items_economics;

-- D5. Cohort sizes add up to buyers whose cohort month is fully observed (expect diff = 0)
SELECT
  (SELECT SUM(cohort_size) FROM unit_econ.fct_cohort_month WHERE months_since_acq = 0) AS cohort_customers,
  (SELECT COUNT(*) FROM unit_econ.dim_customer c, unit_econ.params p
   WHERE c.cohort_month IS NOT NULL AND c.cohort_month <= p.last_full_month)           AS buyers;

-- D6. Grain check on the cohort table (expect 0 rows)
SELECT currency_view, cohort_month, acquisition_channel, months_since_acq, COUNT(*) AS n
FROM unit_econ.fct_cohort_ltv
GROUP BY 1, 2, 3, 4
HAVING COUNT(*) > 1;

-- D7. FX coverage: months without an ECB rate that were forward-filled, and the constant rate used
SELECT COUNTIF(is_forward_filled) AS forward_filled_months,
       COUNTIF(eur_per_usd_actual IS NULL) AS months_without_rate,   -- expect 0
       ANY_VALUE(eur_per_usd_constant) AS eur_per_usd_constant,
       MIN(month) AS first_month, MAX(month) AS last_month
FROM unit_econ.dim_fx_month;

-- D8. Constant currency must not change the ratio: LTV:CAC in EUR_CONSTANT = LTV:CAC in USD (expect max_abs_diff < 1e-9)
SELECT MAX(ABS(a.ltv_cac_ratio - b.ltv_cac_ratio)) AS max_abs_diff
FROM unit_econ.fct_channel_scorecard a
JOIN unit_econ.fct_channel_scorecard b USING (acquisition_channel)
WHERE a.currency_view = 'USD' AND b.currency_view = 'EUR_CONSTANT';

-- D9. Repeat behaviour: share of customers with a 2nd order within the horizon, by channel.
--     Synthetic data often has little repeat buying; this decides how much cohort curves can show.
SELECT acquisition_channel,
       ROUND(AVG(IF(cum_orders > cohort_size, 1, 0)), 3) AS share_of_mature_cohorts_with_repeat_orders,
       ROUND(AVG(SAFE_DIVIDE(cum_orders, cohort_size)), 3) AS avg_orders_per_customer_12m
FROM unit_econ.fct_cohort_ltv, unit_econ.params p
WHERE currency_view = 'USD' AND is_mature AND months_since_acq = p.ltv_horizon_months
GROUP BY 1
ORDER BY 1;

-- D10. Calibration view: pooled scorecard (USD) and status mix.
--      If every channel is LOSS_MAKING or every channel is SCALE, revisit seed_channel_cpa and
--      seed_cost_assumptions, record the change in docs/assumptions.md and re-run 06-10.
SELECT acquisition_channel, customers, ROUND(cac, 2) AS cac, ROUND(ltv_12m_cm2, 2) AS ltv_12m_cm,
       ROUND(ltv_cac_ratio, 2) AS ltv_cac_ratio, payback_months,
       ROUND(cm2_pct, 3) AS cm2_pct, ROUND(cm1_pct, 3) AS cm1_pct,
       ROUND(return_rate, 3) AS return_rate, status
FROM unit_econ.fct_channel_scorecard
WHERE currency_view = 'USD'
ORDER BY acquisition_channel;

-- D11. FX effect on the ratio: same business, three currency views
SELECT acquisition_channel,
       MAX(IF(currency_view = 'USD',          ltv_cac_ratio, NULL)) AS ratio_usd,
       MAX(IF(currency_view = 'EUR_CONSTANT', ltv_cac_ratio, NULL)) AS ratio_eur_constant,
       MAX(IF(currency_view = 'EUR_ACTUAL',   ltv_cac_ratio, NULL)) AS ratio_eur_actual
FROM unit_econ.fct_channel_scorecard
GROUP BY 1
ORDER BY 1;