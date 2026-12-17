SELECT
    account_id,
    account_name,
    plan,
    region,
    industry,
    created_at
FROM {{ source('raw', 'accounts') }}
