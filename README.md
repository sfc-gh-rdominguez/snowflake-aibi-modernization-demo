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
sql/25_env_refresh/   zero-copy clone of RAW into a target database
sql/30_cicd/          deployer service user, grants, preview provisioning and reaper
sql/99_teardown/      drops every demo object
sql/40_semantic/      USER_ACTIVITY_SV semantic view and its verified queries
dbt/                  staging models and fct_/dim_ marts (dbt Projects on Snowflake)
dashboards/           .dash dashboard files
mcp/                  Snowflake-managed MCP server spec
scripts/              helper scripts called by the justfile (analyst.py: Cortex Analyst over REST)
tests/                expected answers for every demo question
.github/workflows/    PR preview, teardown, staging deploy, prod promotion
```

## About the data

All users, accounts and events are synthetic, generated deterministically in Snowflake by `sql/10_raw_data`.
