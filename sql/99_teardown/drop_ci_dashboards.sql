-- Drops every dashboard ACTIVITY_DEMO_DEPLOYER created (prod, staging, pr-<n>), without its key: ACCOUNTADMIN takes
-- ownership of each one (account-level MANAGE GRANTS), then drops it. Run before teardown.sql drops the deployer.

USE ROLE ACCOUNTADMIN;

SHOW ARTIFACTS FOR USER ACTIVITY_DEMO_DEPLOYER;

EXECUTE IMMEDIATE $$
DECLARE
  c CURSOR FOR SELECT "id" AS id FROM TABLE(RESULT_SCAN(LAST_QUERY_ID(-1)));
BEGIN
  FOR r IN c DO
    EXECUTE IMMEDIATE 'GRANT OWNERSHIP ON ARTIFACT "' || r.id || '" TO ROLE ACCOUNTADMIN REVOKE CURRENT GRANTS';
    EXECUTE IMMEDIATE 'DROP ARTIFACT IF EXISTS "' || r.id || '"';
  END FOR;
  RETURN 'done';
END;
$$;
