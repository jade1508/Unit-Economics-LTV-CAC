# 💶 E-commerce Unit Economics Engine: Contribution-Margin LTV:CAC by Channel & Cohort
Built on a synthetic public dataset to demonstrate the method

> **Most dashboards show revenue per customer. This one shows whether each acquired customer actually pays back, on contribution margin, by channel and cohort, in a currency that does not distort the comparison.**

▶️ **Demo (screen recording):** _add link_ · the Power BI dashboard with live filters and the Make.com workflow running end to end.

<img width="1293" height="702" alt="image" src="https://github.com/user-attachments/assets/c21ff2af-f39b-407d-ba1e-0a69b631775d" />

**What it does**

1. **Replaces revenue-based, blended metrics with contribution-margin economics:** a margin ladder (CM1 after COGS, CM2 after payment fees, shipping, packaging and returns), LTV on CM2, and CAC and LTV:CAC **by acquisition channel**.
2. **Shows how fast each cohort pays back:** cohort curves of cumulative margin per customer against CAC, with a payback month per channel.
3. **Separates business change from currency change:** every money value is available in USD, in EUR at **constant currency** and in EUR at actual monthly rates, so the FX effect is visible and isolated.
4. **Lets you test decisions:** a what-if simulator for price, basket size (items per order), return rate and CAC, with a bridge that shows how much each lever moves CM2 per customer.
5. **Delivers a plain-language briefing to email and/or Slack every Monday at 07:00**, only when a channel needs attention.

**Built with:** Google BigQuery (SQL) · Power BI (DAX) · Make.com · OpenAI API · GitHub

---

## 1. Business Context

Most DTC brands scale revenue while cash shrinks because their unit economics are miscalculated. Typical failure modes this project is designed to expose:

| Common mistake | What this project does instead |
|---|---|
| LTV on **revenue** | LTV on **contribution margin (CM2)**: COGS, shipping, payment fees, packaging, returns |
| **Blended** CAC | CAC and LTV:CAC **by acquisition channel** |
| Average-based LTV | **Cohort-based** LTV from observed behaviour, mature cohorts only |
| Ignoring returns | Returns modelled explicitly per order item (refund, handling, shipping, write-off) |
| Currency moves read as business moves | **Constant-currency** view next to actual rates |
| Static, one-off calculation | Scheduled refresh path + automated alerts |

Key question answered: **"If we spend one more euro on channel X, do we get it back, and how fast?"**

**Scope.** Margin is tracked as **CM1** (after COGS), **CM2** (after payment fees, shipping, packaging and returns) and, at cohort level only, **CM3** (CM2 minus acquisition cost, on simulated CAC). Ongoing campaign performance (ROAS, MER, CM3 by period) is **out of scope**: the dataset has no ad spend, and simulated spend would only echo its own assumptions.

---

## 2. Data & Assumptions

**Source:** `bigquery-public-data.thelook_ecommerce` (a synthetic e-commerce dataset). Tables used: `users`, `orders`, `order_items`, `products`.

| Element | Source |
|---|---|
| Orders, items, sale price, return status | ✅ Real (dataset) |
| Product cost (COGS) | ✅ Real (dataset) |
| Acquisition channel (`traffic_source`) | ✅ Real (dataset) |
| EUR/USD exchange rates | ✅ Real (ECB monthly averages, loaded by script) |
| Marketing spend / CAC per channel | 🔶 **Simulated** (seeded, deterministic, documented) |
| Shipping, payment fee, packaging, return handling, resale share of returns | 🔶 **Simulated** (assumption table `seed_cost_assumptions`) |

All simulated parameters live in **seed tables** (`seed_*` in `sql/01_seed_assumptions.sql`), so every number is traceable and adjustable. Simulated spend uses a hash of (channel, month, seed) instead of a random generator, so every run gives identical numbers.

**Currency.** The dataset states no currency; **USD is assumed**. The reporting currency is **EUR**. Constant currency converts every month at one fixed rate (average of the 12 full months before the cut-off); actual converts each month at its own rate. The method and its limits are explained in [`docs/constant_currency.md`](docs/constant_currency.md).

> ⚠️ **Setup note:** the public dataset is stored in the **US** location. Your own `unit_econ` dataset must also be created in **US**, otherwise queries fail with access/not-found errors.
>
> ⚠️ The public dataset is refreshed periodically, so results change between runs. `as_of_date` is derived from the data (latest order date), not from `CURRENT_DATE()`, and the project works from a **frozen snapshot** (bronze tables). Verify table and column names via `INFORMATION_SCHEMA.COLUMNS` before building.

---

## 3. Architecture (Medallion)

```text
[BigQuery public dataset: thelook_ecommerce]      [ECB EUR/USD monthly rates]
        │  users · orders · order_items · products          │ scripts/load_fx.py
        ▼                                                   ▼
🥉 BRONZE   params · stg_users · stg_orders · stg_order_items · stg_products · seed_fx_rates
        │   + seed_cost_assumptions · seed_channel_cpa
        ▼
🥈 SILVER   dim_customer ─► fct_order_items_economics ─► fct_orders ─► fct_marketing_spend
        │   dim_fx_month · dim_currency_view          (USD, grain = order item)
        ▼
            fct_cohort_month        (additive USD, cohort × channel × month since acquisition)
        ▼
🥇 GOLD     fct_cohort_ltv ─► fct_channel_unit_economics ─► fct_channel_scorecard ─► fct_scenario_inputs
            (3 currency views,     (per cohort, status)       (pooled, mature cohorts,
             cumulative curves)                                 cost components)
        │
   ┌────┴───────────────────────────────┐
   ▼                                    ▼
📊 Power BI dashboard (4 pages)    ⚡ Make.com alert pipeline
                                   (scheduled query ➔ AI summary ➔ email / Slack)
```

