SELECT user_id, activity_date
FROM {{ ref('fct_user_activity_daily') }}
GROUP BY user_id, activity_date
HAVING COUNT(*) > 1
