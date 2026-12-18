-- API integration that lets Snowsight Git workspaces clone, pull and push this repository, signing in through the
-- Snowflake GitHub app (OAuth). Run by `just workspace`. Idempotent.

USE ROLE ACCOUNTADMIN;

CREATE API INTEGRATION IF NOT EXISTS ACTIVITY_DEMO_GITHUB
  API_PROVIDER = git_https_api
  API_ALLOWED_PREFIXES = ('https://github.com/sfc-gh-rdominguez/snowflake-aibi-modernization-demo')
  API_USER_AUTHENTICATION = (TYPE = SNOWFLAKE_GITHUB_APP)
  ENABLED = TRUE
  COMMENT = 'Git workspaces for the activity demo repository';

GRANT USAGE ON INTEGRATION ACTIVITY_DEMO_GITHUB TO ROLE ACTIVITY_DEMO_DEV;