---

## 4. SQL Pipeline

Run in this order (all files are in [`sql/`](sql/)):

| File | Output table(s) | What it does |
|---|---|---|
| `00_snapshot_bronze.sql` | `params`, `stg_*` | Creates the dataset, run parameters (`as_of_date`, `last_full_month`, 12-month horizon, FX base window, status thresholds) and frozen copies of the source tables |
| `01_seed_assumptions.sql` | `seed_cost_assumptions`, `seed_channel_cpa` | Simulated variable costs and acquisition cost per new customer by channel |
| `02_seed_fx.sql` | `dim_fx_month`, `dim_currency_view` | Monthly actual rate, one constant base rate, forward-fill flag; the three currency views. Needs `seed_fx_rates` loaded first |
| `03_dim_customer.sql` | `dim_customer` | One row per customer; acquisition = first non-cancelled purchase; cohort month |
| `04_fct_order_items_economics.sql` | `fct_order_items_economics` | **Grain of all margin math** (USD): revenue, COGS, fees, shipping, packaging, return cost, CM1 and CM2 per item |
| `05_fct_orders.sql` | `fct_orders` | One row per order with order number and first-order flag |
| `06_fct_marketing_spend.sql` | `fct_marketing_spend` | Simulated monthly spend per channel: new customers × CPA with seeded noise, plus first-order promo cost |
| `07_fct_cohort_month.sql` | `fct_cohort_month` | Additive USD cells per cohort × channel × month since acquisition, with a spine so zero-activity months exist |
| `08_fct_cohort_ltv.sql` | `fct_cohort_ltv` | Converts to the three currency views month by month, adds an `ALL` channel and cumulative columns, per-customer curves, payback flag, maturity flag |
| `09_fct_channel_unit_economics.sql` | `fct_channel_unit_economics`, `fct_channel_scorecard` | Per-cohort metrics and status; pooled scorecard over mature cohorts with cost components for the what-if page |
| `10_fct_scenario_inputs.sql` | `fct_scenario_inputs` | Named what-if presets |
| `11_diagnostics.sql` | (queries only) | Reconciliations, grain checks, FX checks, calibration views |
| `12_make_alert_query.sql` | (query for Make.com) | One-row result with flagged channels as JSON and HTML |

### Key design decisions

- **Acquisition = first purchase.** A customer is "new" in the month of the first non-cancelled order, so CAC is per new *buyer*, not per signup.
- **Margin ladder.** CM1 = net revenue − COGS. CM2 = CM1 − payment fee − shipping − packaging − return cost. Cohort CM3 = cumulative CM2 − acquisition cost (the LTV:CAC numerator minus its denominator). LTV, payback and status all use **CM2**.
- **Item-level margin, order-level costs split.** Fixed fee, packaging and shipping base are split evenly across the items of an order, so margin rolls up cleanly to item, order, cohort and channel.
- **Returns.** Revenue is refunded, the payment fee is not, return handling and return shipping are charged, and only the `return_resellable_pct` share of the cost goes back to stock.
- **Cohort LTV from complete months only.** Months after `last_full_month` are dropped, and a cohort is `is_mature` only when its full 12-month window is observed. Younger cohorts are shown but not extrapolated.
- **Additive tables, ratios last.** `fct_cohort_month` and the cumulative columns are sums, so any selection of cohorts and channels can be pooled in DAX as `SUM(x) / SUM(cohort_size)`. Ratios are never averaged.
- **Convert where the money moved.** Each calendar month is converted at its own rate; acquisition cost is converted at the acquisition month. Under constant currency every month uses the same rate, so LTV:CAC equals the USD ratio (check D8).
- **Blended = sum of channels.** The `ALL` channel is built by summing additive cells, not by averaging channel ratios.

### Metric definitions

| Metric | Formula | Notes |
|---|---|---|
| **AOV** | `gross revenue / orders` | Before refunds; refunds shown separately |
| **CM1** | `net revenue − COGS` | Product margin; replaces "gross margin" |
| **CM2** | `net revenue − COGS − payment fee − shipping − packaging − return cost` | Per order item, rolled up. The basis for LTV, payback and status |
| **CM3 (cohort, simulated)** | `cumulative CM2 − acquisition cost` | Per cohort and channel; acquisition only, not retention marketing; not a period metric |
| **CM1 % / CM2 %** | `CM1 / net revenue`, `CM2 / net revenue` | The gap between them is what fulfilment, fees and returns take |
| **CAC** | `(spend + first-order promo) / new customers` | Per channel and blended |
| **Cohort LTV (12 m)** | `Σ CM2 of cohort in months 0..12 / customers in cohort` | Mature cohorts only |
| **LTV:CAC** | `LTV₁₂ₘ(CM2) / CAC` | Target band 3:1 to 5:1 is a rule of thumb, not a law |
| **Payback** | first `months_since_acq` where `cumulative CM2 ≥ cumulative acquisition cost` | Read from the cohort curve; month 0 = acquisition month, so **0 = recovered on the first order**; `NULL` = not within 12 months |
| **Retention rate** | `active customers in month n / cohort size` | Active = at least one non-cancelled order |

### Status rules (evaluated in order, thresholds in `params`)

| Status | Rule (default) |
|---|---|
| `IMMATURE` | Cohort has less than 12 months of history (cohort level only) |
| `LOSS_MAKING` | LTV:CAC < 2, or payback not reached within 12 months |
| `SCALE` | LTV:CAC > 5 and payback ≤ 3 months |
| `HEALTHY` | LTV:CAC ≥ 3 and payback ≤ 6 months |
| `WATCH` | Everything else (for example LTV:CAC 2 to 3, or payback 6 to 12 months) |

