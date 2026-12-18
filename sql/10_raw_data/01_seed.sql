-- Synthetic source data for the Monthly Active Users demo. Deterministic: every value comes from HASH() of
-- stable keys, so a rebuild produces identical rows. Run with: snow sql -f ... -D db=<DATABASE>
--   RAW.ACCOUNTS  300 customer accounts (plan, region, industry)
--   RAW.USERS     5,000 users across those accounts, with signup and (for some) churn dates
--   RAW.EVENTS    product events from 2025-12-01 through 2026-12-16

USE ROLE ACTIVITY_DEMO_ADMIN;
USE WAREHOUSE ACTIVITY_DEMO_WH;
USE SCHEMA <% db %>.RAW;

-- u(key, salt): a stable uniform number in [0, 1)
CREATE OR REPLACE FUNCTION U(K VARCHAR, SALT VARCHAR)
  RETURNS FLOAT
  AS 'MOD(ABS(HASH(K, SALT)), 1000000)::FLOAT / 1000000';

CREATE OR REPLACE TABLE ACCOUNTS AS
WITH a AS (
  SELECT SEQ4() + 1 AS n FROM TABLE(GENERATOR(ROWCOUNT => 300))
)
SELECT
  'A' || LPAD(n, 4, '0') AS account_id,
  INITCAP(ARRAY_CONSTRUCT('north', 'blue', 'summit', 'harbor', 'cedar', 'atlas', 'bright', 'iron', 'maple', 'nova')[MOD(n, 10)]::VARCHAR)
    || ' ' || INITCAP(ARRAY_CONSTRUCT('labs', 'systems', 'logistics', 'health', 'retail', 'capital', 'works', 'media')[MOD(FLOOR(n / 10), 8)]::VARCHAR)
    || ' ' || n AS account_name,
  CASE WHEN U(n, 'plan') < 0.50 THEN 'Free' WHEN U(n, 'plan') < 0.85 THEN 'Team' ELSE 'Enterprise' END AS plan,
  CASE WHEN U(n, 'region') < 0.45 THEN 'North America' WHEN U(n, 'region') < 0.75 THEN 'EMEA'
       WHEN U(n, 'region') < 0.92 THEN 'APAC' ELSE 'LATAM' END AS region,
  ARRAY_CONSTRUCT('Software', 'Financial Services', 'Healthcare', 'Retail', 'Manufacturing', 'Media')[FLOOR(U(n, 'industry') * 6)::INT]::VARCHAR AS industry,
  DATEADD(day, FLOOR(U(n, 'created') * 1000), '2024-01-01'::DATE)::TIMESTAMP_NTZ AS created_at
FROM a;

CREATE OR REPLACE TABLE USERS AS
WITH u AS (
  SELECT SEQ4() + 1 AS n FROM TABLE(GENERATOR(ROWCOUNT => 5000))
),
base AS (
  SELECT
    n,
    'A' || LPAD(1 + FLOOR(U(n, 'acct') * 300), 4, '0') AS account_id,
    -- Signups skew recent (sqrt), spanning 2024-06-01 to 2026-12-10
    DATEADD(day, FLOOR(SQRT(U(n, 'signup')) * 922), '2024-06-01'::DATE) AS signup_date
  FROM u
)
SELECT
  'U' || LPAD(b.n, 5, '0') AS user_id,
  b.account_id,
  'user' || b.n || '@example.com' AS email,
  ARRAY_CONSTRUCT('Analyst', 'Engineer', 'Manager', 'Executive', 'Admin')[FLOOR(U(b.n, 'role') * 5)::INT]::VARCHAR AS job_role,
  DATEADD(minute, FLOOR(U(b.n, 'signup_min') * 1440), GREATEST(b.signup_date, a.created_at::DATE)::TIMESTAMP_NTZ) AS signup_at,
  -- About 1 in 4 users stop using the product 30–330 days after signing up
  IFF(U(b.n, 'churn') < 0.25, DATEADD(day, 30 + FLOOR(U(b.n, 'churn_day') * 300), GREATEST(b.signup_date, a.created_at::DATE)), NULL) AS churned_on
