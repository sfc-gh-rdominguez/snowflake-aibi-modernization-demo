set dotenv-load := true
set shell := ["bash", "-uc"]

# Everyday recipes run as ACTIVITY_DEMO_DEV, in your own environment. CI sets SNOWFLAKE_ROLE=ACTIVITY_DEMO_ADMIN and
# signs in as ACTIVITY_DEMO_DEPLOYER; that key lives only in GitHub secrets, and its network policy allows only
# GitHub-hosted runners.
role := env("SNOWFLAKE_ROLE", "ACTIVITY_DEMO_DEV")
repo := "https://github.com/sfc-gh-rdominguez/snowflake-aibi-modernization-demo"

# List recipes
default:
  @just --list

# Preflight: local tools and Snowflake reachability
doctor connection="demo":
  @rc=0; for t in snow cortex jq gh openssl uv; do command -v $t >/dev/null && echo "✓ $t" || { echo "✗ $t missing"; rc=1; }; done; exit $rc
  @snow sql -c {{connection}} -q "SELECT CURRENT_ACCOUNT()" >/dev/null 2>&1 && echo "✓ Snowflake reachable via '{{connection}}'" || { echo "✗ cannot reach Snowflake via '{{connection}}' (VPN? connection name?)"; exit 1; }

# Write .env so the REST recipes (ask, check, mcp-tools, dash-publish dev) sign in as you, from a key-pair connection
env connection="demo":
  @python3 scripts/local_env.py {{connection}} > .env && echo "✓ .env signs in as $(grep SNOWFLAKE_USER .env | cut -d= -f2)"

# ── Environments: prod, staging, pr-<n> (CI only) and dev (yours: ACTIVITY_DEMO_DEV_<USER>) ──────────────────────────

# Build an environment end to end: database and RAW (dev, pr-<n>, staging), dbt, semantic view, MCP server, dashboard
deploy connection env="dev": (_guard env)
  @db=$(just _env-db {{env}}); \
    case {{env}} in dev|pr-*) snow sql -c {{connection}} --role {{role}} -f sql/30_cicd/provision_preview.sql -D db=$db >/dev/null && echo "✓ $db provisioned";; esac; \
    case {{env}} in prod) ;; *) snow sql -c {{connection}} --role {{role}} -f sql/25_env_refresh/clone_raw.sql -D db=$db >/dev/null && echo "✓ RAW cloned from ACTIVITY_DEMO_PROD";; esac
  @just build {{connection}} {{env}}
  @just sv {{connection}} {{env}}
  @just mcp {{connection}} {{env}}
  @just dash-publish {{connection}} {{env}}

# Remove a dev or pr-<n> environment: its dashboard and its database
down connection env="dev": (_guard env)
  @case {{env}} in dev|pr-*) ;; *) echo "✗ only dev and pr-<n> environments can be removed"; exit 1;; esac
  @just dash-delete {{env}}
  @db=$(just _env-db {{env}}); snow sql -c {{connection}} --role {{role}} -q "DROP DATABASE IF EXISTS $db" >/dev/null && echo "✓ dropped $db"

# The PR checks, against one environment: expected answers, Cortex Analyst, MCP tools, dashboard spec
ci connection env="dev":
  @just answers {{connection}} {{env}}
  @just check {{env}}
  @just mcp-tools {{env}}
  @just dash-validate

# ── Steps (each takes an environment) ────────────────────────────────────────────────────────────────────────────────

# Deploy the dbt project into the environment's ANALYTICS schema and run dbt build (models and tests) inside Snowflake
build connection env="dev": (_guard env)
  @db=$(just _env-db {{env}}); snow dbt deploy -c {{connection}} --role {{role}} --source dbt --install-local-deps $db.ANALYTICS.USER_ACTIVITY_DBT >/dev/null && echo "✓ dbt project deployed to $db.ANALYTICS"
  @db=$(just _env-db {{env}}); snow dbt execute -c {{connection}} --role {{role}} --warehouse ACTIVITY_DEMO_WH --env-vars "{\"DBT_DATABASE\": \"$db\", \"DBT_ROLE\": \"{{role}}\"}" $db.ANALYTICS.USER_ACTIVITY_DBT build | grep -E '^.{10}Done\. ' || { echo "✗ dbt build failed"; exit 1; }

# Semantic view over the marts
sv connection env="dev": (_guard env)
  @db=$(just _env-db {{env}}); snow sql -c {{connection}} --role {{role}} -f sql/40_semantic/user_activity_sv.sql -D db=$db >/dev/null && echo "✓ $db.ANALYTICS.USER_ACTIVITY_SV"

