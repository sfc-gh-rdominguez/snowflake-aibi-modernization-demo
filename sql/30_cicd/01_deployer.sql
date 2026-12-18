-- CI service user. Signs in with a key pair that exists only in GitHub secrets (just rotate-key), from GitHub-hosted
-- runners only (just netpolicy). The only principal that holds ACTIVITY_DEMO_ADMIN. Safe to re-run.

USE ROLE USERADMIN;

CREATE USER IF NOT EXISTS ACTIVITY_DEMO_DEPLOYER
  TYPE = SERVICE
  DEFAULT_ROLE = ACTIVITY_DEMO_ADMIN
  DEFAULT_WAREHOUSE = ACTIVITY_DEMO_WH
  COMMENT = 'GitHub Actions deployer';

USE ROLE SECURITYADMIN;
GRANT ROLE ACTIVITY_DEMO_ADMIN TO USER ACTIVITY_DEMO_DEPLOYER;