---

## 5. Dashboard (Power BI, 4 pages)

### Screenshots

| Executive Overview | Cohort Explorer |
|---|---|
| ![Executive Overview]<img width="1310" height="729" alt="image" src="https://github.com/user-attachments/assets/e5bee498-52d5-495b-8fd3-3cfb1eef2a1f" />
 | ![Cohort Explorer]<img width="1310" height="733" alt="image" src="https://github.com/user-attachments/assets/03c08129-7063-4fbf-b56c-9a5df8f49544" />
 |
| **What-If Simulator** | **FX Impact** |
| ![What-If Simulator]<img width="1305" height="723" alt="image" src="https://github.com/user-attachments/assets/9296d8ac-d393-4a80-b67a-9b531bfbb10d" />
 | ![FX Impact]<img width="1307" height="727" alt="image" src="https://github.com/user-attachments/assets/e073fc86-7e29-4846-a061-e2c442d0ea55" />
 |

All pages share a left panel with the currency slicer (single-select, default `EUR_CONSTANT`) and a dynamic label showing the range of mature cohorts behind the numbers (measure `Mature Cohort Range`). The last mature cohort is **Oct 2025**: with data to Oct 2026, it is the newest cohort with a full 12-month window.

### Data model

Tables loaded (BigQuery connector, Import mode): `fct_channel_scorecard`, `fct_channel_unit_economics`, `fct_cohort_ltv`, `dim_fx_month`, `dim_currency_view`, `fct_scenario_inputs`. Helper tables created in Power BI: `dim_channel` (Power Query: reference `fct_channel_scorecard`, remove `ALL`, keep distinct `acquisition_channel`), the four *What-if* parameter tables and `Bridge Steps` (entered manually; four rows for the waterfall on page 3).

| Relationship | Type |
|---|---|
| `dim_currency_view[currency_view]` → `fct_channel_scorecard`, `fct_channel_unit_economics`, `fct_cohort_ltv` (`currency_view`) | One-to-many, single direction |
| `dim_channel[acquisition_channel]` → the same three fact tables | One-to-many, single direction. `ALL` rows have no match; every measure excludes `ALL` explicitly |
| `dim_fx_month[month]` → `fct_channel_unit_economics[cohort_month]` | One-to-many, both direction (page 4: the month slicer and the rate line filter the cohort facts) |
| `status_rule` | Disconnected, static lookup table that explains the status rules on page 2 |
| *What-if* parameters, `Bridge Steps` | Disconnected (read through measures only) |

> **Important:**
> Every fact table holds each value three times (one per currency view). The currency slicer is therefore **single-select, required, default `EUR_CONSTANT`**, and every measure also pins the view with `Selected Currency`, so a missing selection can never triple a number.
> In page 2 the Acquisition Channel slicer is therefore **single-select, required.

### Layout

```text
PAGE 1 · Executive Overview
┌──────────────┬────────────────────────────────────────────────────────────┐
│ Currency ▼   │ Unit Economics | Executive Overview     [DAX headline box] │
│ Mature range │                                                            │
│              ├───────┬───────┬───────┬───────┬──────────┬────────┬────────┤
│              │Blended│LTV₁₂ₘ │LTV:CAC│ CM2 % │Channels  │Paid    │Loss-   │
│              │CAC    │(CM2)  │       │       │not paid  │back on │making  │
│              │       │       │       │       │back      │1st ord.│#       │
│              ├───────┴───────┴───────┴──┬────┴──────────┴────────┴────────┤
│              │ LTV:CAC by channel,      │ CM1 % · CM2 % · CM3 % by        │
│              │ coloured by status,      │ channel (the margin ladder)     │
│              │ 3:1 reference line       │                                 │
└──────────────┴──────────────────────────┴─────────────────────────────────┘

PAGE 2 · Cohort Explorer
┌──────────────┬────────────────────────────────────────────────────────────┐
│ Currency ▼   │ Retention triangle (matrix   │ Cohort table, mature only:  │
│ Channel ▼    │ heatmap): cohort month ×     │ CAC · LTV₁₂ₘ · LTV:CAC ·    │
│ Is paid back │ months since acquisition     │ payback · status            │
│ Is mature    ├──────────────────────────────┴─────────────────────────────┤
│              │ Payback curve: cumulative CM2 per customer vs CAC per      │
│              │ customer by month since acquisition (crossover = payback)  │
└──────────────┴────────────────────────────────────────────────────────────┘

PAGE 3 · What-If Simulator
┌──────────────┬────────────────────────────────────────────────────────────┐
│ Currency ▼   │ Sliders: Items per order Δ · Price Δ · Return Δ · CAC Δ    │
│ Channel ▼    ├──────────────────────────────┬─────────────────────────────┤
│              │ Current vs scenario:         │ Bridge (waterfall):         │
│              │ LTV:CAC · LTV₁₂ₘ · CAC       │ current CM2 → price →       │
│              │ + Max CAC at 3:1             │ basket → returns → scenario │
└──────────────┴──────────────────────────────┴─────────────────────────────┘

PAGE 4 · FX Impact (constant currency)
┌──────────────┬────────────────────────────────────────────────────────────┐
│ Month slicer │ Cards: net revenue at actual FX ·  │ Line: EUR per USD,    │
│ (no currency │ at constant FX · FX effect € · %   │ actual vs constant    │
│  slicer:     ├────────────────────────────────────┴───────────────────────┤
│  page uses   │ CM2 at actual vs constant FX by cohort month + FX effect % │
│  both views) │ Note: rates are real (ECB), business is synthetic          │
└──────────────┴────────────────────────────────────────────────────────────┘
```

