-- Daily task that drops PR preview databases older than three days, in case a PR teardown run was missed.

USE ROLE ACTIVITY_DEMO_ADMIN;
USE SCHEMA ACTIVITY_DEMO_PROD.PUBLIC;

CREATE OR REPLACE PROCEDURE DROP_STALE_PREVIEWS()
  RETURNS VARCHAR
  LANGUAGE SQL
  EXECUTE AS OWNER
AS
$$
DECLARE
  dropped VARCHAR DEFAULT '';
  c CURSOR FOR
    SELECT database_name
    FROM SNOWFLAKE.INFORMATION_SCHEMA.DATABASES
    WHERE database_name LIKE 'ACTIVITY_DEMO_PR^_%' ESCAPE '^'
      AND created < DATEADD(day, -3, CURRENT_TIMESTAMP());
BEGIN
  FOR r IN c DO
    EXECUTE IMMEDIATE 'DROP DATABASE IF EXISTS ' || r.database_name;
    dropped := dropped || r.database_name || ' ';
  END FOR;
  RETURN 'dropped: ' || dropped;
END;
$$;

CREATE OR REPLACE TASK PREVIEW_REAPER
  WAREHOUSE = ACTIVITY_DEMO_WH
  SCHEDULE = 'USING CRON 0 6 * * * UTC'
  COMMENT = 'Drops PR preview databases older than three days'
AS
  CALL DROP_STALE_PREVIEWS();

ALTER TASK PREVIEW_REAPER RESUME;
