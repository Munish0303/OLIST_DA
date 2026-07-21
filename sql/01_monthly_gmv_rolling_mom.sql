/* ============================================================================
   01 - Monthly GMV, rolling 3-month average, and MoM growth
   ----------------------------------------------------------------------------
   Question : How does merchandise revenue trend month over month, and is the
              trend still up once we smooth out the monthly noise?

   Windows  : AVG(...) OVER (... ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)  -> rolling 3-mo
              LAG(...)  OVER (ORDER BY month)                               -> MoM growth

   Gotchas baked in:
     * order_status = 'delivered' only. Canceled / unavailable orders never
       produce revenue, so counting them would inflate GMV.
     * GMV is summed from order_items.price (the item revenue). Freight is a
       pass-through logistics cost and is excluded from merchandise value.
     * Joins order_items -> orders to reach the order status + purchase date.
   ============================================================================ */

WITH monthly AS (
    SELECT
        strftime('%Y-%m', o.order_purchase_timestamp) AS order_month,
        SUM(oi.price)                                  AS gmv,
        COUNT(DISTINCT o.order_id)                     AS orders
    FROM order_items oi
    JOIN orders o ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_purchase_timestamp IS NOT NULL
    GROUP BY order_month
)
SELECT
    order_month,
    ROUND(gmv, 2)                                                    AS gmv,
    orders,
    ROUND(
        AVG(gmv) OVER (ORDER BY order_month
                       ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS gmv_3mo_rolling_avg,
    ROUND(gmv - LAG(gmv) OVER (ORDER BY order_month), 2)             AS mom_change,
    ROUND(
        100.0 * (gmv - LAG(gmv) OVER (ORDER BY order_month))
              / NULLIF(LAG(gmv) OVER (ORDER BY order_month), 0), 1)  AS mom_growth_pct
FROM monthly
ORDER BY order_month;
