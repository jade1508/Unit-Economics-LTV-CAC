-- Preset scenarios for the what-if page. In Power BI the sliders (What-if parameters) are the main
-- interface; this table gives named, reproducible presets for screenshots and the README.

CREATE OR REPLACE TABLE unit_econ.fct_scenario_inputs AS
SELECT * FROM UNNEST([
  STRUCT('BASE'            AS scenario_id, 0.00 AS aov_change_pct, 0.00 AS price_change_pct, 0.00 AS return_rate_change_pct,  0.00 AS cac_change_pct),
  STRUCT('PRICE_UP_5',                     0.00,                  0.05,                     0.00,                            0.00),
  STRUCT('AOV_UP_10',                      0.10,                  0.00,                     0.00,                            0.00),
  STRUCT('RETURNS_DOWN_20',                0.00,                  0.00,                    -0.20,                            0.00),
  STRUCT('CAC_DOWN_15',                    0.00,                  0.00,                     0.00,                           -0.15),
  STRUCT('COMBINED',                       0.05,                  0.03,                    -0.10,                           -0.10)
]);