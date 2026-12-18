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
just doctor <connection>     # local tools and Snowflake reachability
just env <connection>        # .env for the REST recipes, signed in as you
just deploy <connection>     # your own environment, ACTIVITY_DEMO_DEV_<USER>, end to end
just ci <connection>         # the PR checks, against your environment
```

`<connection>` is a Snowflake CLI connection name and defaults to `demo`. It must use key-pair auth, since the REST
recipes (`ask`, `check`, `mcp-tools`, `dash-publish`) sign a key-pair JWT for you. They need [uv](https://docs.astral.sh/uv/).

## Who deploys what

Changes reach shared environments only through a pull request:

| Environment | Database | Deployed by |
|---|---|---|
| `dev` | `ACTIVITY_DEMO_DEV_<USER>` | you, as `ACTIVITY_DEMO_DEV`, from your machine |
| `pr-<n>` | `ACTIVITY_DEMO_PR_<n>` | CI, on every push to pull request `<n>` |
| `staging`, `prod` | `ACTIVITY_DEMO_STAGING`, `ACTIVITY_DEMO_PROD` | CI only |

- **CI is the only deployer.** It signs in as `ACTIVITY_DEMO_DEPLOYER`, the only principal that holds
  `ACTIVITY_DEMO_ADMIN`. Its private key exists only in the `SNOWFLAKE_PRIVATE_KEY` repository secret
  (`just rotate-key` writes it there and keeps no copy), and its network policy allows only GitHub-hosted runners, so
  the key is useless anywhere else.
- **Builders work as themselves.** Every local recipe runs as `ACTIVITY_DEMO_DEV` with your own identity. DEV can
  clone prod `RAW` into its own database and build there, and it writes nothing shared.
- **Shared dashboards belong to CI.** The deployer owns the prod, staging and preview dashboards, so a builder can
  open them but can't replace or delete them.
- **The recipes refuse shared targets.** `deploy`, `build`, `sv`, `mcp`, `dash-publish` and `down` stop on `prod`,
  `staging` or `pr-<n>` unless they run in GitHub Actions. `BREAK_GLASS=1` overrides that, for an incident.

Ownership and the network policy enforce this, not convention. One limit: an account administrator (`SYSADMIN`,
`ACCOUNTADMIN`) can always reach every object, so on an account where builders hold those roles, the guard and CI
ownership are the line, not a hard wall. Give builders `ACTIVITY_DEMO_DEV` alone where that matters.

```sh
just ask "What was MAU by region in October 2026?"        # Cortex Analyst, as you, against prod (read-only)
just check dev                                             # every demo question vs tests/expected_answers.csv
just down <connection>                                     # drop your environment and its dashboard
```

## Iterate in a Git workspace

`just workspace <connection>` creates the `ACTIVITY_DEMO_GITHUB` API integration (once) and opens Snowsight's
"Create workspace from Git repository" dialog, pre-filled for this repository. Sign in with GitHub and select
**Create**. Then create a branch, edit `dashboards/user_activity.dash` (it renders as a live dashboard; change tiles
with CoCo or edit their SQL), commit and push, and open the pull request on GitHub. The PR preview takes it from
there. Preview in the workspace; don't publish from it, since CI owns shared dashboards.

## Dashboard

`dashboards/user_activity.dash` reads only `USER_ACTIVITY_SV`: four KPI scorecards with 12-month sparklines (MAU,
DAU/MAU stickiness, new active users, AI assistant adoption), the MAU trend, MAU by plan (click a bar to filter the
other tiles), a weekday-by-hour activity heatmap, feature usage, and the most active accounts. A reporting-month
picker and plan and region filters apply to every tile.

```sh
just dash-validate                 # cortex dashboard validate --strict
just dash-publish <connection>     # your dev dashboard; same link on every publish
```

Publishing is headless. `dash-publish` renders a copy of the `.dash` that reads the environment's database, PUTs it
into a workspace (yours for `dev`, the shared `ACTIVITY_DEMO_PROD.PUBLIC.DASHBOARDS` for CI), and creates or updates
the artifact over the Snowflake artifacts REST API (`scripts/publish_dash.py`). Each environment, and each builder's
dev environment, has a stable client key, so a re-publish replaces the content in place: same artifact, same link,
same grants. The committed `.dash` therefore carries no artifact ID.

## Pull requests

Every pull request gets its own environment, built and checked by `.github/workflows/pr-preview.yml`:

1. `ACTIVITY_DEMO_PR_<n>`, a transient database, with `RAW` zero-copy cloned from prod
2. dbt build, the semantic view and the MCP server, all inside that database
3. a preview dashboard, "Monthly Active Users (PR <n>)", linked in a PR comment
4. `just ci`: expected answers, every demo question through Cortex Analyst, MCP `tools/list`, dashboard spec

Closing the PR drops the database and deletes the preview dashboard (`pr-teardown.yml`). The daily
`PREVIEW_REAPER` task drops any preview database older than three days that a teardown missed. CI runs the same
recipes you do (`just deploy ci pr-<n>`, `just ci ci pr-<n>`, `just down ci pr-<n>`), as the deployer:
`scripts/ci_connection.sh` turns the `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER` and `SNOWFLAKE_PRIVATE_KEY` repository
secrets into a `ci` Snowflake CLI connection.

## Staging and prod

Merging to main runs `deploy-staging.yml`: `just deploy ci staging` (RAW cloned from prod, dbt, semantic view, MCP
server, staging dashboard), then `just ci ci staging`. Prod changes only through `promote-prod.yml`, started by hand
with a commit on main and the word `promote`. It waits for a required reviewer on the `production` environment, then
runs `just deploy ci prod` and the same checks. Both dashboards keep their links and viewers across deploys, and prod
`RAW` is the source data, so promotion rebuilds the models over it rather than cloning.

### Network policy

If the account's network policy allows only a VPN, GitHub-hosted runners are refused. `just netpolicy <connection>`
gives the deployer its own user-level network policy, `ACTIVITY_DEMO_DEPLOYER_NETWORKS`, which replaces the account
policy for that user only and allows GitHub's Actions runner ranges and nothing else. A scoped
`ACTIVITY_DEMO_NETPOLICY_ADMIN` role owns the policy and its rules, and `network-policy-refresh.yml` re-reads
GitHub's ranges every Monday, since GitHub rotates them. Builders keep using the account policy.

## Same answer in Claude Code (managed MCP)

`USER_ACTIVITY_MCP` exposes two tools: `activity-metrics` (Cortex Analyst over `USER_ACTIVITY_SV`) and `sql-exec`.
Any role with `USAGE` on the server (`ACTIVITY_DEMO_VIEWER` and above) can connect; other roles are refused.

```sh
just mcp-tools                 # tools/list against prod, as you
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
| `ACTIVITY_DEMO_ADMIN` | `ACTIVITY_DEMO_DEV`; granted to `SYSADMIN` and `ACTIVITY_DEMO_DEPLOYER` | Owns prod, staging, PR previews and the warehouse; runs tasks |
| `ACTIVITY_DEMO_DEV` | `ACTIVITY_DEMO_VIEWER` | Reads prod `RAW`; creates and owns its own `ACTIVITY_DEMO_DEV_<USER>` database |
| `ACTIVITY_DEMO_VIEWER` | `SNOWFLAKE.CORTEX_USER` | Uses `ACTIVITY_DEMO_WH`; reads `ANALYTICS` in every environment, never `RAW` |
| `ACTIVITY_DEMO_NETPOLICY_ADMIN` | nothing | Owns the deployer's network policy and its rules |

