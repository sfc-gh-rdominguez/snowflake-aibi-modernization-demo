SELECT
    account_id,
    account_name,
    plan,
    region,
    industry,
    created_at::DATE AS account_created_date
FROM {{ ref('stg_accounts') }}
