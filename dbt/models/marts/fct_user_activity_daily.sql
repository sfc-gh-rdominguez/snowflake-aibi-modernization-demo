-- One row per user per day the user was active
SELECT
    e.user_id,
    e.account_id,
    e.event_date AS activity_date,
    COUNT(*) AS events,
    COUNT(DISTINCT e.session_id) AS sessions,
    COUNT_IF(e.event_type = 'ask_ai') AS ai_events,
    e.event_date = MIN(e.event_date) OVER (PARTITION BY e.user_id) AS is_first_active_day
FROM {{ ref('fct_events') }} e
GROUP BY
    e.user_id,
    e.account_id,
    e.event_date
