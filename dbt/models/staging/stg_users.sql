SELECT
    user_id,
    account_id,
    job_role,
    signup_at,
    signup_at::DATE AS signup_date,
    churned_on
FROM {{ source('raw', 'users') }}
