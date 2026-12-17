-- Hand-written answer to every demo question, computed from the marts without the semantic view.
-- just answers compares this output with tests/expected_answers.csv; just check compares Cortex Analyst with it.
-- Reporting month for every question: November 2026 (the last complete month).

USE ROLE ACTIVITY_DEMO_ADMIN;
USE WAREHOUSE ACTIVITY_DEMO_WH;
USE SCHEMA <% db %>.ANALYTICS;

WITH nov AS (
    SELECT * FROM fct_user_activity_daily
    WHERE activity_date BETWEEN '2026-11-01' AND '2026-11-30'
),
answers AS (
    SELECT 'mau' AS question_id, 'How many monthly active users did we have in November 2026?' AS question,
           COUNT(DISTINCT user_id)::VARCHAR AS answer
    FROM nov

    UNION ALL
    SELECT 'stickiness', 'What was DAU/MAU stickiness in November 2026, as a percentage?',
           TO_VARCHAR(ROUND(100 * AVG(dau) / (SELECT COUNT(DISTINCT user_id) FROM nov), 1))
    FROM (SELECT activity_date, COUNT(DISTINCT user_id) AS dau FROM nov GROUP BY activity_date)

    UNION ALL
    SELECT 'new_users', 'How many users were active for the first time in November 2026?',
           COUNT(DISTINCT user_id)::VARCHAR
    FROM nov
    WHERE is_first_active_day

    UNION ALL
    SELECT 'top_plan', 'Which plan had the most monthly active users in November 2026?', plan
    FROM (
        SELECT a.plan, COUNT(DISTINCT n.user_id) AS mau
        FROM nov n
        JOIN dim_account a ON a.account_id = n.account_id
        GROUP BY a.plan
        ORDER BY mau DESC
        LIMIT 1
    )

    UNION ALL
    SELECT 'ai_adoption', 'What percentage of November 2026 monthly active users used the AI assistant?',
           TO_VARCHAR(ROUND(100 * COUNT(DISTINCT IFF(ai_events > 0, user_id, NULL)) / COUNT(DISTINCT user_id), 1))
    FROM nov

    UNION ALL
    SELECT 'peak_hour', 'Which hour of the day has the most events on weekdays?', TO_VARCHAR(event_hour)
    FROM (
        SELECT e.event_hour, COUNT(*) AS events
        FROM fct_events e
        JOIN dim_date d ON d.date_day = e.event_date
        WHERE NOT d.is_weekend
        GROUP BY e.event_hour
        ORDER BY events DESC
        LIMIT 1
    )
)
SELECT question_id, question, answer FROM answers ORDER BY question_id;
