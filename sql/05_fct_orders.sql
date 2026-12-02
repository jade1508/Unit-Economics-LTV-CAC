-- Grain: one row per order (non-cancelled items only).

CREATE OR REPLACE TABLE unit_econ.fct_orders AS
WITH o AS (
  SELECT
    order_id,
    ANY_VALUE(user_id)        AS user_id,
    MIN(order_date)           AS order_date,
    COUNT(*)                  AS items,
    SUM(gross_revenue)        AS gross_revenue,
    SUM(net_revenue)          AS net_revenue,
    SUM(cm2)                  AS cm2
  FROM unit_econ.fct_order_items_economics
  GROUP BY order_id
)

SELECT
  order_id, user_id, order_date,
  ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY order_date, order_id) AS order_number,
  ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY order_date, order_id) = 1 AS is_first_order,
  items, gross_revenue, net_revenue, cm2,
  SAFE_DIVIDE(cm2, net_revenue) AS cm2_pct
FROM o;