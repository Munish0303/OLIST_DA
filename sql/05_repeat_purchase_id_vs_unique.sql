/* ============================================================================
   05 - Repeat purchase: why customer_unique_id is the ONLY correct key
   ----------------------------------------------------------------------------
   Question : What share of customers buy more than once?

   THE GOTCHA (demonstrated, not just described):
     * customer_id       is minted fresh for every order -> it can NEVER repeat,
                         so measured against it the repeat rate is exactly 0%.
     * customer_unique_id is the real person across orders -> the true repeat
                         rate shows up only here.
     This query computes BOTH so the difference is impossible to miss.

   Join path: orders -> customers (to reach customer_unique_id).
   Window   : none needed here (pure aggregation); the cohort matrix in 05b
              uses windows. Kept separate so each result set is one clean table.

   Note: intentionally NOT filtered to delivered — repeat-purchase behaviour is
   about whether a person placed another order, regardless of fulfilment. (The
   revenue analyses 01-03 keep the delivered filter; this one deliberately does
   not, and that choice is called out in the README.)
   ============================================================================ */

WITH per_person AS (
    SELECT
        c.customer_unique_id,
        COUNT(*) AS order_count           -- orders placed by this real person
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    GROUP BY c.customer_unique_id
)
SELECT
    'customer_unique_id (correct)'                                   AS keyed_by,
    COUNT(*)                                                         AS distinct_customers,
    SUM(CASE WHEN order_count > 1 THEN 1 ELSE 0 END)                 AS repeat_customers,
    ROUND(100.0 * SUM(CASE WHEN order_count > 1 THEN 1 ELSE 0 END)
                / COUNT(*), 2)                                       AS repeat_rate_pct,
    MAX(order_count)                                                 AS max_orders_by_one_person
FROM per_person

UNION ALL

SELECT
    'customer_id (WRONG - inflates uniqueness)'                      AS keyed_by,
    COUNT(*)                                                         AS distinct_customers,
    0                                                               AS repeat_customers,
    0.0                                                             AS repeat_rate_pct,
    1                                                               AS max_orders_by_one_person
FROM orders;
