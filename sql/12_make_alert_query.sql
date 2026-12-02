-- 12_make_alert_query.sql
-- Query for the Make.com "BigQuery > Execute a query" module (see docs/make_guide.md).
-- Returns ONE row. flagged_channels = 0 means "nothing to report" (Make filter stops the scenario).
-- Numbers are computed here, in SQL. The AI step only writes the narrative.
-- Alerts use EUR_CONSTANT so that FX movements do not trigger or hide an alert;
-- the actual-rate ratio is shown next to it for transparency.

WITH p AS (SELECT * FROM unit_econ.params),
sc AS (
  SELECT * FROM unit_econ.fct_channel_scorecard
  WHERE currency_view = 'EUR_CONSTANT' AND acquisition_channel != 'ALL'
),
act AS (
  SELECT acquisition_channel, ltv_cac_ratio AS ltv_cac_actual_fx
  FROM unit_econ.fct_channel_scorecard
  WHERE currency_view = 'EUR_ACTUAL' AND acquisition_channel != 'ALL'
),
recent AS (
  SELECT acquisition_channel, AVG(ltv_cac_ratio) AS recent_ltv_cac, COUNT(*) AS recent_cohorts
  FROM (
    SELECT u.*, ROW_NUMBER() OVER (PARTITION BY acquisition_channel ORDER BY cohort_month DESC) AS rn
    FROM unit_econ.fct_channel_unit_economics u
    WHERE currency_view = 'EUR_CONSTANT' AND acquisition_channel != 'ALL' AND is_mature
  )
  WHERE rn <= 3
  GROUP BY 1
),
flagged AS (
  SELECT
    sc.acquisition_channel, sc.status, sc.customers,
    ROUND(sc.cac, 2)              AS cac_eur,
    ROUND(sc.ltv_12m_cm2, 2)       AS ltv_12m_cm2_eur,
    ROUND(sc.ltv_cac_ratio, 2)    AS ltv_cac_ratio,
    ROUND(act.ltv_cac_actual_fx, 2) AS ltv_cac_actual_fx,
    ROUND(r.recent_ltv_cac, 2)    AS recent_3_cohort_ltv_cac,
    ROUND(r.recent_ltv_cac - sc.ltv_cac_ratio, 2) AS delta_recent_vs_pooled,
    sc.payback_months,
    ROUND(sc.cm2_pct, 3)           AS cm2_pct,
    ROUND(sc.return_rate, 3)      AS return_rate,
    ROW_NUMBER() OVER (ORDER BY IF(sc.status = 'LOSS_MAKING', 0, 1), sc.ltv_cac_ratio) AS rn
  FROM sc
  LEFT JOIN act ON act.acquisition_channel = sc.acquisition_channel
  LEFT JOIN recent r ON r.acquisition_channel = sc.acquisition_channel
  WHERE sc.status IN ('WATCH', 'LOSS_MAKING')
)
SELECT
  COUNT(*)                                             AS flagged_channels,
  (SELECT COUNT(*) FROM sc)                            AS total_channels,
  COUNTIF(status = 'LOSS_MAKING')                      AS loss_making_channels,
  (SELECT FORMAT_DATE('%Y-%m', last_full_month) FROM p) AS data_through_month,
  (SELECT FORMAT('EUR, constant currency at %.4f EUR per USD (avg %s to %s)',
                 (SELECT ANY_VALUE(eur_per_usd_constant) FROM unit_econ.dim_fx_month),
                 FORMAT_DATE('%Y-%m', fx_base_start), FORMAT_DATE('%Y-%m', fx_base_end)) FROM p) AS currency_note,
  TO_JSON_STRING(ARRAY_AGG(STRUCT(
    acquisition_channel, status, customers, cac_eur, ltv_12m_cm2_eur, ltv_cac_ratio,
    ltv_cac_actual_fx, recent_3_cohort_ltv_cac, delta_recent_vs_pooled, payback_months, cm2_pct, return_rate
  ) ORDER BY rn))                                      AS json_rows,
    STRING_AGG(CONCAT(
    '<tr>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;"><b>', acquisition_channel, '</b></td>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;text-align:center;font-weight:bold;color:',
        IF(status = 'LOSS_MAKING', '#b42318', '#b54708'), ';">', REPLACE(status, '_', ' '), '</td>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;text-align:right;">', FORMAT('%.2f', IFNULL(cac_eur, 0)), '</td>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;text-align:right;">', FORMAT('%.2f', IFNULL(ltv_12m_cm2_eur, 0)), '</td>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;text-align:right;">', FORMAT('%.2f', IFNULL(ltv_cac_ratio, 0)), '</td>',
    '<td style="padding:8px 10px;border:1px solid #d9d9d9;text-align:right;">', IFNULL(CAST(payback_months AS STRING), 'not reached'), '</td>',
    '</tr>'
  ), '' ORDER BY rn)                                   AS html_table_rows
FROM flagged;