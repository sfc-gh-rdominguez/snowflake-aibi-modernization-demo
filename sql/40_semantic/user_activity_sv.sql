-- USER_ACTIVITY_SV: the single governed definition of every metric the dashboard, Cortex Analyst and the
-- managed MCP server use. Run with: snow sql -f ... -D db=<DATABASE>

USE ROLE ACTIVITY_DEMO_ADMIN;
USE WAREHOUSE ACTIVITY_DEMO_WH;
USE SCHEMA <% db %>.ANALYTICS;

CREATE OR REPLACE SEMANTIC VIEW USER_ACTIVITY_SV

  TABLES (
    activity AS FCT_USER_ACTIVITY_DAILY
      PRIMARY KEY (user_id, activity_date)
      WITH SYNONYMS ('daily activity', 'active days')
      COMMENT = 'One row per user per day the user was active',
    events AS FCT_EVENTS
      PRIMARY KEY (event_id)
      WITH SYNONYMS ('product events', 'actions')
      COMMENT = 'One row per product event',
    users AS DIM_USER
      PRIMARY KEY (user_id)
      COMMENT = 'One row per user',
    accounts AS DIM_ACCOUNT
      PRIMARY KEY (account_id)
      WITH SYNONYMS ('customers', 'companies')
      COMMENT = 'One row per customer account',
    dates AS DIM_DATE
      PRIMARY KEY (date_day)
      COMMENT = 'Calendar'
  )

  RELATIONSHIPS (
    activity_to_user    AS activity (user_id)       REFERENCES users,
    activity_to_account AS activity (account_id)    REFERENCES accounts,
    activity_to_date    AS activity (activity_date) REFERENCES dates,
    event_to_user       AS events (user_id)         REFERENCES users,
    event_to_account    AS events (account_id)      REFERENCES accounts,
    event_to_date       AS events (event_date)      REFERENCES dates
  )

  FACTS (
    activity.events_in_day AS events COMMENT = 'Events the user sent that day',
    activity.sessions_in_day AS sessions COMMENT = 'Sessions the user started that day',
    activity.ai_events_in_day AS ai_events COMMENT = 'AI assistant requests the user sent that day'
  )

  DIMENSIONS (
    dates.date AS date_day
      WITH SYNONYMS ('day', 'activity date')
      COMMENT = 'Calendar day',
    dates.week AS week_start
      COMMENT = 'Monday of the week',
    dates.month AS month_start
      WITH SYNONYMS ('calendar month')
      COMMENT = 'First day of the month. Filter or group by this for monthly metrics such as MAU',
    dates.day_of_week AS day_of_week
      COMMENT = 'Three-letter day name, Mon through Sun',
    dates.day_of_week_num AS day_of_week_num
      COMMENT = 'ISO day number, 1 = Monday through 7 = Sunday',
    dates.is_weekend AS is_weekend
      COMMENT = 'TRUE on Saturday and Sunday',
    accounts.account_name AS account_name
      WITH SYNONYMS ('customer', 'company')
      COMMENT = 'Customer account name',
    accounts.plan AS plan
      WITH SYNONYMS ('tier', 'subscription')
      COMMENT = 'Subscription plan: Free, Team or Enterprise',
    accounts.region AS region
      COMMENT = 'North America, EMEA, APAC or LATAM',
    accounts.industry AS industry
      COMMENT = 'Customer industry',
    users.job_role AS job_role
      WITH SYNONYMS ('persona', 'role')
      COMMENT = 'Analyst, Engineer, Manager, Executive or Admin',
    users.signup_month AS signup_month
      WITH SYNONYMS ('cohort')
      COMMENT = 'Month the user signed up',
    events.event_type AS event_type
      WITH SYNONYMS ('action', 'feature')
      COMMENT = 'login, view_dashboard, run_query, create_report, share_report, export_data or ask_ai (the AI assistant)',
    events.client AS client
      WITH SYNONYMS ('platform', 'device')
      COMMENT = 'web, desktop or mobile',
    events.event_hour AS event_hour
      WITH SYNONYMS ('hour of day')
      COMMENT = 'Hour of the day the event happened, 0-23'
  )

  METRICS (
    activity.active_users AS COUNT(DISTINCT activity.user_id)
      WITH SYNONYMS ('MAU', 'monthly active users', 'DAU', 'daily active users', 'WAU', 'active users')
      COMMENT = 'Distinct users with at least one event in the period. MAU when grouped or filtered by month, DAU by date',
    activity.new_users AS COUNT(DISTINCT IFF(activity.is_first_active_day, activity.user_id, NULL))
      WITH SYNONYMS ('new active users', 'first-time users')
      COMMENT = 'Users whose first active day ever falls in the period',
    activity.average_dau AS COUNT(*) / NULLIF(COUNT(DISTINCT activity.activity_date), 0)
      WITH SYNONYMS ('average daily active users', 'avg DAU')
      COMMENT = 'Average daily active users across the days in the period',
    activity.stickiness_pct AS ROUND(100 * activity.average_dau / NULLIF(activity.active_users, 0), 1)
      WITH SYNONYMS ('stickiness', 'DAU/MAU', 'DAU over MAU')
      COMMENT = 'Average DAU divided by active users in the period, as a percentage. DAU/MAU when the period is a month',
    activity.ai_users AS COUNT(DISTINCT IFF(activity.ai_events > 0, activity.user_id, NULL))
      WITH SYNONYMS ('AI assistant users')
      COMMENT = 'Active users who sent at least one AI assistant request in the period',
    activity.ai_adoption_pct AS ROUND(100 * activity.ai_users / NULLIF(activity.active_users, 0), 1)
      WITH SYNONYMS ('AI adoption', 'AI assistant adoption')
      COMMENT = 'Share of active users who used the AI assistant in the period, as a percentage',
    activity.total_sessions AS SUM(activity.sessions_in_day)
      COMMENT = 'Total sessions',
    events.event_count AS COUNT(events.event_id)
      WITH SYNONYMS ('events', 'activity volume', 'actions')
      COMMENT = 'Total product events',
    events.events_per_user AS ROUND(COUNT(events.event_id) / NULLIF(COUNT(DISTINCT events.user_id), 0), 1)
      COMMENT = 'Average events per active user in the period'
  )

  COMMENT = 'Monthly active users and activity patterns'

  AI_SQL_GENERATION 'MAU means active_users for a calendar month; filter on month, not on a trailing 30 days. Report percentages as returned (already multiplied by 100). When no period is given, use the last complete month.'

  AI_VERIFIED_QUERIES (
    mau AS (
      QUESTION 'How many monthly active users did we have in November 2026?'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV METRICS activity.active_users WHERE dates.month = ''2026-11-01'')'
    ),
    mau_trend AS (
      QUESTION 'Show monthly active users by month'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV DIMENSIONS dates.month METRICS activity.active_users) ORDER BY month'
    ),
    stickiness AS (
      QUESTION 'What was DAU/MAU stickiness in November 2026, as a percentage?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV METRICS activity.stickiness_pct WHERE dates.month = ''2026-11-01'')'
    ),
    new_users AS (
      QUESTION 'How many users were active for the first time in November 2026?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV METRICS activity.new_users WHERE dates.month = ''2026-11-01'')'
    ),
    mau_by_plan AS (
      QUESTION 'Which plan had the most monthly active users in November 2026?'
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV DIMENSIONS accounts.plan METRICS activity.active_users WHERE dates.month = ''2026-11-01'') ORDER BY active_users DESC'
    ),
    ai_adoption AS (
      QUESTION 'What percentage of November 2026 monthly active users used the AI assistant?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV METRICS activity.ai_adoption_pct WHERE dates.month = ''2026-11-01'')'
    ),
    peak_hour AS (
      QUESTION 'Which hour of the day has the most events on weekdays?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(USER_ACTIVITY_SV DIMENSIONS events.event_hour METRICS events.event_count WHERE NOT dates.is_weekend) ORDER BY event_count DESC LIMIT 1'
    )
  );