# Managed MCP server over the semantic view, with USAGE for ACTIVITY_DEMO_VIEWER
mcp connection env="dev": (_guard env)
  @db=$(just _env-db {{env}}); snow sql -c {{connection}} --role {{role}} -f mcp/mcp_server.sql -D db=$db >/dev/null && echo "✓ $db.ANALYTICS.USER_ACTIVITY_MCP"

# Publish the environment's dashboard and share it with ACTIVITY_DEMO_VIEWER; same link on every publish
dash-publish connection env="dev": (_guard env)
  @db=$(just _env-db {{env}}); ws=$(just _env-workspace {{env}}); f=$(scripts/render_dash.sh dashboards/user_activity.dash "$db" "$(just _env-label {{env}})") && \
    snow sql -c {{connection}} --role {{role}} -q "PUT 'file://$PWD/$f' 'snow://workspace/$ws/versions/live/activity-demo/{{env}}/' AUTO_COMPRESS = FALSE OVERWRITE = TRUE" >/dev/null && \
    uv run -q scripts/publish_dash.py publish "$(just _env-key {{env}})" "$f" "$ws" activity-demo/{{env}}/user_activity.dash

# Delete the environment's dashboard
dash-delete env="dev": (_guard env)
  @uv run -q scripts/publish_dash.py delete "$(just _env-key {{env}})"

