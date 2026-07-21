# Olist Brazilian E-Commerce — SQL Data Analysis

A SQL-first analytics project on the [Olist Brazilian E-Commerce](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)
public dataset (~100k orders, Sep 2016 – Oct 2018, across Brazilian marketplaces).
Every analysis is deliberately built on **multi-table joins + window functions** —
no single-table `GROUP BY` shortcuts.

The whole thing runs locally on **SQLite** (zero setup, no server) and is driven by
two small Python scripts.

---

## TL;DR — what the data says

| # | Analysis | Headline finding |
|---|----------|------------------|
| 01 | Monthly GMV, rolling 3-mo avg, MoM growth | Revenue grew ~10× over 2017, peaking at **R$988k in Nov 2017** (Black Friday); the 3-mo rolling average confirms real growth under the monthly noise. |
| 02 | Category revenue ranked per state (`DENSE_RANK`) | `health_beauty`, `watches_gifts` and `sports_leisure` top most states; the leader shifts by state (e.g. `computers_accessories` leads AP). |
| 03 | Top sellers, cumulative revenue share | Revenue is **not** hyper-concentrated — the #1 seller is just **1.7%** of GMV, and the top 20 (of ~2,970 sellers) together only **~21%**. Long-tail marketplace. |
| 04 | Delivery delay vs review score | **Late delivery clearly tanks ratings.** On-time orders avg **4.29★**; late orders avg **2.57★**, and **54%** of late orders get 1–2★. |
| 05 | Repeat purchase & cohort retention | True repeat rate is **3.12%** (by person), and 6-month cohort return is ~**2%** — Olist is overwhelmingly a **one-time-purchase** marketplace. |

Full numbers: [`outputs/REPORT.md`](outputs/REPORT.md) · raw CSVs in [`outputs/`](outputs/).

---

## The two gotchas this project bakes in

These are the traps that separate a correct analysis from a plausible-looking wrong one.

### 1. `customer_id` is per-order; `customer_unique_id` is the actual person

In Olist, a **new `customer_id` is minted for every order**. The real person is
`customer_unique_id` (in the `customers` table). Key cohort/retention off the wrong
column and repeat purchasing vanishes entirely.

This project proves it in [`sql/05_repeat_purchase_id_vs_unique.sql`](sql/05_repeat_purchase_id_vs_unique.sql):

| keyed by | distinct customers | repeat customers | repeat rate | max orders by one |
|---|---:|---:|---:|---:|
| `customer_unique_id` (correct) | 96,096 | 2,997 | **3.12%** | **17** |
| `customer_id` (wrong) | 99,441 | 0 | **0.00%** | 1 |

Same dataset, two answers. Only the first is real.

![Repeat rate: customer_id vs customer_unique_id](charts/05_repeat_gotcha.png)

### 2. Filter `order_status = 'delivered'` for revenue

Canceled / unavailable / shipped-but-not-arrived orders never realize revenue.
Counting them inflates GMV. Of 99,441 orders only **96,478 are `delivered`** —
the ~3% difference is exactly the noise that would pad every revenue chart.
All revenue analyses (01–03) apply `WHERE o.order_status = 'delivered'`.
*(Exception, by design: the repeat-purchase analysis 05 counts order **placement**,
not fulfilment, so it intentionally does not apply this filter — see the note in
that file.)*

---

## Dataset & schema

Nine CSVs in [`Olist_Brazilian_Eccomerce/`](Olist_Brazilian_Eccomerce/), loaded into
`olist.db` as nine tables. Core relationships used by the queries:

```
                      order_reviews (review_score)
                            |  order_id
                            v
customers ---customer_id--> orders ---order_id--> order_items ---product_id--> products
   |                          (status,                  |                          |
customer_unique_id        purchase_ts, est/actual   seller_id                product_category_name
(the real person)          delivery dates)             |                          |
                                                    sellers            category_translation (EN name)
```

| table | rows | grain |
|---|---:|---|
| `orders` | 99,441 | one row per order |
| `order_items` | 112,650 | one row per item within an order (revenue lives here: `price`, `freight_value`) |
| `order_payments` | 103,886 | payment installments per order |
| `order_reviews` | 99,224 | review per order |
| `customers` | 99,441 | per-order customer key + `customer_unique_id` |
| `products` | 32,951 | product attributes + Portuguese category |
| `sellers` | 3,095 | seller location |
| `geolocation` | 1,000,163 | zip-prefix → lat/lng |
| `category_translation` | 71 | Portuguese → English category |

> Revenue convention used throughout: **GMV = `SUM(order_items.price)`**. Freight is a
> logistics pass-through and is excluded from merchandise value.

---

## How to run

Requirements: Python 3.9+ with `pandas` and `tabulate` (`pip install pandas tabulate`).
SQLite ships with Python.

```bash
python build_db.py        # CSVs -> olist.db  (typed columns, NULLs, indexes)
python run_analysis.py    # runs sql/*.sql -> outputs/*.csv + outputs/REPORT.md
python make_charts.py     # renders the 5 charts in this README -> charts/*.png
```

Or run any single query directly:

```bash
sqlite3 olist.db < sql/04_delivery_delay_vs_review.sql
```

> **Portability:** the queries use only standard SQL window functions
> (`SUM/AVG/LAG/ROW_NUMBER/DENSE_RANK ... OVER`) plus SQLite's `strftime()` /
> `julianday()` for dates. To run on **PostgreSQL / BigQuery / Snowflake**, swap
> those two date functions for the engine's equivalents (`date_trunc` /
> `TIMESTAMP_DIFF` / `DATEDIFF`); the window logic is unchanged.

