-- Zero-copy clone of prod RAW into another environment: realistic data, no duplicated storage.
-- Run with: snow sql -f ... -D db=<DATABASE>

USE ROLE ACTIVITY_DEMO_ADMIN;

CREATE OR REPLACE SCHEMA <% db %>.RAW CLONE ACTIVITY_DEMO_PROD.RAW;