# Validate every dashboard against the Snowsight dashboard spec
dash-validate:
  @command -v cortex >/dev/null || { echo "• cortex CLI not installed; skipping dashboard validation"; exit 0; }
  @for f in dashboards/*.dash; do CORTEX_CODE_EXPERIMENTAL_FEATURES='{"dashboard":true}' cortex dashboard validate "$f" --json --strict >/dev/null && echo "✓ $f" || { CORTEX_CODE_EXPERIMENTAL_FEATURES='{"dashboard":true}' cortex dashboard validate "$f" --json --strict; exit 1; }; done

# ── Read-only checks (safe against any environment, including prod) ──────────────────────────────────────────────────

# Hand-written answers from the marts, compared with tests/expected_answers.csv
answers connection="demo" env="prod":
  @db=$(just _env-db {{env}}); diff <(tail -n +2 tests/expected_answers.csv | sed -E 's/^([^,]+),.*,([^,]+)$/\1,\2/') <(snow sql -c {{connection}} --role {{role}} --warehouse ACTIVITY_DEMO_WH -f tests/expected_answers.sql -D db=$db --format json | jq -r '.[-1][] | "\(.QUESTION_ID),\(.ANSWER)"') && echo "✓ expected answers match in $db"

# Ask Cortex Analyst a question against an environment's semantic view
ask question env="prod":
  @SNOWFLAKE_ROLE={{role}} uv run -q scripts/analyst.py ask $(just _env-db {{env}}).ANALYTICS.USER_ACTIVITY_SV "{{question}}"

# Ask every demo question through Cortex Analyst and compare with tests/expected_answers.csv
check env="prod":
  @SNOWFLAKE_ROLE={{role}} uv run -q scripts/analyst.py check $(just _env-db {{env}}).ANALYTICS.USER_ACTIVITY_SV tests/expected_answers.csv

# List the tools an environment's MCP server exposes (tools/list)
mcp-tools env="prod":
  @uv run -q scripts/mcp.py tools $(just _env-db {{env}})

# Ask an environment's MCP server a question through its activity-metrics tool (tools/call)
mcp-ask question env="prod":
  @uv run -q scripts/mcp.py ask $(just _env-db {{env}}) "{{question}}"

# ── Bootstrap: run once by an account admin, deliberately ───────────────────────────────────────────────────────────

# From an empty account: setup, data, deployer key and network policy, then CI deploys staging and asks to promote prod
up connection="demo":
  @just setup {{connection}}
  @just seed {{connection}}
  @just rotate-key {{connection}}
  @just netpolicy {{connection}}
  @gh workflow run deploy-staging.yml >/dev/null && echo "✓ staging deploy started"
  @gh workflow run promote-prod.yml -f ref=main -f confirm=promote >/dev/null && echo "✓ prod promotion started: approve it in GitHub Actions (production environment)"
  @echo "  $(gh repo view --json url -q .url)/actions"

# Between rehearsals: drop your dev environment and every PR preview, then re-promote main to prod (approval needed)
reset connection="demo":
  @just down {{connection}} dev || true
  @for pr in $(gh pr list --state open --json number -q '.[].number'); do echo "• closing PR $pr"; gh pr close "$pr" >/dev/null; done
  @gh workflow run promote-prod.yml -f ref=main -f confirm=promote >/dev/null && echo "✓ prod promotion of main started: approve it in GitHub Actions"

# Roles, warehouse, databases, viewer persona, deployer user, preview reaper, dashboards workspace (safe to re-run)
setup connection="demo":
  @for f in sql/00_foundation/*.sql sql/30_cicd/0[1-3]_*.sql; do echo "• $f"; snow sql -c {{connection}} -f $f >/dev/null || exit 1; done
  @echo "✓ setup"

# Synthetic source tables in ACTIVITY_DEMO_PROD.RAW (deterministic; safe to re-run)
seed connection="demo":
  @snow sql -c {{connection}} --role ACTIVITY_DEMO_ADMIN --warehouse ACTIVITY_DEMO_WH -f sql/10_raw_data/01_seed.sql -D db=ACTIVITY_DEMO_PROD >/dev/null && echo "✓ seeded ACTIVITY_DEMO_PROD.RAW"

# New key pair for ACTIVITY_DEMO_DEPLOYER, straight into GitHub secrets; the private key never stays on disk
rotate-key connection="demo":
  @d=$(mktemp -d) && trap 'rm -rf "$d"' EXIT && \
    openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -inform PEM -out "$d/k.p8" -nocrypt && openssl rsa -in "$d/k.p8" -pubout -out "$d/k.pub" 2>/dev/null && \
    snow sql -c {{connection}} --role SECURITYADMIN -q "ALTER USER ACTIVITY_DEMO_DEPLOYER SET RSA_PUBLIC_KEY = '$(grep -v -- '-----' "$d/k.pub" | tr -d '\n')'; ALTER USER ACTIVITY_DEMO_DEPLOYER UNSET RSA_PUBLIC_KEY_2" >/dev/null && \
    gh secret set SNOWFLAKE_PRIVATE_KEY < "$d/k.p8" && \
    gh secret set SNOWFLAKE_USER --body ACTIVITY_DEMO_DEPLOYER && \
    gh secret set SNOWFLAKE_ACCOUNT --body "$(snow sql -c {{connection}} -q "SELECT CURRENT_ORGANIZATION_NAME() || '-' || CURRENT_ACCOUNT_NAME() AS A" --format json | jq -r '.[0].A')" && \
    echo "✓ ACTIVITY_DEMO_DEPLOYER key rotated; the private key is only in GitHub secrets"

# Network policy for the deployer: GitHub Actions runners only, then attach it
netpolicy connection="demo":
  @snow sql -c {{connection}} -f sql/30_cicd/04_network_policy.sql >/dev/null && echo "✓ ACTIVITY_DEMO_DEPLOYER_NETWORKS"
  @just netpolicy-refresh {{connection}}
  @snow sql -c {{connection}} -f sql/30_cicd/05_attach_network_policy.sql >/dev/null && echo "✓ attached to ACTIVITY_DEMO_DEPLOYER"

# Refresh the GitHub Actions runner ranges in the deployer's network policy (weekly in CI)
netpolicy-refresh connection="demo":
  @mkdir -p build && python3 scripts/refresh_gh_actions_network_policy.py > build/np.sql
  @snow sql -c {{connection}} -f build/np.sql >/dev/null && echo "✓ GitHub Actions ranges refreshed ($(grep -c 'ALTER NETWORK RULE' build/np.sql) rules)"

# Open Snowsight's "Create workspace from Git repository" dialog, pre-filled for this repo (sign in with GitHub, then Create)
workspace connection="demo":
  @snow sql -c {{connection}} -f sql/30_cicd/06_github_integration.sql >/dev/null && echo "✓ ACTIVITY_DEMO_GITHUB"
  @base=$(snow sql -c {{connection}} -q "SELECT LOWER(CURRENT_ORGANIZATION_NAME()) || '/' || LOWER(CURRENT_ACCOUNT_NAME()) AS A" --format json | jq -r '.[0].A') && \
    repo=$(jq -rn --arg u "{{repo}}" '$u | @uri') && \
    url="https://app.snowflake.com/$base/#/workspaces?action=create_workspace_from_git_repo&remoteUrl=$repo&workspaceName=activity-demo&apiIntegration=ACTIVITY_DEMO_GITHUB&authType=OAUTH" && \
    echo "$url" && open "$url"

# Snowflake OAuth client for Claude Code; prints the MCP URL, client ID and secret to paste into Claude Code
mcp-oauth connection="demo" env="prod":
  @snow sql -c {{connection}} -f mcp/oauth_integration.sql >/dev/null
  @echo "URL:    $(uv run -q python -c 'import sys; sys.path.insert(0, "scripts"); from sf_auth import HOST; print(HOST)')/api/v2/databases/$(just _env-db {{env}})/schemas/ANALYTICS/mcp-servers/USER_ACTIVITY_MCP"
  @snow sql -c {{connection}} --role ACCOUNTADMIN -q "SELECT PARSE_JSON(SYSTEM\$SHOW_OAUTH_CLIENT_SECRETS('ACTIVITY_DEMO_MCP_OAUTH')) AS S" --format json | jq -r '.[0].S | fromjson | "Client: \(.OAUTH_CLIENT_ID)\nSecret: \(.OAUTH_CLIENT_SECRET)"'

# SHOW GRANTS for each demo role and user
grants connection="demo":
  @for r in ACTIVITY_DEMO_ADMIN ACTIVITY_DEMO_DEV ACTIVITY_DEMO_VIEWER; do echo "── $r"; snow sql -c {{connection}} --role SECURITYADMIN -q "SHOW GRANTS TO ROLE $r" --format json | jq -r 'group_by(.granted_on + " " + .name)[] | "  \(.[0].granted_on) \(.[0].name): \(map(.privilege) | join(", "))"'; done
  @for u in ACTIVITY_DEMO_DEPLOYER ACTIVITY_DEMO_VIEWER_USER; do echo "── $u"; snow sql -c {{connection}} --role SECURITYADMIN -q "SHOW GRANTS TO USER $u" --format json | jq -r '.[] | "  \(.role)"'; done

# Remove every Snowflake object the demo created, including every environment's dashboard
[confirm("Drop ACTIVITY_DEMO_* databases, warehouse, users, roles and dashboards? [y/N]")]
teardown connection="demo":
  @snow sql -c {{connection}} -f sql/99_teardown/drop_ci_dashboards.sql >/dev/null && echo "✓ CI dashboards dropped"
  @snow sql -c {{connection}} -f sql/99_teardown/teardown.sql >/dev/null && echo "✓ teardown"

# ── Helpers ─────────────────────────────────────────────────────────────────────────────────────────────────────────

# prod, staging and pr-<n> change shared environments, so only CI deploys them. BREAK_GLASS=1 overrides, on purpose.
_guard env:
  @case {{env}} in dev) ;; prod|staging|pr-*) [ -n "${GITHUB_ACTIONS:-}" ] || [ "${BREAK_GLASS:-}" = 1 ] || { echo "✗ {{env}} is deployed by CI only. Open a pull request, or set BREAK_GLASS=1 to override."; exit 1; };; *) echo "✗ unknown environment {{env}} (prod, staging, pr-<n> or dev)"; exit 1;; esac

# prod -> ACTIVITY_DEMO_PROD, staging -> ACTIVITY_DEMO_STAGING, pr-12 -> ACTIVITY_DEMO_PR_12, dev -> ACTIVITY_DEMO_DEV_<USER>
_env-db env:
  @case {{env}} in prod) echo ACTIVITY_DEMO_PROD;; staging) echo ACTIVITY_DEMO_STAGING;; pr-*) echo ACTIVITY_DEMO_PR_$(echo {{env}} | cut -d- -f2);; dev) echo ACTIVITY_DEMO_DEV_$(echo "${SNOWFLAKE_USER:?run just env first}" | tr '[:lower:]' '[:upper:]' | tr -c 'A-Z0-9\n' _);; *) echo "unknown env {{env}}" >&2; exit 1;; esac

_env-label env:
  @case {{env}} in prod) echo "";; staging) echo staging;; pr-*) echo "PR $(echo {{env}} | cut -d- -f2)";; dev) echo "dev, ${SNOWFLAKE_USER:-}";; esac

# Dashboard client key: one per environment, and per builder for dev
_env-key env:
  @case {{env}} in dev) echo "dev-$(echo "${SNOWFLAKE_USER:?run just env first}" | tr '[:upper:]' '[:lower:]')";; *) echo {{env}};; esac

# CI publishes from the shared DASHBOARDS workspace; a builder publishes dev from their personal workspace
_env-workspace env:
  @case {{env}} in dev) echo 'USER$.PUBLIC.DEFAULT$';; *) echo ACTIVITY_DEMO_PROD.PUBLIC.DASHBOARDS;; esac