`ACTIVITY_DEMO_DEPLOYER` is a `TYPE = SERVICE` user for CI. `ACTIVITY_DEMO_VIEWER_USER` is the business-user persona
and holds only `ACTIVITY_DEMO_VIEWER`. `just grants <connection>` prints the live grants.

## Bootstrap

An account administrator runs these once, deliberately. They're the only recipes that touch account objects:

```sh
just up <connection>           # all of the below, then CI deploys staging and asks you to approve prod
just setup <connection>        # roles, warehouse, databases, deployer, viewer persona, reaper, dashboards workspace
just seed <connection>         # synthetic data in ACTIVITY_DEMO_PROD.RAW
just rotate-key <connection>   # new deployer key, straight into GitHub secrets
just netpolicy <connection>    # the deployer's GitHub-only network policy
just reset <connection>        # between rehearsals: your dev env, open PRs, then re-promote main to prod
just teardown <connection>     # drop everything, including CI's dashboards (no deployer key needed)
```

## Layout

```
sql/00_foundation/    roles, warehouse, databases
sql/10_raw_data/      synthetic source tables in RAW
sql/25_env_refresh/   zero-copy clone of prod RAW into another environment
sql/30_cicd/          deployer user, environment provisioning, preview reaper, dashboards workspace, network policy
sql/40_semantic/      USER_ACTIVITY_SV semantic view and its verified queries
sql/99_teardown/      drops every demo object
dbt/                  staging models and fct_/dim_ marts (dbt Projects on Snowflake)
dashboards/           user_activity.dash: the Monthly Active Users dashboard, querying USER_ACTIVITY_SV
mcp/                  Snowflake-managed MCP server spec and the OAuth client for Claude Code
scripts/              helpers the justfile calls: REST clients for Cortex Analyst, MCP and artifacts
tests/                expected answers for every demo question
.github/              PR preview and teardown, staging deploy, prod promotion, network policy refresh
```

## About the data

All users, accounts and events are synthetic, generated deterministically in Snowflake by `sql/10_raw_data`.
