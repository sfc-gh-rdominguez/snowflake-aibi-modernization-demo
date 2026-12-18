-- Snowflake-managed MCP server over USER_ACTIVITY_SV. Run with: snow sql -f ... -D db=<DATABASE>
-- CREATE OR REPLACE drops every grant on the server, so the grant lives in this same script.

USE ROLE ACTIVITY_DEMO_ADMIN;
USE SCHEMA <% db %>.ANALYTICS;

CREATE OR REPLACE MCP SERVER USER_ACTIVITY_MCP
  FROM SPECIFICATION $$
    tools:
      - name: "activity-metrics"
        type: "CORTEX_ANALYST_MESSAGE"
        identifier: "<% db %>.ANALYTICS.USER_ACTIVITY_SV"
        title: "User activity metrics"
        description: "Answers questions about monthly active users, DAU/MAU stickiness, new users, AI assistant adoption, feature usage and activity by hour, plan, region and account, using the governed USER_ACTIVITY_SV semantic view. Use this first for any metric question."
      - name: "sql-exec"
        type: "SYSTEM_EXECUTE_SQL"
        title: "SQL execution"
        description: "Runs SQL as the signed-in user's role. Use only for questions the activity-metrics tool can't answer."
  $$;

GRANT USAGE ON MCP SERVER USER_ACTIVITY_MCP TO ROLE ACTIVITY_DEMO_VIEWER;
