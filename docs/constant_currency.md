# Constant currency with a US-only dataset

**Question:** `thelook_ecommerce` is a US dataset in one currency, so is there any way to show constant currency as a best practice?

**Short answer:** yes, as a *method demonstration*. Constant currency needs two ingredients: (1) money amounts and (2) exchange rates over time. The dataset has (1) in one currency; (2) is public data that is independent of the dataset (ECB reference rates). So the dataset stays in USD, the reporting currency is EUR, and the FX layer is real. The business numbers are synthetic, so the FX effect is a demonstration, not a business finding. State this in the README (done).

## Definitions

| Term | Definition | In this project |
|---|---|---|
| Transaction currency | Currency in which the money moved | USD (assumed; the dataset states no currency) |
| Reporting currency | Currency of the report | EUR |
| **Actual** rates | Each month converted at that month's average rate | `EUR_ACTUAL` |
| **Constant currency** | Every month converted at ONE fixed base-period rate | `EUR_CONSTANT` |
| FX effect | Actual minus constant | `EUR_ACTUAL - EUR_CONSTANT` |

Constant currency removes exchange-rate movement from period comparisons, so a change in a metric reflects the business and not the currency.

## Design choices (and why)

1. **Three views of every money value** (`USD`, `EUR_CONSTANT`, `EUR_ACTUAL`), selectable with one slicer. `USD` is the audit trail, `EUR_CONSTANT` is the decision view, `EUR_ACTUAL` is what finance would book.
2. **Monthly average rate for flows.** Revenue, cost and margin are flows, so the average rate of the month in which they occurred is used (month-end spot is for balance-sheet items).
3. **Base rate = average of the last 12 full months before the cut-off** (`params.fx_base_start` to `fx_base_end`). A prior-year average or a budget rate are the usual alternatives; the choice is a parameter. Write the policy next to the dashboard.
4. **Convert at the month the money moved, not at the cohort month.** A cohort's LTV is built from many calendar months, each converted at its own rate. Acquisition cost is converted at the acquisition month. This matters for the next point.
5. **Rates are loaded by script** (`scripts/load_fx.py`, ECB series `EXR M.USD.EUR.SP00.A`), not typed in. Months not yet published are forward-filled and flagged (`is_forward_filled`).

## What the demo can show

- **LTV:CAC is unchanged by constant currency.** CAC and LTV are converted with the same factor, so the ratio equals the USD ratio (check D8 in `11_diagnostics.sql`).
- **LTV:CAC can drift under actual rates.** Acquisition cost is paid in the acquisition month; margin arrives over the following 12 months. If the rate moves in between, the ratio changes although the business did not. This is the real FX exposure of a customer-acquisition model, and it is the point worth showing.
- **A bridge from actual to constant** (dashboard page 4): net revenue, LTV and CAC at actual rates, at constant rates, and the difference.

## What the demo cannot show

- Real currency mix by market. All transactions are USD; the `country` column is not used to assign currencies, because re-denominating prices by country would change the economics arbitrarily.
- Hedging, invoicing currency, local pricing or price elasticity.
- Any claim about the shop's true FX sensitivity. The rates are real, the business is synthetic.

## Optional extension

If you want a multi-currency flavour, add a `seed_market_currency` table (country to currency) and a `transaction_currency` column, then convert the transaction amount into the reporting currency in `08_fct_cohort_ltv.sql`. Treat the amounts as *already in that local currency* and say so; this is a modelling assumption, not data.
