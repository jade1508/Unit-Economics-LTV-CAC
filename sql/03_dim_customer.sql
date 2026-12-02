-- One row per customer. Acquisition = FIRST NON-CANCELLED PURCHASE (not signup),
-- so "new customers" in a month means new buyers.

CREATE OR REPLACE TABLE unit_econ.dim_customer AS
WITH first_order AS (
  SELECT user_id, MIN(DATE(created_at)) AS first_order_date
  FROM unit_econ.stg_order_items
  WHERE status != 'Cancelled'
  GROUP BY user_id
)

SELECT
  u.id                                   AS user_id,
  DATE(u.created_at)                     AS signup_date,
  u.traffic_source                       AS acquisition_channel,
  f.first_order_date,
  DATE_TRUNC(f.first_order_date, MONTH)  AS cohort_month,
  u.country,
  u.gender,
  u.age
FROM unit_econ.stg_users u
LEFT JOIN first_order f ON f.user_id = u.id;