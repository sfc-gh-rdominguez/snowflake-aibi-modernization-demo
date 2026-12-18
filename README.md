# AI/BI modernization on Snowflake: one semantic view, three surfaces

This repository builds an internal **Monthly Active Users** dashboard on Snowflake, from raw product events to a
shared, governed dashboard, with every metric defined once. Monthly and daily active users, stickiness, new users,
AI assistant adoption and activity by hour all live in a single semantic view. The dashboard reads that view, Cortex
Analyst answers natural-language questions from it, and a Snowflake-managed MCP server hands the same view to Claude
Code and other AI clients. Ask "how many monthly active users did we have in November?" in any of the three and you
get the same number.

The dashboard is a file in Git. Anyone can open it in a Snowsight workspace connected to this repository, change a
tile by asking Cortex Code or by editing its SQL, preview the result against real data, and push a branch. The pull
request builds its own environment in a few minutes: a zero-copy clone of production data, the dbt models, the
semantic view, the MCP server, and a preview dashboard linked right in the pull request. The same checks run every
time, including asking Cortex Analyst each demo question and comparing the answers with the expected numbers.

Merging updates staging automatically. Production changes only after a reviewer approves, and the production
dashboard keeps its link and its viewers through every release. Pipelines publish dashboards headlessly, so no
step of the path from a tile edit to production waits on someone clicking publish.

The pipeline owns the shared dashboards, and Snowflake enforces that ownership. Everyone else gets read access, so
the only way to change the dashboard people use is a pull request. Publishing from a workspace creates a separate,
personal copy with its own link, and the shared dashboard stays exactly as the pipeline last deployed it. The same
holds for the data underneath: builders read production and build in their own environment, and only the pipeline
changes the production models, semantic view and MCP server.

Everything here is synthetic and generic, so the whole demo rebuilds from an empty Snowflake account with a handful
of commands.

## Quick start

```sh
just doctor <connection>     # local tools and Snowflake reachability
just env <connection>        # .env for the REST recipes, signed in as you
just deploy <connection>     # your own environment, ACTIVITY_DEMO_DEV_<USER>, end to end
just ci <connection>         # the pull request checks, against your environment
just workspace <connection>  # a Snowsight workspace connected to this repository
```

`<connection>` is a Snowflake CLI connection name that uses key-pair auth, and defaults to `demo`. The recipes need
[just](https://github.com/casey/just), the [Snowflake CLI](https://docs.snowflake.com/en/developer-guide/snowflake-cli/index),
[uv](https://docs.astral.sh/uv/), jq and the GitHub CLI. `just --list` shows the rest, and an account administrator
sets the account up once with `just up <connection>`.

## About the data

All users, accounts and events are synthetic, generated deterministically in Snowflake by `sql/10_raw_data`.