### Page 1: Executive Overview

- **Executive headline box** (DAX): blended LTV:CAC, number of loss-making channels, best and weakest channel.
- **KPI cards:** Blended CAC · LTV₁₂ₘ (CM2) · LTV:CAC · CM2 % · Channels not paid back (within 12 months) · Channels paid back on the first order · Loss-making channels. Payback is shown as channel counts rather than a blended month, because the blended payback (0) hides the one channel that never pays back.
- **LTV:CAC by channel:** bar chart coloured by status, with a constant line at 3 (Analytics pane) as the target.
- **Margin ladder by channel:** clustered bars of CM1 %, CM2 % and CM3 %. CM1 → CM2 is what fulfilment, fees and returns take; CM2 → CM3 is what acquisition takes. CM3 % = (cumulative CM2 − acquisition cost) / net revenue over the 12-month window, on simulated CAC; a negative bar (Facebook) means the channel does not earn back its acquisition cost in the first year.

### Page 2: Cohort Explorer

- **Retention triangle:** matrix, rows `cohort_month`, columns `months_since_acq`, value `Retention Rate` as %. Month 0 is 100% by definition, so the colour scale is fixed at 0% to 10% (or month 0 is hidden); otherwise month 0 takes the whole scale and months 1 to 12 all look the same.
- **Cohort table:** from `fct_channel_unit_economics`, mature cohorts only; payback as a whole month, blank = not reached within 12 months. Cohort-level payback can be 0 while the pooled channel shows "not reached": a few strong cohorts do not offset the rest (Facebook in the screenshot).
- **Status rules:** the static table `status_rule` (Status, Rule) sits under the slicers, so a reader can see why a cohort is `WATCH` or `LOSS_MAKING` without opening the README.
- **Payback curve:** `months_since_acq` (0 to 12) on the axis, `Cum CM2 per Customer` as columns and `CAC per Customer (curve)` as a line, visual filter `is_mature = TRUE`. The month where the columns pass the line is the payback month. The curve jumps at month 0 and is nearly flat afterwards: most margin comes from the first order.

### Page 3: What-If Simulator

- Four *What-if* parameters, shown as %: items per order change (−20% to +30%), price change (−20% to +20%), return-rate change (−50% to +50%), CAC change (−50% to +50%), in 1% steps.
- **Items per order** (basket size) scales item-driven lines: revenue, COGS, payment fees, return costs. Per-order costs (shipping, packaging) stay fixed. **Price** scales revenue, refunds and percentage fees, not COGS. **Return rate** scales refunds, resale recovery and return handling.
- **Cards:** current vs scenario LTV:CAC, LTV₁₂ₘ and CAC, plus Max CAC at 3:1 (scenario CM2 per customer ÷ 3).
- **Bridge:** levers are applied in sequence (price, then basket, then returns), so the steps add up exactly to the scenario CM2. Applying each lever alone to the baseline would leave an unexplained interaction gap.
- Payback is not simulated: it needs the monthly curve, and a linear shortcut would be wrong because most margin arrives with the first order.

### Page 4: FX Impact

- **Cards:** net revenue of the mature cohorts (12-month window) at actual vs constant FX, and the FX effect in € and %. They are labelled *All-time* because they use the scorecard and ignore the month slicer. A positive effect means the dollar was on average stronger in the months the revenue was earned than at the constant base rate (0.8634 EUR per USD).
- **Rate line:** EUR per USD by month, actual vs constant base rate, from `dim_fx_month`; follows the month slicer.
- **CM2 at actual vs constant FX by cohort month:** clustered columns plus the FX effect in % as a dotted line with data labels. The relationship `dim_fx_month` → `fct_channel_unit_economics` lets the month slicer and the channel slicer filter it. Each bar is the 12-month CM2 of one acquisition cohort, converted month by month, so the FX effect at a cohort month reflects the rates of the following 12 months, not of the cohort month itself. That is why the effect is +6% to +10% for cohorts acquired in early 2024 and turns slightly negative (−0.4% to −1.1%) for 2025 cohorts, when the euro was back near the base rate.
- **Ratios:** under constant currency LTV:CAC equals the USD ratio; the gap to actual comes only from paying CAC in one month and earning margin over the next twelve. In the latest run it is 0.1 to 0.5%, so FX moves revenue and CM2 noticeably but barely moves the ratios.

### DAX measures

