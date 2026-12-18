set dotenv-load := true
set shell := ["bash", "-uc"]

# List recipes
default:
  @just --list

# Preflight: local tools and Snowflake reachability
doctor connection="demo":
  @rc=0; for t in snow cortex jq gh openssl uv; do command -v $t >/dev/null && echo "✓ $t" || { echo "✗ $t missing"; rc=1; }; done; exit $rc
  @snow sql -c {{connection}} -q "SELECT CURRENT_ACCOUNT()" >/dev/null 2>&1 && echo "✓ Snowflake reachable via '{{connection}}'" || { echo "✗ cannot reach Snowflake via '{{connection}}' (VPN? connection name?)"; exit 1; }

# Roles, warehouse, databases, viewer persona and CI deployer user (safe to re-run)
setup connection="demo":
  @for f in sql/00_foundation/*.sql sql/30_cicd/0*.sql; do echo "• $f"; snow sql -c {{connection}} -f $f >/dev/null || exit 1; done
  @echo "✓ setup"

# SHOW GRANTS for each demo role and user
grants connection="demo":
  @for r in ACTIVITY_DEMO_ADMIN ACTIVITY_DEMO_DEV ACTIVITY_DEMO_VIEWER; do echo "── $r"; snow sql -c {{connection}} --role SECURITYADMIN -q "SHOW GRANTS TO ROLE $r" --format json | jq -r 'group_by(.granted_on + " " + .name)[] | "  \(.[0].granted_on) \(.[0].name): \(map(.privilege) | join(", "))"'; done
  @for u in ACTIVITY_DEMO_DEPLOYER ACTIVITY_DEMO_VIEWER_USER; do echo "── $u"; snow sql -c {{connection}} --role SECURITYADMIN -q "SHOW GRANTS TO USER $u" --format json | jq -r '.[] | "  \(.role)"'; done

# Generate the deployer's key pair locally (keys/ is gitignored)
keypair:
  @mkdir -p keys
  @test -f keys/deployer.p8 || { openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -inform PEM -out keys/deployer.p8 -nocrypt && openssl rsa -in keys/deployer.p8 -pubout -out keys/deployer.pub 2>/dev/null && chmod 600 keys/deployer.p8; }
  @echo "✓ keys/deployer.p8"

# Register the public key on ACTIVITY_DEMO_DEPLOYER
set-key connection="demo": keypair
  @snow sql -c {{connection}} --role SECURITYADMIN -q "ALTER USER ACTIVITY_DEMO_DEPLOYER SET RSA_PUBLIC_KEY = '$(grep -v -- '-----' keys/deployer.pub | tr -d '\n')'" >/dev/null && echo "✓ key set on ACTIVITY_DEMO_DEPLOYER"

# Push the deployer credentials to GitHub Actions secrets
gh-secrets connection="demo": keypair
  @gh secret set SNOWFLAKE_ACCOUNT --body "$(snow sql -c {{connection}} -q "SELECT CURRENT_ORGANIZATION_NAME() || '-' || CURRENT_ACCOUNT_NAME() AS A" --format json | jq -r '.[0].A')"
  @gh secret set SNOWFLAKE_USER --body ACTIVITY_DEMO_DEPLOYER
  @gh secret set SNOWFLAKE_PRIVATE_KEY < keys/deployer.p8
  @echo "✓ GitHub secrets set"

# Semantic view over the marts in <db>.ANALYTICS
sv connection="demo" db="ACTIVITY_DEMO_PROD":
  @snow sql -c {{connection}} -f sql/40_semantic/user_activity_sv.sql -D db={{db}} >/dev/null && echo "✓ {{db}}.ANALYTICS.USER_ACTIVITY_SV"

# Write .env so ask/check sign in as the deployer with its key pair (.env is gitignored)
env connection="demo": keypair
  @printf 'SNOWFLAKE_ACCOUNT=%s\nSNOWFLAKE_USER=ACTIVITY_DEMO_DEPLOYER\nSNOWFLAKE_PRIVATE_KEY_FILE=keys/deployer.p8\n' "$(snow sql -c {{connection}} -q "SELECT CURRENT_ORGANIZATION_NAME() || '-' || CURRENT_ACCOUNT_NAME() AS A" --format json | jq -r '.[0].A')" > .env && echo "✓ .env"

# Ask Cortex Analyst a question against the semantic view
ask question db="ACTIVITY_DEMO_PROD":
  @uv run -q scripts/analyst.py ask {{db}}.ANALYTICS.USER_ACTIVITY_SV "{{question}}"

# Ask every demo question through Cortex Analyst and compare with tests/expected_answers.csv
check db="ACTIVITY_DEMO_PROD":
  @uv run -q scripts/analyst.py check {{db}}.ANALYTICS.USER_ACTIVITY_SV tests/expected_answers.csv

# Validate every dashboard against the Snowsight dashboard spec
dash-validate:
  @for f in dashboards/*.dash; do CORTEX_CODE_EXPERIMENTAL_FEATURES='{"dashboard":true}' cortex dashboard validate "$f" --json --strict >/dev/null && echo "✓ $f" || { CORTEX_CODE_EXPERIMENTAL_FEATURES='{"dashboard":true}' cortex dashboard validate "$f" --json --strict; exit 1; }; done

# Publish the dashboard and share it with ACTIVITY_DEMO_VIEWER. Needs a browser-auth connection; re-publishing keeps the link
dash-publish connection:
  @cortex artifact publish dashboards/user_activity.dash -c {{connection}} --grant-role ACTIVITY_DEMO_VIEWER --json | jq -r '.url // .artifact_url // .'

# Managed MCP server over the semantic view, with USAGE for ACTIVITY_DEMO_VIEWER
mcp connection="demo" db="ACTIVITY_DEMO_PROD":
  @snow sql -c {{connection}} -f mcp/mcp_server.sql -D db={{db}} >/dev/null && echo "✓ {{db}}.ANALYTICS.USER_ACTIVITY_MCP"

# List the tools the MCP server exposes (tools/list, as the deployer)
mcp-tools db="ACTIVITY_DEMO_PROD":
  @uv run -q scripts/mcp.py tools {{db}}

# Ask the MCP server's activity-metrics tool a question (tools/call, as the deployer)
mcp-ask question db="ACTIVITY_DEMO_PROD":
  @uv run -q scripts/mcp.py ask {{db}} "{{question}}"

# Snowflake OAuth client for Claude Code; prints the MCP URL, client ID and secret to paste into Claude Code
mcp-oauth connection="demo" db="ACTIVITY_DEMO_PROD":
  @snow sql -c {{connection}} -f mcp/oauth_integration.sql >/dev/null
  @echo "URL:    $(uv run -q python -c 'import sys; sys.path.insert(0, "scripts"); from sf_auth import HOST; print(HOST)')/api/v2/databases/{{db}}/schemas/ANALYTICS/mcp-servers/USER_ACTIVITY_MCP"
  @snow sql -c {{connection}} --role ACCOUNTADMIN -q "SELECT PARSE_JSON(SYSTEM\$SHOW_OAUTH_CLIENT_SECRETS('ACTIVITY_DEMO_MCP_OAUTH')) AS S" --format json | jq -r '.[0].S | fromjson | "Client: \(.OAUTH_CLIENT_ID)\nSecret: \(.OAUTH_CLIENT_SECRET)"'

# Remove every Snowflake object the demo created
[confirm("Drop ACTIVITY_DEMO_* databases, warehouse, users and roles? [y/N]")]
teardown connection="demo":
  @snow sql -c {{connection}} -f sql/99_teardown/teardown.sql >/dev/null && echo "✓ teardown"

# Synthetic source tables in <db>.RAW (deterministic; safe to re-run)
seed connection="demo" db="ACTIVITY_DEMO_PROD":
  @snow sql -c {{connection}} -f sql/10_raw_data/01_seed.sql -D db={{db}} >/dev/null && echo "✓ seeded {{db}}.RAW"

# Deploy the dbt project to <db>.ANALYTICS and run dbt build (models and tests) inside Snowflake
build connection="demo" db="ACTIVITY_DEMO_PROD":
  @snow dbt deploy -c {{connection}} --role ACTIVITY_DEMO_ADMIN --source dbt --install-local-deps {{db}}.ANALYTICS.USER_ACTIVITY_DBT >/dev/null && echo "✓ dbt project deployed to {{db}}.ANALYTICS"
  @snow dbt execute -c {{connection}} --role ACTIVITY_DEMO_ADMIN --warehouse ACTIVITY_DEMO_WH --env-vars '{"DBT_DATABASE": "{{db}}"}' {{db}}.ANALYTICS.USER_ACTIVITY_DBT build | grep -E '^.{10}Done\. ' || { echo "✗ dbt build failed"; exit 1; }

# Hand-written answers from the marts, compared with tests/expected_answers.csv
answers connection="demo" db="ACTIVITY_DEMO_PROD":
  @diff <(tail -n +2 tests/expected_answers.csv | sed -E 's/^([^,]+),.*,([^,]+)$/\1,\2/') <(snow sql -c {{connection}} -f tests/expected_answers.sql -D db={{db}} --format json | jq -r '.[-1][] | "\(.QUESTION_ID),\(.ANSWER)"') && echo "✓ expected answers match in {{db}}"
