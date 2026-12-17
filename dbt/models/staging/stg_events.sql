SELECT
    event_id,
    user_id,
    session_id,
    event_ts,
    event_type,
    client
FROM {{ source('raw', 'events') }}
