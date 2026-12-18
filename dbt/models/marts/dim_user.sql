SELECT
    u.user_id,
    u.account_id,
    u.job_role_typo AS job_role,
    u.signup_date,
    DATE_TRUNC('month', u.signup_date) AS signup_month
FROM {{ ref('stg_users') }} u
