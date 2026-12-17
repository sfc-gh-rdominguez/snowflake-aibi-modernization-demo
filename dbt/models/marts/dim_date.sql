WITH days AS (
    SELECT DATEADD(day, SEQ4(), '2024-01-01'::DATE) AS date_day
    FROM TABLE(GENERATOR(ROWCOUNT => 1096))
)
SELECT
    date_day,
    DATE_TRUNC('week', date_day) AS week_start,
    DATE_TRUNC('month', date_day) AS month_start,
    DAYOFWEEKISO(date_day) AS day_of_week_num,
    DAYNAME(date_day) AS day_of_week,
    DAYOFWEEKISO(date_day) IN (6, 7) AS is_weekend
FROM days
