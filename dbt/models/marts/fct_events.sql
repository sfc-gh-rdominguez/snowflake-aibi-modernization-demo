-- One row per product event
SELECT
    e.event_id,
    e.user_id,
    u.account_id,
    e.session_id,
    e.event_ts,
    e.event_ts::DATE AS event_date,
    HOUR(e.event_ts) AS event_hour,
    e.event_type,
    e.client
FROM {{ ref('stg_events') }} e
JOIN {{ ref('stg_users') }} u
    ON u.user_id = e.user_id
