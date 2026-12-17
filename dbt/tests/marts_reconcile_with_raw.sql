-- Every RAW event lands in fct_events, and daily activity sums back to the same total
SELECT 'events' AS check_name
WHERE (SELECT COUNT(*) FROM {{ source('raw', 'events') }}) != (SELECT COUNT(*) FROM {{ ref('fct_events') }})
UNION ALL
SELECT 'daily'
WHERE (SELECT COUNT(*) FROM {{ ref('fct_events') }}) != (SELECT SUM(events) FROM {{ ref('fct_user_activity_daily') }})