```dax
-- ===== Currency handling =====
Selected Currency = SELECTEDVALUE(dim_currency_view[currency_view], "EUR_CONSTANT")
Currency Symbol   = IF([Selected Currency] = "USD", "$", "€")

-- ===== Base totals (scorecard, mature cohorts, 12-month horizon; ALL excluded) =====
Customers        = CALCULATE(SUM(fct_channel_scorecard[customers]),              fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Acquisition Cost = CALCULATE(SUM(fct_channel_scorecard[acquisition_cost_total]), fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
CM2 Total        = CALCULATE(SUM(fct_channel_scorecard[cm2_total]),              fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Gross Revenue    = CALCULATE(SUM(fct_channel_scorecard[gross_revenue_total]),    fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Net Revenue      = CALCULATE(SUM(fct_channel_scorecard[net_revenue_total]),      fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
COGS             = CALCULATE(SUM(fct_channel_scorecard[cogs_total]),             fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
COGS Recovered   = CALCULATE(SUM(fct_channel_scorecard[cogs_recovered_total]),   fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Payment Fees     = CALCULATE(SUM(fct_channel_scorecard[payment_fee_total]),      fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Shipping         = CALCULATE(SUM(fct_channel_scorecard[shipping_total]),         fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Packaging        = CALCULATE(SUM(fct_channel_scorecard[packaging_total]),        fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Return Costs     = CALCULATE(SUM(fct_channel_scorecard[return_cost_total]),      fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Orders           = CALCULATE(SUM(fct_channel_scorecard[orders_total]),           fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Items            = CALCULATE(SUM(fct_channel_scorecard[items_total]),            fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])
Returned Items   = CALCULATE(SUM(fct_channel_scorecard[returned_items_total]),   fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency])

-- ===== KPIs (ratios of sums, never averages of ratios) =====
CAC                 = DIVIDE([Acquisition Cost], [Customers])
LTV 12m (CM2)        = DIVIDE([CM2 Total], [Customers])
LTV:CAC             = DIVIDE([CM2 Total], [Acquisition Cost])
CM3 per Customer (cohort, simulated) = [LTV 12m (CM2)] - [CAC]
CM2 %               = DIVIDE([CM2 Total], [Net Revenue])
CM3 % (cohort, simulated) = DIVIDE([CM2 Total] - [Acquisition Cost], [Net Revenue])
CM1 %               = DIVIDE([Net Revenue] - [COGS], [Net Revenue])
CM1-to-CM2 Gap pp   = [CM1 %] - [CM2 %]
AOV                 = DIVIDE([Gross Revenue], [Orders])
Return Rate         = DIVIDE([Returned Items], [Items])

Channels Evaluated =
CALCULATE(DISTINCTCOUNT(fct_channel_scorecard[acquisition_channel]),
          fct_channel_scorecard[acquisition_channel] <> "ALL",
          dim_currency_view[currency_view] = [Selected Currency])

Loss-making Channels =
CALCULATE(DISTINCTCOUNT(fct_channel_scorecard[acquisition_channel]),
          fct_channel_scorecard[status] = "LOSS_MAKING",
          fct_channel_scorecard[acquisition_channel] <> "ALL",
          dim_currency_view[currency_view] = [Selected Currency])

-- Status of the channel in the current row; "Mixed" when several channels are selected
Channel Status =
CALCULATE(SELECTEDVALUE(fct_channel_scorecard[status], "Mixed"),
          fct_channel_scorecard[acquisition_channel] <> "ALL",
          dim_currency_view[currency_view] = [Selected Currency])

-- Left-panel label: range of mature cohorts behind the numbers (follows the channel slicer)
Mature Cohort Range =
"Mature cohorts: " & FORMAT(CALCULATE(MIN(fct_cohort_ltv[cohort_month]), fct_cohort_ltv[is_mature] = true), "MMM YYYY") &
" - " &
FORMAT(CALCULATE(MAX(fct_cohort_ltv[cohort_month]), fct_cohort_ltv[is_mature] = true), "MMM YYYY")

-- ===== Cohort curves (fct_cohort_ltv; put months_since_acq on the axis) =====
Cum CM2 per Customer =
DIVIDE(
    CALCULATE(SUM(fct_cohort_ltv[cum_cm2]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]),
    CALCULATE(SUM(fct_cohort_ltv[cohort_size]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]))

CAC per Customer (curve) =
DIVIDE(
    CALCULATE(SUM(fct_cohort_ltv[cum_acquisition_cost]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]),
    CALCULATE(SUM(fct_cohort_ltv[cohort_size]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]))

Retention Rate =
DIVIDE(
    CALCULATE(SUM(fct_cohort_ltv[active_customers]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]),
    CALCULATE(SUM(fct_cohort_ltv[cohort_size]),
              fct_cohort_ltv[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = [Selected Currency]))

-- payback_months: 0 = recovered on the first order, BLANK = not within 12 months
Channels Paid Back on First Order =
COUNTROWS(
    FILTER(
        CALCULATETABLE(fct_channel_scorecard,
            fct_channel_scorecard[acquisition_channel] <> "ALL",
            dim_currency_view[currency_view] = [Selected Currency]),
        NOT ISBLANK(fct_channel_scorecard[payback_months])
            && fct_channel_scorecard[payback_months] = 0))

Channels Not Paid Back =
COUNTROWS(
    FILTER(
        CALCULATETABLE(fct_channel_scorecard,
            fct_channel_scorecard[acquisition_channel] <> "ALL",
            dim_currency_view[currency_view] = [Selected Currency]),
        ISBLANK(fct_channel_scorecard[payback_months])))

-- ===== Executive headline =====
Executive Headline =
VAR Eligible = FILTER(VALUES(dim_channel[acquisition_channel]), NOT ISBLANK([LTV:CAC]))
VAR Best  = MAXX(TOPN(1, Eligible, [LTV:CAC], DESC), dim_channel[acquisition_channel])
VAR Worst = MAXX(TOPN(1, Eligible, [LTV:CAC], ASC),  dim_channel[acquisition_channel])
VAR BestR  = CALCULATE([LTV:CAC], dim_channel[acquisition_channel] = Best)
VAR WorstR = CALCULATE([LTV:CAC], dim_channel[acquisition_channel] = Worst)
RETURN
    "Blended LTV:CAC is " & FORMAT([LTV:CAC], "0.0") & ":1 on contribution margin. "
    & [Loss-making Channels] & " of " & [Channels Evaluated] & " channels are loss-making. "
    & "Best: " & Best & " (" & FORMAT(BestR, "0.0") & ":1). "
    & "Weakest: " & Worst & " (" & FORMAT(WorstR, "0.0") & ":1)."

-- ===== What-if (Modeling > New parameter; name them Basket Change, Price Change,
--        Return Rate Change, CAC Change so each adds a [<name> Value] measure; format as %) =====
-- Per-customer components (shared by all scenario measures)
--   gross, refunds, COGS before resale recovery, recovered COGS, fees, shipping, packaging, return cost
-- Levers: s = basket (items per order), p = price, q = return rate. Shipping and packaging are per order: fixed.

Scenario CM2 (Price) =
VAR p = 1 + [Price Change Value]
VAR c = [Customers]
VAR gross = DIVIDE([Gross Revenue], c)          VAR refunds = DIVIDE([Gross Revenue] - [Net Revenue], c)
VAR cogsG = DIVIDE([COGS] + [COGS Recovered], c) VAR cogsRec = DIVIDE([COGS Recovered], c)
VAR fee   = DIVIDE([Payment Fees], c)           VAR ship    = DIVIDE([Shipping], c)
VAR pack  = DIVIDE([Packaging], c)              VAR retc    = DIVIDE([Return Costs], c)
RETURN (gross - refunds) * p - (cogsG - cogsRec) - fee * p - ship - pack - retc

Scenario CM2 (Price + Basket) =
VAR p = 1 + [Price Change Value]
VAR s = 1 + [Basket Change Value]
VAR c = [Customers]
VAR gross = DIVIDE([Gross Revenue], c)          VAR refunds = DIVIDE([Gross Revenue] - [Net Revenue], c)
VAR cogsG = DIVIDE([COGS] + [COGS Recovered], c) VAR cogsRec = DIVIDE([COGS Recovered], c)
VAR fee   = DIVIDE([Payment Fees], c)           VAR ship    = DIVIDE([Shipping], c)
VAR pack  = DIVIDE([Packaging], c)              VAR retc    = DIVIDE([Return Costs], c)
RETURN (gross - refunds) * s * p - (cogsG - cogsRec) * s - fee * s * p - ship - pack - retc * s

Scenario CM2 per Customer =
VAR p = 1 + [Price Change Value]
VAR s = 1 + [Basket Change Value]
VAR q = 1 + [Return Rate Change Value]
VAR c = [Customers]
VAR gross = DIVIDE([Gross Revenue], c)          VAR refunds = DIVIDE([Gross Revenue] - [Net Revenue], c)
VAR cogsG = DIVIDE([COGS] + [COGS Recovered], c) VAR cogsRec = DIVIDE([COGS Recovered], c)
VAR fee   = DIVIDE([Payment Fees], c)           VAR ship    = DIVIDE([Shipping], c)
VAR pack  = DIVIDE([Packaging], c)              VAR retc    = DIVIDE([Return Costs], c)
RETURN (gross * s * p - refunds * s * p * q) - (cogsG * s - cogsRec * s * q) - fee * s * p - ship - pack - retc * s * q

Scenario CAC          = [CAC] * (1 + [CAC Change Value])
Scenario LTV:CAC      = DIVIDE([Scenario CM2 per Customer], [Scenario CAC])
Delta LTV:CAC         = [Scenario LTV:CAC] - [LTV:CAC]
Max CAC at 3:1        = DIVIDE([Scenario CM2 per Customer], 3)

-- Bridge: levers applied in sequence, so the steps add up exactly to the scenario
Bridge Price Impact   = [Scenario CM2 (Price)] - [LTV 12m (CM2)]
Bridge Basket Impact  = [Scenario CM2 (Price + Basket)] - [Scenario CM2 (Price)]
Bridge Returns Impact = [Scenario CM2 per Customer] - [Scenario CM2 (Price + Basket)]

-- Waterfall: a disconnected table Bridge Steps (Step, Sort) with rows
--   Current CM2 (1) · Price (2) · Basket size (3) · Returns (4)
-- Category = Step (sorted by Sort), Y = Bridge Value, built-in Total column ON (= scenario CM2).
-- Do not add a "Scenario CM2" row: the waterfall would stack it as one more increase.
Bridge Value =
SWITCH(SELECTEDVALUE('Bridge Steps'[Step]),
    "Current CM2", [LTV 12m (CM2)],
    "Price",       [Bridge Price Impact],
    "Basket size", [Bridge Basket Impact],
    "Returns",     [Bridge Returns Impact])

-- ===== FX impact (ignore the currency slicer on purpose) =====
Net Revenue (Actual FX) =
CALCULATE(SUM(fct_channel_scorecard[net_revenue_total]),
          fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_ACTUAL")
Net Revenue (Constant FX) =
CALCULATE(SUM(fct_channel_scorecard[net_revenue_total]),
          fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_CONSTANT")
FX Effect on Net Revenue   = [Net Revenue (Actual FX)] - [Net Revenue (Constant FX)]
FX Effect % Net Revenue    = DIVIDE([FX Effect on Net Revenue], [Net Revenue (Constant FX)])

LTV:CAC (Actual FX) =
DIVIDE(
    CALCULATE(SUM(fct_channel_scorecard[cm2_total]), fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_ACTUAL"),
    CALCULATE(SUM(fct_channel_scorecard[acquisition_cost_total]), fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_ACTUAL"))
LTV:CAC (Constant FX) =
DIVIDE(
    CALCULATE(SUM(fct_channel_scorecard[cm2_total]), fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_CONSTANT"),
    CALCULATE(SUM(fct_channel_scorecard[acquisition_cost_total]), fct_channel_scorecard[acquisition_channel] <> "ALL", dim_currency_view[currency_view] = "EUR_CONSTANT"))
FX Effect on LTV:CAC   = [LTV:CAC (Actual FX)] - [LTV:CAC (Constant FX)]

-- CM2 by cohort month (page 4 chart). Must be an additive total, never a per-customer ratio:
-- summing ltv_12m_cm2 (CM2 per customer) across channels would add up five LTVs.
-- Use the cohort's CM2 total column (here cm2_total) or, if the table only has the ratio, LTV x customers.
CM2 (Actual FX) =
CALCULATE(SUM(fct_channel_unit_economics[cm2_total]),
          fct_channel_unit_economics[acquisition_channel] <> "ALL",
          fct_channel_unit_economics[is_mature] = TRUE(),
          dim_currency_view[currency_view] = "EUR_ACTUAL")
CM2 (Constant FX) =
CALCULATE(SUM(fct_channel_unit_economics[cm2_total]),
          fct_channel_unit_economics[acquisition_channel] <> "ALL",
          fct_channel_unit_economics[is_mature] = TRUE(),
          dim_currency_view[currency_view] = "EUR_CONSTANT")
FX Effect % on CM2 = DIVIDE([CM2 (Actual FX)], [CM2 (Constant FX)]) - 1
FX Effect % on LTV:CAC = DIVIDE([LTV:CAC (Actual FX)], [LTV:CAC (Constant FX)]) - 1
```

