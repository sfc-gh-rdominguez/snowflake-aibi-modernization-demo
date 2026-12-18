-- Zero-copy clone of prod RAW into another environment: realistic data, no duplicated storage.
-- Run with: snow sql -f ... -D db=<DATABASE>. Needs SELECT on ACTIVITY_DEMO_PROD.RAW (ACTIVITY_DEMO_ADMIN or _DEV).


CREATE OR REPLACE SCHEMA <% db %>.RAW CLONE ACTIVITY_DEMO_PROD.RAW;
