/* ============================================================================
   04 - Does late delivery hurt review scores?
   ----------------------------------------------------------------------------
   Question : Compare actual delivery date vs the estimated date. When an order
              lands late, does the customer's review score drop?

   Metric   : delivery_delay_days = actual_delivered - estimated_delivery
              ( > 0  => LATE ,  <= 0 => on time / early )
              julianday() does the date arithmetic on the TEXT timestamps.

   Join path: orders -> order_reviews (one review per order).

   Gotchas baked in:
     * order_status = 'delivered' only (an order must have actually arrived to
       have an actual-vs-estimate gap and a delivery experience to rate).
     * 8 delivered orders have a NULL actual-delivery date -> excluded via
       IS NOT NULL so they cannot distort the averages.

   This file = the headline on-time vs late comparison.
   See 04b for the finer day-bucket breakdown.
   ============================================================================ */
WITH delivered AS (
    SELECT
        o.order_id,
        r.review_score,
        julianday(o.order_delivered_customer_date)
            - julianday(o.order_estimated_delivery_date) AS delay_days
    FROM orders o
    JOIN order_reviews r ON r.order_id = o.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_estimated_delivery_date IS NOT NULL
      AND r.review_score IS NOT NULL
)
SELECT
    CASE WHEN delay_days > 0 THEN '2_late'
         ELSE '1_on_time_or_early' END              AS delivery_outcome,
    COUNT(*)                                         AS orders,
    ROUND(AVG(review_score), 3)                      AS avg_review_score,
    ROUND(100.0 * AVG(CASE WHEN review_score <= 2 THEN 1.0 ELSE 0 END), 1)
                                                     AS pct_1_or_2_star,
    ROUND(100.0 * AVG(CASE WHEN review_score = 5 THEN 1.0 ELSE 0 END), 1)
                                                     AS pct_5_star
FROM delivered
GROUP BY delivery_outcome
ORDER BY delivery_outcome;