---

## 6. Automated Alerts (Make.com)

```text
[1. Schedule: Mon 07:00]
        ▼
[2. BigQuery module] ➔ flagged channels (WATCH / LOSS_MAKING), constant currency
        ▼
   Filter: flagged_channels > 0
        ▼
[3. OpenAI module] ➔ 3-sentence briefing: what is flagged, what changed, what to do
        ▼
[4. Email to Marketing & Finance]     [5. Slack #growth]
```

The query is [`sql/12_make_alert_query.sql`](sql/12_make_alert_query.sql). It returns one row with `flagged_channels`, `json_rows` and `html_table_rows`. Alerts use the **constant-currency** view so exchange-rate moves neither trigger nor hide an alert; the actual-rate ratio is passed along so the briefing can mention it when it differs materially. Full setup, prompts, test checklist and troubleshooting.

> All numbers are computed deterministically in SQL; the AI step only writes the narrative, and the prompt forbids numbers that are not in the JSON.
> **Staleness.** The data layer is a snapshot as of `as_of_date`, while the alert runs on the execution date. In production, rebuild `sql/05` to `sql/09` on a schedule before the alert runs.

---

## 7. Key Findings

Latest run (last full month 2026-10): 67,628 buyers in total, of which 45,655 sit in mature cohorts (acquired up to Oct 2025, so a complete 12-month window is observed) and make up the scorecard. Figures are in USD; the constant-currency view gives the same ratios. The dashboard shows them in EUR at the constant rate of 0.8634: blended CAC €19.52, LTV₁₂ₘ €28.30, LTV:CAC 1.45:1.