FROM base b
JOIN ACCOUNTS a ON a.account_id = b.account_id;

CREATE OR REPLACE TABLE EVENTS AS
WITH days AS (
  SELECT DATEADD(day, SEQ4(), '2025-12-01'::DATE) AS d
  FROM TABLE(GENERATOR(ROWCOUNT => 381))
),
user_days AS (
  SELECT
    u.user_id,
    d.d,
    -- Engagement: a per-user propensity, scaled by plan, weekday and the year-end holiday dip
    (0.04 + 0.55 * POWER(U(u.user_id, 'engagement'), 2))
      * CASE a.plan WHEN 'Enterprise' THEN 1.3 WHEN 'Team' THEN 1.0 ELSE 0.6 END
      * CASE WHEN DAYOFWEEKISO(d.d) IN (6, 7) THEN 0.25 WHEN DAYOFWEEKISO(d.d) = 5 THEN 0.8 ELSE 1.0 END
      * IFF(d.d BETWEEN '2025-12-22' AND '2026-01-02', 0.5, 1.0) AS p_active,
    -- AI assistant adoption ramps from about 5% to 45% of users over the year; adopters send a quarter of their events to it
    IFF(U(u.user_id, 'ai_adopter') < 0.05 + 0.40 * DATEDIFF(day, '2025-12-01', d.d) / 380.0, 0.25, 0) AS p_ai
  FROM USERS u
  JOIN ACCOUNTS a ON a.account_id = u.account_id
  JOIN days d
    ON d.d >= u.signup_at::DATE
   AND (u.churned_on IS NULL OR d.d < u.churned_on)
),
active AS (
  SELECT user_id, d, p_ai, 1 + FLOOR(U(user_id || d, 'n_events') * 8) AS n_events
  FROM user_days
  WHERE U(user_id || d, 'active') < p_active
),
slots AS (
  SELECT SEQ4() + 1 AS k FROM TABLE(GENERATOR(ROWCOUNT => 8))
),
ev AS (
  SELECT
    a.user_id,
    a.d,
    s.k,
    a.p_ai,
    a.user_id || '-' || TO_CHAR(a.d, 'YYYYMMDD') || '-' || s.k AS key,
    -- Working-hours bell curve on weekdays, flatter midday curve on weekends
    IFF(DAYOFWEEKISO(a.d) IN (6, 7),
        10 + FLOOR((U(a.user_id || a.d || s.k, 'h1') + U(a.user_id || a.d || s.k, 'h2')) * 5),
        7 + FLOOR((U(a.user_id || a.d || s.k, 'h1') + U(a.user_id || a.d || s.k, 'h2') + U(a.user_id || a.d || s.k, 'h3')) * 4)) AS hr
  FROM active a
  JOIN slots s ON s.k <= a.n_events
)
SELECT
  'E' || ABS(HASH(key)) AS event_id,
  user_id,
  user_id || '-' || TO_CHAR(d, 'YYYYMMDD') || '-' || CEIL(k / 3) AS session_id,
  DATEADD(second, FLOOR(U(key, 'sec') * 3600), DATEADD(hour, hr, d::TIMESTAMP_NTZ)) AS event_ts,
  CASE
    WHEN k = 1 THEN 'login'
    WHEN U(key, 'type') < p_ai THEN 'ask_ai'
    ELSE ARRAY_CONSTRUCT('view_dashboard', 'view_dashboard', 'run_query', 'run_query', 'run_query',
                         'create_report', 'share_report', 'export_data')[FLOOR(U(key, 'type2') * 8)::INT]::VARCHAR
  END AS event_type,
  CASE WHEN U(key, 'client') < 0.70 THEN 'web' WHEN U(key, 'client') < 0.90 THEN 'desktop' ELSE 'mobile' END AS client
FROM ev;
