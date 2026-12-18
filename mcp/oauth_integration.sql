-- Snowflake OAuth client for Claude Code. One integration serves every user and every MCP server in the account.
-- Claude Code signs in through the browser and listens on http://localhost:<callback-port>/callback.
-- Read the client ID and secret with: SELECT SYSTEM$SHOW_OAUTH_CLIENT_SECRETS('ACTIVITY_DEMO_MCP_OAUTH');

USE ROLE ACCOUNTADMIN;

CREATE SECURITY INTEGRATION IF NOT EXISTS ACTIVITY_DEMO_MCP_OAUTH
  TYPE = OAUTH
  ENABLED = TRUE
  OAUTH_CLIENT = CUSTOM
  OAUTH_CLIENT_TYPE = 'CONFIDENTIAL'
  OAUTH_REDIRECT_URI = 'http://localhost:8765/callback'
  -- The callback is a local listener on the builder's machine, so it can't be TLS
  OAUTH_ALLOW_NON_TLS_REDIRECT_URI = TRUE
  OAUTH_ISSUE_REFRESH_TOKENS = TRUE
  OAUTH_USE_SECONDARY_ROLES = IMPLICIT
  COMMENT = 'Claude Code and other local MCP clients';
