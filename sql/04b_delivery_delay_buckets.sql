/* ============================================================================
   04b - Review score by how early / late the order arrived (day buckets)
   ----------------------------------------------------------------------------
   Same join + filters as 04. Buckets the actual-vs-estimated gap so we can see
   whether the rating decays gradually as orders run later.

   delay_days = actual_delivered - estimated_delivery   ( > 0 => late )
   ============================================================================ */

WITH delivered AS (
    SELECT
        r.review_score,
        julianday(o.order_delivered_customer_date)
            - julianday(o.order_estimated_delivery_date) AS delay_days
    FROM orders o
    JOIN order_reviews r ON r.order_id = o.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_estimated_delivery_date IS NOT NULL
      AND r.review_score IS NOT NULL
),
bucketed AS (
    SELECT
        review_score,
        CASE
            WHEN delay_days <= -10 THEN '1_early_10plus_days'
            WHEN delay_days <   0  THEN '2_early_0_to_10_days'
            WHEN delay_days =  0   THEN '3_exactly_on_estimate'
            WHEN delay_days <= 5   THEN '4_late_1_to_5_days'
            WHEN delay_days <= 15  THEN '5_late_6_to_15_days'
            ELSE                        '6_late_15plus_days'
        END AS delay_bucket
    FROM delivered
)
SELECT
    delay_bucket,
    COUNT(*)                    AS orders,
    ROUND(AVG(review_score), 3) AS avg_review_score,
    ROUND(100.0 * AVG(CASE WHEN review_score <= 2 THEN 1.0 ELSE 0 END), 1)
                                AS pct_1_or_2_star
FROM bucketed
GROUP BY delay_bucket
ORDER BY delay_bucket;
