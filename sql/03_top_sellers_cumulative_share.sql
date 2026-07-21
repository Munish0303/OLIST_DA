/* ============================================================================
   03 - Top sellers with cumulative revenue share (revenue concentration)
   ----------------------------------------------------------------------------
   Question : How concentrated is GMV among sellers? What share of total
              revenue do the top-N sellers account for? (Pareto / 80-20 check.)

   Windows  : SUM(revenue) OVER (ORDER BY revenue DESC ROWS UNBOUNDED PRECEDING)
                                                              -> running cumulative revenue
              SUM(revenue) OVER ()                            -> grand total
              ROW_NUMBER() OVER (ORDER BY revenue DESC)       -> seller rank

   Join path: order_items -> orders (delivered filter) ; grouped by seller_id.

   Gotchas baked in:
     * order_status = 'delivered' only.
     * cumulative share = running_total / grand_total, so the last row is 100%.
   ============================================================================ */

WITH seller_rev AS (
    SELECT
        oi.seller_id,
        SUM(oi.price)               AS revenue,
        COUNT(DISTINCT o.order_id)  AS orders
    FROM order_items oi
    JOIN orders o ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY oi.seller_id
),
ranked AS (
    SELECT
        seller_id,
        ROUND(revenue, 2) AS revenue,
        orders,
        ROW_NUMBER() OVER (ORDER BY revenue DESC)                     AS seller_rank,
        ROUND(SUM(revenue) OVER (ORDER BY revenue DESC
                                 ROWS UNBOUNDED PRECEDING), 2)        AS cumulative_revenue,
        ROUND(100.0 * SUM(revenue) OVER (ORDER BY revenue DESC
                                         ROWS UNBOUNDED PRECEDING)
                    / SUM(revenue) OVER (), 2)                        AS cumulative_pct
    FROM seller_rev
)
SELECT *
FROM ranked
WHERE seller_rank <= 20      -- top 20 sellers; the cumulative_pct column still
ORDER BY seller_rank;        -- reflects their share of the FULL seller base.
