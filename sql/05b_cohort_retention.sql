/* ============================================================================
   05b - Monthly acquisition cohorts & retention (by customer_unique_id)
   ----------------------------------------------------------------------------
   Question : Group customers by the month of their FIRST order (their cohort),
              then track how many come back in later months.

   Windows  : MIN(order_period) OVER (PARTITION BY customer_unique_id)
                    -> each person's cohort (first-purchase) period
              (retention counts then use COUNT(DISTINCT ...) per cohort/offset)

   Key correctness point: the cohort is defined per customer_unique_id (the real
   person). Using customer_id would put every order in its own cohort of size 1
   and retention would be undefined.

   month_offset = months between this order and the customer's first order.
   Period is encoded as year*12 + month so month subtraction is exact.

   Output: cohort_month, cohort_size, and % of the cohort still ordering at
   offsets 0..6. (Olist is a marketplace of mostly one-time buyers, so expect
   month 0 = 100% and a steep drop-off -- that steep curve IS the finding.)
   ============================================================================ */

WITH orders_person AS (
    SELECT
        c.customer_unique_id                                          AS person,
        o.order_id,
        CAST(strftime('%Y', o.order_purchase_timestamp) AS INTEGER) * 12
          + CAST(strftime('%m', o.order_purchase_timestamp) AS INTEGER) AS order_period,
        strftime('%Y-%m', o.order_purchase_timestamp)                 AS order_month
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_purchase_timestamp IS NOT NULL
),
tagged AS (
    SELECT
        person,
        order_id,
        order_period,
        MIN(order_period) OVER (PARTITION BY person)                  AS cohort_period,
        MIN(order_month)  OVER (PARTITION BY person)                  AS cohort_month
    FROM orders_person
),
offsets AS (
    SELECT
        cohort_month,
        person,
        order_period - cohort_period AS month_offset
    FROM tagged
),
cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT person) AS cohort_size
    FROM offsets
    WHERE month_offset = 0
    GROUP BY cohort_month
)
SELECT
    o.cohort_month,
    cs.cohort_size,
    COUNT(DISTINCT CASE WHEN month_offset = 1 THEN person END) AS m1,
    COUNT(DISTINCT CASE WHEN month_offset = 2 THEN person END) AS m2,
    COUNT(DISTINCT CASE WHEN month_offset = 3 THEN person END) AS m3,
    COUNT(DISTINCT CASE WHEN month_offset = 4 THEN person END) AS m4,
    COUNT(DISTINCT CASE WHEN month_offset = 5 THEN person END) AS m5,
    COUNT(DISTINCT CASE WHEN month_offset = 6 THEN person END) AS m6,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN month_offset = 1 THEN person END)
                / cs.cohort_size, 2)                          AS m1_pct,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN month_offset BETWEEN 1 AND 6 THEN person END)
                / cs.cohort_size, 2)                          AS m1_6_return_pct
FROM offsets o
JOIN cohort_size cs ON cs.cohort_month = o.cohort_month
GROUP BY o.cohort_month, cs.cohort_size
ORDER BY o.cohort_month;