**Channel scorecard** (mature cohorts, 12-month horizon, simulated CAC)

| Channel | Customers | CAC | LTV₁₂ₘ (CM2) | LTV:CAC | Payback (months) | CM2 % | CM1 % | Return rate | Status |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| Search | 31,905 | $26.36 | $32.70 | 1.24 | 1 | 35.2% | 50.6% | 12.0% | `LOSS_MAKING` |
| Organic | 6,841 | $2.51 | $32.32 | 12.87 | 0 | 35.1% | 50.5% | 11.9% | `SCALE` |
| Facebook | 2,756 | $34.98 | $32.67 | 0.93 | not reached | 35.1% | 50.5% | 12.2% | `LOSS_MAKING` |
| Email | 2,264 | $17.95 | $32.42 | 1.81 | 0 | 35.0% | 50.5% | 12.2% | `LOSS_MAKING` |
| Display | 1,889 | $19.56 | $36.37 | 1.86 | 0 | 36.2% | 50.7% | 11.8% | `LOSS_MAKING` |
| **All (blended)** | 45,655 | $22.61 | $32.78 | 1.45 | 0 | 35.2% | 50.6% | 12.0% | `LOSS_MAKING` |

Payback 0 means the first order already recovers the acquisition cost.

| Check | Result |
|---|---|
| Ranking | Organic scores 12.9:1 on a $2.51 CAC. Search, Display and Email sit between 1.2:1 and 1.9:1. Facebook is below 1:1 and does not pay back within 12 months |
| LTV by channel | $32.3 to $36.4 (Display highest, on only 1,889 customers). The ranking is therefore set by CAC, which is simulated |
| Status | 4 of 5 channels and the blended ratio (1.45:1) are `LOSS_MAKING`; Organic is `SCALE`. A 3:1 ratio would need a CAC of about $10.9 or less, against $22.61 blended |
| Margin ladder | Blended CM1 is 50.6% and CM2 35.2%: fulfilment, payment fees and returns take about 15 points. The return rate is 12%. All of these are almost identical across channels |
| Repeat behaviour | About 1.2 orders per customer in 12 months, so most margin arrives with the first order. For that reason payback is 0 to 1 month whenever LTV:CAC is above 1, and it separates channels poorly; LTV:CAC drives the status |
| Email CAC | $17.95, of which roughly $13 is the 15% first-order promo and about $5 the simulated CPA |
| FX | At actual monthly rates LTV:CAC is 0.1 to 0.5% lower than at constant currency (blended 1.446 vs 1.450). The ratio effect is small; revenue is where FX shows (next row) |
| Margin ladder incl. CAC | CM3 % (CM2 after acquisition cost, over net revenue) runs from 32.4% for Organic to 6.8% for Search and −2.5% for Facebook: the same 35% CM2 ends very differently once acquisition is paid |
| What-if | Example on page 3 (EUR, all channels): 20% fewer items per order, prices +4%, return rate +10% and CAC +15% take LTV₁₂ₘ from €28.30 to €22.86 and LTV:CAC from 1.45 to 1.02. The basket is the biggest lever (about −€7 per customer), because shipping and packaging are per order and do not shrink with the basket. At the scenario, a 3:1 ratio would need CAC ≤ €7.62 (baseline: €9.43) |
| FX on revenue | Net revenue of the mature cohorts is €3.85M at actual rates vs €3.67M at constant: +€181K (+4.9%), because the dollar was on average stronger than the base rate from 2022 to early 2025 |
| Reconciliation | 154,151 non-cancelled items in staging = 154,151 in the economics table; net revenue ties; CM identity difference 0; cohort customers = buyers (67,628); no duplicate cohort cells; no missing FX months (rates 2019-01 to 2026-10, constant rate 0.8634 EUR per USD) |

