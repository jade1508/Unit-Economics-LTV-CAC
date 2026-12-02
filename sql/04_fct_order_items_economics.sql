-- Grain: one row per NON-CANCELLED order item. All contribution-margin math happens here (USD).
--
-- Rules
--  * Cancelled items are excluded (no revenue, no cost).
--  * Returned items: revenue = 0 (refund). Payment fee is NOT refunded (processors keep it).
--    COGS: return_resellable_pct of the cost goes back to stock, the rest is written off.
--  * Order-level costs (fixed fee, packaging, shipping base) are split evenly across the items of the order.

CREATE OR REPLACE TABLE unit_econ.fct_order_items_economics AS
WITH p AS (
  SELECT
    MAX(IF(param_name = 'payment_fee_pct',        param_value, NULL)) AS payment_fee_pct,
    MAX(IF(param_name = 'payment_fee_fixed',      param_value, NULL)) AS payment_fee_fixed,
    MAX(IF(param_name = 'packaging_cost',         param_value, NULL)) AS packaging_cost,
    MAX(IF(param_name = 'shipping_cost_base',     param_value, NULL)) AS shipping_cost_base,
    MAX(IF(param_name = 'shipping_cost_per_item', param_value, NULL)) AS shipping_cost_per_item,
    MAX(IF(param_name = 'return_handling_cost',   param_value, NULL)) AS return_handling_cost,
    MAX(IF(param_name = 'return_shipping_cost',   param_value, NULL)) AS return_shipping_cost,
    MAX(IF(param_name = 'return_resellable_pct',  param_value, NULL)) AS return_resellable_pct
  FROM unit_econ.seed_cost_assumptions
)

, items AS (
  SELECT
    oi.id                                    AS order_item_id,
    oi.order_id,
    oi.user_id,
    oi.product_id,
    pr.category,
    DATE(oi.created_at)                      AS order_date,
    DATE_TRUNC(DATE(oi.created_at), MONTH)   AS order_month,
    oi.status,
    oi.status = 'Returned'                   AS is_returned,
    oi.sale_price,
    pr.cost                                  AS unit_cost,
    COUNT(*) OVER (PARTITION BY oi.order_id) AS items_in_order
  FROM unit_econ.stg_order_items oi
  JOIN unit_econ.stg_products pr ON pr.id = oi.product_id
  WHERE oi.status != 'Cancelled'
)

, calc AS (
  SELECT
    i.*,
    i.sale_price                                                          AS gross_revenue,
    IF(i.is_returned, 0.0, i.sale_price)                                  AS net_revenue,
    IF(i.is_returned, i.unit_cost * (1 - p.return_resellable_pct), i.unit_cost) AS cogs,
    IF(i.is_returned, i.unit_cost * p.return_resellable_pct, 0.0)         AS cogs_recovered,
    i.sale_price * p.payment_fee_pct + p.payment_fee_fixed / i.items_in_order AS payment_fee,
    p.shipping_cost_base / i.items_in_order + p.shipping_cost_per_item    AS shipping_cost,
    p.packaging_cost / i.items_in_order                                   AS packaging_cost,
    IF(i.is_returned, p.return_handling_cost + p.return_shipping_cost, 0.0) AS return_cost
  FROM items i CROSS JOIN p
)

SELECT
  order_item_id, order_id, user_id, product_id, category,
  order_date, order_month, status, is_returned,
  gross_revenue, net_revenue, cogs, cogs_recovered,
  net_revenue - cogs                                                              AS cm1,
  payment_fee, shipping_cost, packaging_cost, return_cost,
  net_revenue - cogs - payment_fee - shipping_cost - packaging_cost - return_cost AS cm2
FROM calc;