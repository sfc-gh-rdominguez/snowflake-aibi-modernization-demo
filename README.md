# AI/BI modernization on Snowflake: one semantic view, three surfaces

An internal **Monthly Active Users** dashboard built from a small fact-and-dimension model, a single governed
semantic view, and a CI/CD pipeline that publishes the dashboard to each environment.

- **One definition per metric.** MAU, DAU, stickiness and feature adoption live in one semantic view.
- **Same answer everywhere.** The Snowflake Dashboard, Cortex Analyst and a Snowflake-managed MCP server all read
  that view, so a number on a tile matches the number an MCP client gets.
- **Everything in Git.** Tables, dbt models, the semantic view, the `.dash` file and the MCP server spec are all
  code, reviewed in pull requests and deployed by GitHub Actions.

## Quick start

```sh
just doctor <connection>   # local tools and Snowflake reachability
just up <connection>       # every step end to end (safe to re-run)
just teardown <connection> # drop every demo object
```

`<connection>` is a Snowflake CLI connection name and defaults to `demo`.

`just ask` and `just check` call Cortex Analyst over REST as `ACTIVITY_DEMO_DEPLOYER` with its key pair, so they work
the same way locally and in CI. `just env <connection>` writes the `.env` they read. They need [uv](https://docs.astral.sh/uv/).

```sh
just ask "What was MAU by region in October 2026?"
just check                 # every demo question vs tests/expected_answers.csv
```

## Dashboard

`dashboards/user_activity.dash` reads only `USER_ACTIVITY_SV`: four KPI scorecards with 12-month sparklines (MAU,
DAU/MAU stickiness, new active users, AI assistant adoption), the MAU trend, MAU by plan (click a bar to filter the
other tiles), a weekday-by-hour activity heatmap, feature usage, and the most active accounts. A reporting-month
picker and plan and region filters apply to every tile.

```sh
just dash-validate                       # cortex dashboard validate --strict
just dash-publish <connection> [env]     # env: prod (default), staging or pr-<n>; same link on every publish
```

Publishing is headless, so CI does it on every deploy. `dash-publish` renders a copy of the `.dash` that reads the
environment's database, PUTs it into the `ACTIVITY_DEMO_PROD.PUBLIC.DASHBOARDS` workspace, and creates or updates the
artifact over the Snowflake artifacts REST API as `ACTIVITY_DEMO_DEPLOYER` with its key pair
(`scripts/publish_dash.py`). Each environment has a stable client key, so a re-publish replaces the content in place:
same artifact, same link, same grants. The committed `.dash` therefore carries no artifact ID.

## Pull requests

Every pull request gets its own environment, built and checked by `.github/workflows/pr-preview.yml`:

1. `ACTIVITY_DEMO_PR_<n>`, a transient database, with `RAW` zero-copy cloned from prod
2. dbt build, the semantic view and the MCP server, all inside that database
3. a preview dashboard, "Monthly Active Users (PR <n>)", linked in a PR comment
4. `just ci`: expected answers, every demo question through Cortex Analyst, MCP `tools/list`, dashboard spec

Closing the PR drops the database and deletes the preview dashboard (`pr-teardown.yml`). The daily
`PREVIEW_REAPER` task drops any preview database older than three days that a teardown missed.

```sh
just preview <connection> <n>        # what the workflow runs
just ci <connection> ACTIVITY_DEMO_PR_<n>
just preview-down <connection> <n>
```

CI signs in as `ACTIVITY_DEMO_DEPLOYER` from the `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER` and `SNOWFLAKE_PRIVATE_KEY`
repository secrets (`just gh-secrets`); `scripts/ci_connection.sh` turns them into a `ci` Snowflake CLI connection.

### Network policy

If the account's network policy allows only a VPN, GitHub-hosted runners are refused. `just netpolicy <connection>`
gives the deployer its own user-level network policy, `ACTIVITY_DEMO_DEPLOYER_NETWORKS`, which replaces the account
policy for that user only. It allows the account policy's networks (copied when you run it, so the deployer still
works from your machine) plus GitHub's Actions runner ranges. A scoped `ACTIVITY_DEMO_NETPOLICY_ADMIN` role owns the
policy and its rules, and `network-policy-refresh.yml` re-reads GitHub's ranges every Monday, since GitHub rotates
them. If the account has no network policy, `just netpolicy` does nothing.

## Same answer in Claude Code (managed MCP)

`USER_ACTIVITY_MCP` exposes two tools: `activity-metrics` (Cortex Analyst over `USER_ACTIVITY_SV`) and `sql-exec`.
Any role with `USAGE` on the server (`ACTIVITY_DEMO_VIEWER` and above) can connect; other roles are refused.

```sh
just mcp <connection>          # create or replace the server and its grant
just mcp-tools                 # tools/list as the deployer
just mcp-ask "How many monthly active users did we have in November 2026?"
just mcp-oauth <connection>    # create the OAuth client; print the server URL, client ID and secret
```

Connect Claude Code with the values `just mcp-oauth` prints. Claude Code opens a browser to sign in to Snowflake
and receives the token on `http://localhost:8765/callback`, the redirect URI registered on `ACTIVITY_DEMO_MCP_OAUTH`:

```sh
claude mcp add --transport http --callback-port 8765 --client-id <client> --client-secret user-activity <url>
```

In Claude Code, run `/mcp` to sign in, then ask a question from a dashboard tile. Claude calls `activity-metrics`,
runs the SQL it returns with `sql-exec`, and gets the number on the tile. The session uses your Snowflake default role.

## Roles and grants

| Role | Holds | Can |
|---|---|---|
| `ACTIVITY_DEMO_ADMIN` | `ACTIVITY_DEMO_DEV`; granted to `SYSADMIN` and `ACTIVITY_DEMO_DEPLOYER` | Owns the warehouse and databases; creates preview databases; runs tasks |
| `ACTIVITY_DEMO_DEV` | `ACTIVITY_DEMO_VIEWER` | Builds tables, views, semantic views and dbt projects in staging |
| `ACTIVITY_DEMO_VIEWER` | `SNOWFLAKE.CORTEX_USER` | Uses `ACTIVITY_DEMO_WH`; reads `ANALYTICS` in prod and staging, never `RAW` |

`ACTIVITY_DEMO_DEPLOYER` is a `TYPE = SERVICE` user that signs in with a key pair (`just keypair`, `just set-key`).
`ACTIVITY_DEMO_VIEWER_USER` is the business-user persona and holds only `ACTIVITY_DEMO_VIEWER`.
`just grants <connection>` prints the live grants.

## Layout

```
sql/00_foundation/    roles, warehouse, databases
sql/10_raw_data/      synthetic source tables in RAW
sql/25_env_refresh/   zero-copy clone of prod RAW into another environment
sql/30_cicd/          deployer user, preview provisioning and reaper, dashboards workspace, network policy
sql/99_teardown/      drops every demo object
sql/40_semantic/      USER_ACTIVITY_SV semantic view and its verified queries
dbt/                  staging models and fct_/dim_ marts (dbt Projects on Snowflake)
dashboards/           user_activity.dash: the Monthly Active Users dashboard, querying USER_ACTIVITY_SV
mcp/                  Snowflake-managed MCP server spec and the OAuth client for Claude Code
scripts/              helper scripts called by the justfile (analyst.py: Cortex Analyst over REST)
tests/                expected answers for every demo question
.github/              PR preview, teardown and network policy refresh workflows, shared setup action
```

## About the data

All users, accounts and events are synthetic, generated deterministically in Snowflake by `sql/10_raw_data`.