---

## Analyses & the window functions they use

| file | window functions |
|---|---|
| [`01_monthly_gmv_rolling_mom.sql`](sql/01_monthly_gmv_rolling_mom.sql) | `AVG() OVER (... ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)`, `LAG() OVER (ORDER BY month)` |
| [`02_category_revenue_rank_by_state.sql`](sql/02_category_revenue_rank_by_state.sql) | `DENSE_RANK() OVER (PARTITION BY state ORDER BY revenue DESC)`, `SUM() OVER (PARTITION BY state)` |
| [`03_top_sellers_cumulative_share.sql`](sql/03_top_sellers_cumulative_share.sql) | `SUM() OVER (ORDER BY revenue DESC ROWS UNBOUNDED PRECEDING)`, `ROW_NUMBER()`, `SUM() OVER ()` |
| [`04_delivery_delay_vs_review.sql`](sql/04_delivery_delay_vs_review.sql) / [`04b`](sql/04b_delivery_delay_buckets.sql) | date math via `julianday()`; conditional aggregation |
| [`05_repeat_purchase_id_vs_unique.sql`](sql/05_repeat_purchase_id_vs_unique.sql) | aggregation contrasting the two keys |
| [`05b_cohort_retention.sql`](sql/05b_cohort_retention.sql) | `MIN() OVER (PARTITION BY customer_unique_id)` for cohort assignment |

---

## Findings & recommendations

Each analysis pairs the *what* with a *so-what* — the decision it should drive.

### 01 — GMV trend

![Monthly GMV and 3-month rolling average](charts/01_gmv_trend.png)

Clear growth ramp through 2017; the 3-month rolling average smooths the spikes and
stays monotonically up until the late-2018 tail-off. The single biggest month is the
**Nov-2017 Black Friday spike (R$988k)**.
*Caveat:* the near-empty edge months (2016-09/12) make raw `mom_growth_pct` explode
(e.g. Jan-2017 vs a 1-order Dec-2016) — a textbook reason to read the **rolling
average**, not raw MoM %, at the series edges.

> **Recommendation:** plan inventory and seller-onboarding capacity around the Q4
> spike — November demand runs ~35% above the rolling trend. Track the rolling
> average as the growth KPI so seasonal noise doesn't trigger false alarms.

### 02 — Category revenue, ranked per state

![Category revenue by state heatmap](charts/02_category_by_state.png)

`DENSE_RANK` surfaces the top categories per state. **São Paulo (SP) alone dwarfs
every other state in every category** (it's the largest consumer market in Brazil),
while `health_beauty`, `watches_gifts` and `bed_bath_table` lead nationally. Smaller
northern states (AP, AM) over-index on computer categories.

> **Recommendation:** run category merchandising and paid-acquisition primarily
> against SP/RJ/MG (the top 3 states are the majority of GMV), but tailor the
> featured category by region — the #1 category is not the same everywhere.

### 03 — Seller concentration

![Seller revenue Pareto curve](charts/03_seller_pareto.png)

A **shallow Pareto curve**: no single seller dominates (top seller 1.7%, top 50 of
~2,970 ≈ 33%). Revenue is well-distributed, so no one seller is a single point of
failure.

> **Recommendation:** low concentration = low per-seller risk, but also no "hero"
> sellers to lean on. Growth levers here are *breadth* (recruiting and activating
> mid-tail sellers) rather than deepening a few key accounts.

### 04 — Delivery delay vs review score

![Review score by delivery-delay bucket](charts/04_delivery_vs_review.png)

The strongest signal in the dataset. Rating decays **monotonically** with lateness:
early ≈ 4.3★ → 1–5 days late 3.5★ → 6–15 days late 1.8★ → 15+ days late 1.7★. Overall,
late orders average **2.57★ vs 4.29★** for on-time, and **54% of late orders draw a
1–2★ review**.

> **Recommendation:** delivery speed vs the *promised* estimate is the #1 lever on
> satisfaction. Two concrete moves: (1) pad estimated-delivery dates so the platform
> under-promises and over-delivers — "early" orders barely lose any stars; (2) build
> a proactive alert + goodwill flow for orders trending 6+ days late, where the 1–2★
> risk explodes.

### 05 — Repeat purchase & retention

![Repeat rate gotcha](charts/05_repeat_gotcha.png)

Repeat behavior is rare (**3.12%** of real customers) and 6-month cohort return
hovers around **2%** (see [`05b_cohort_retention.sql`](sql/05b_cohort_retention.sql)).
Olist's growth in this window is **acquisition-driven, not retention-driven** — and
you only *see* that by keying on `customer_unique_id`.

> **Recommendation:** with retention this low, LTV is essentially first-order value,
> so CAC discipline matters more than loyalty programs today. The upside opportunity
> is a post-purchase win-back flow: even lifting repeat rate from 3% to 5% is a
> ~65% increase in returning customers.

---

## Project layout

```
Olist_SQL_DA/
├── Olist_Brazilian_Eccomerce/   # 9 source CSVs
├── build_db.py                  # CSV -> olist.db (types, NULLs, indexes)
├── run_analysis.py              # runs sql/*.sql -> outputs/
├── make_charts.py               # renders charts/*.png for this README
├── sql/                         # 7 analysis queries (documented)
├── outputs/                     # generated CSVs + REPORT.md
├── charts/                      # generated PNG charts
├── olist.db                     # generated SQLite database
└── README.md
```

---

## Tools

SQLite · SQL (window functions) · Python (pandas, matplotlib) — all local, no cloud
account or server required.
