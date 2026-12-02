# Assumptions and sensitivity

All simulated inputs are defined in `sql/01_seed_assumptions.sql` (USD). Change a value there, re-run `sql/04` to `sql/10`, and record the change in the log below.

## Parameters

| Parameter | Default | Where | Why this value |
|---|---|---|---|
| `payment_fee_pct` | 2.9% | seed_cost_assumptions | Illustrative card-processing rate |
| `payment_fee_fixed` | $0.30 per order | seed_cost_assumptions | Illustrative fixed fee |
| `packaging_cost` | $1.20 per order | seed_cost_assumptions | Illustrative |
| `shipping_cost_base` / `_per_item` | $4.50 / $1.25 | seed_cost_assumptions | Illustrative |
| `return_handling_cost` / `return_shipping_cost` | $3.00 / $5.00 per returned item | seed_cost_assumptions | Illustrative |
| `return_resellable_pct` | 80% | seed_cost_assumptions | Share of cost of a returned item that returns to stock |
| `base_cpa` by channel | Search 22, Facebook 26, Display 15, Email 5, Organic 2.5 | seed_channel_cpa | Starting point; calibrate against the dataset's average order margin |
| `first_order_discount_pct` | 0% to 15% | seed_channel_cpa | Promo treated as acquisition cost |
| `ltv_horizon_months` | 12 | params | Standard first-year view |
| FX base window | last 12 full months | params | Constant-currency base rate |

## Sensitivity plan

Run each variation, then compare `fct_channel_scorecard` (USD view) before and after. Report whether the **ranking** of channels and the **status** change, not only the level.

1. CAC ×0.5, ×0.75, ×1.25, ×1.5 for all channels
2. Shipping and fees ±25%
3. `return_resellable_pct` at 0%, 50%, 100%
4. FX base window: last 12 months vs the previous year

## Change log

| Date | Change | Reason | Effect |
|---|---|---|---|
| | | | |
