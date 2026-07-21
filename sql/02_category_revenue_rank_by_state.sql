/* ============================================================================
   02 - Revenue by product category, ranked within each customer state
   ----------------------------------------------------------------------------
   Question : In every state, which product categories drive the most revenue?
              (i.e. the top-selling category in SP may differ from BA / RS.)

   Window   : DENSE_RANK() OVER (PARTITION BY customer_state ORDER BY revenue DESC)

   Join path (5 tables):
       order_items -> orders  (status + order_id)
                   -> customers (customer_state)   via orders.customer_id
                   -> products  (product_category_name)
                   -> category_translation (English category name)

   Gotchas baked in:
     * order_status = 'delivered' only.
     * A product with a missing category still counts as revenue but is labelled
       '(unknown)' via COALESCE so it is never silently dropped.
     * Output keeps the top 3 categories per state for readability; drop the
       final WHERE to see the full ranking.
   ============================================================================ */

WITH cat_state AS (
    SELECT
        c.customer_state                                              AS state,
        COALESCE(t.product_category_name_english,
                 p.product_category_name, '(unknown)')                AS category,
        SUM(oi.price)                                                 AS revenue,
        COUNT(DISTINCT o.order_id)                                    AS orders
    FROM order_items oi
    JOIN orders    o ON o.order_id    = oi.order_id
    JOIN customers c ON c.customer_id = o.customer_id
    LEFT JOIN products p ON p.product_id = oi.product_id
    LEFT JOIN category_translation t
           ON t.product_category_name = p.product_category_name
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_state, category
),
ranked AS (
    SELECT
        state,
        category,
        ROUND(revenue, 2) AS revenue,
        orders,
        DENSE_RANK() OVER (PARTITION BY state ORDER BY revenue DESC) AS rank_in_state,
        ROUND(100.0 * revenue
              / SUM(revenue) OVER (PARTITION BY state), 1)          AS pct_of_state_revenue
    FROM cat_state
)
SELECT *
FROM ranked
WHERE rank_in_state <= 3
ORDER BY state, rank_in_state;
