-- Simulated inputs. Everything here is an ASSUMPTION, not data from the dataset.
-- All money values are in USD (the assumed currency of the dataset).
-- Calibrate with sql/11_diagnostics.sql and document changes in docs/assumptions.md.

CREATE OR REPLACE TABLE unit_econ.seed_cost_assumptions AS
SELECT * FROM UNNEST([
  STRUCT('payment_fee_pct'        AS param_name, 0.029 AS param_value, 'pct'                    AS unit, 'Card processing, % of item price. Illustrative, in line with public price lists of payment providers' AS rationale),
  STRUCT('payment_fee_fixed',                    0.30,                 'usd_per_order',                  'Fixed fee per order, split evenly across the items of the order'),
  STRUCT('packaging_cost',                       1.20,                 'usd_per_order',                  'Box + filler + label, split evenly across the items of the order'),
  STRUCT('shipping_cost_base',                   4.50,                 'usd_per_order',                  'Outbound shipping, base part per order'),
  STRUCT('shipping_cost_per_item',               1.25,                 'usd_per_item',                   'Outbound shipping, variable part per item'),
  STRUCT('return_handling_cost',                 3.00,                 'usd_per_returned_item',          'Inspection and restocking labour'),
  STRUCT('return_shipping_cost',                 5.00,                 'usd_per_returned_item',          'Return label paid by the shop'),
  STRUCT('return_resellable_pct',                0.80,                 'pct',                            'Share of a returned item cost that goes back to stock (the rest is written off)')
]);

-- Acquisition cost per NEW CUSTOMER by channel. Channels must match stg_users.traffic_source.
CREATE OR REPLACE TABLE unit_econ.seed_channel_cpa AS
SELECT * FROM UNNEST([
  STRUCT('Search'   AS traffic_source, 22.0 AS base_cpa, 0.15 AS cpa_volatility_pct, 0.05 AS first_order_discount_pct, 11 AS random_seed),
  STRUCT('Facebook',                   26.0,             0.20,                       0.10,                            12),
  STRUCT('Display',                    15.0,             0.25,                       0.05,                            13),
  STRUCT('Email',                       5.0,             0.10,                       0.15,                            14),
  STRUCT('Organic',                     2.5,             0.10,                       0.00,                            15)
]);