**Reading the results.** In this synthetic data every channel brings customers who are worth about the same (roughly $33 of CM2 in the first year), so the ranking is a statement about the **simulated acquisition costs**, not about channel quality. What the project does show is the method: a CAC above about $33 loses money within the first year, one above about $11 misses the 3:1 target, and Facebook-like CACs push a channel below break-even. The margin ladder also matters: 15 points separate CM1 from CM2, which a gross-margin view would hide. Read all of this as a demonstration of the method, not as business conclusions.

---

## 8. Limitations

- **Synthetic data.** Behavioural patterns are smoother than real-world data, and the channel assigned to a customer carries little behavioural signal, so differences in LTV between channels are small. Differences in LTV:CAC between channels therefore come mainly from the simulated CAC.
- **Simulated inputs.** Acquisition spend, shipping, payment fees, packaging, return handling and the resale share of returns are assumptions. Conclusions about *relative* channel quality depend on them; sensitivity checks go in `docs/assumptions.md`.
- **Currency.** The dataset has no stated currency (USD assumed) and a single transaction currency. The ECB rates are real, the business is synthetic, so the FX effect demonstrates the method and is not a finding about a real shop. Months after the last published rate are forward-filled and flagged.
- **Repeat purchasing is thin.** Customers place about 1.2 orders in 12 months, so cohort curves are nearly flat after month 0 and payback is decided by the first order.
- **Seed calibration.** With the current seeds 4 of 5 channels are `LOSS_MAKING`, so the weekly alert flags them on every run. Treat statuses as illustrative until the seeds are calibrated or the sensitivity analysis is done.
- **Scope: no ad spend.** CAC is a simulated cost per new customer. Cohort CM3 (CM2 minus acquisition cost) exists on that basis, but ongoing performance (ROAS, MER, CM3 by period, campaign level) is out of scope because the dataset has no spend. It would be a separate project with real spend data.
- **Maturity.** Younger cohorts have less than 12 months of history and are flagged `is_mature = FALSE` rather than extrapolated; the scorecard pools mature cohorts only, so it lags the newest acquisition.
- **Cancelled items** are excluded entirely; items still `Processing` or `Shipped` count as sales.
- **What-if.** Simplified: per-order costs are held fixed, price changes do not change volume (no elasticity) and payback is not simulated.
- **Benchmarks.** The 3:1 LTV:CAC and payback thresholds are industry rules of thumb, not guarantees.
- **Validation.** Diagnostics D1 to D8 pass on the latest run (section 7); rerun `sql/11_diagnostics.sql` after any change to the seeds or the SQL.

---

## 9. How to Run

1. Create a BigQuery dataset named `unit_econ` in the **US** location (done by `00_snapshot_bronze.sql`).
2. Download the FX rates and load them:
   ```bash
   python scripts/load_fx.py
   bq load --location=US --source_format=CSV --skip_leading_rows=1 --replace \
     unit_econ.seed_fx_rates seeds/seed_fx_rates.csv month:DATE,eur_per_usd:FLOAT64,source:STRING
   ```
   `seed_fx_rates` must exist before step 4, so run `00` and `01` first, then the load, then `02` onwards.
3. Run `sql/00_snapshot_bronze.sql` and `sql/01_seed_assumptions.sql`.
4. Run `sql/02_seed_fx.sql` through `sql/10_fct_scenario_inputs.sql` in order.
5. Run `sql/11_diagnostics.sql`, resolve every check, and review the calibration view (D10). If every channel lands in one status, revisit the seeds, document the change in `docs/assumptions.md` and re-run `06` to `10`.
6. Build the report from sections 5 and the DAX above; build the Make.com scenario.

### Repository structure

```text
├── README.md
├── sql/            # 00_snapshot_bronze.sql ... 11_diagnostics.sql
├── scripts/        # load_fx.py (ECB monthly EUR/USD rates)
├── seeds/          # seed_fx_rates.csv (generated)
├── dashboard/      # screenshots, .pbix or link
├── docs/
│   └── assumptions.md
└── .github/workflows/   # optional: scheduled rebuild via GitHub Actions
```

## 10. References

**Currency**
- ECB Data Portal, euro foreign exchange reference rates (monthly averages): [data.ecb.europa.eu](https://data.ecb.europa.eu)

**Data**
- Dataset: BigQuery public dataset `bigquery-public-data.thelook_ecommerce`

---

**Author:** Jade Le · [Portfolio](https://dataanalystjade.wordpress.com/) · [GitHub](https://github.com/jade1508) · [LinkedIn](https://www.linkedin.com/in/jade-le/)

#DataAnalytics #UnitEconomics #LTV #CAC #BigQuery #PowerBI #Automation #OpenAIAPI
