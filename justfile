set dotenv-load := true

# List recipes
default:
  @just --list

# Preflight: local tools and Snowflake reachability
doctor connection="demo":
  @rc=0; for t in snow cortex jq gh openssl; do command -v $t >/dev/null && echo "✓ $t" || { echo "✗ $t missing"; rc=1; }; done; exit $rc
  @snow sql -c {{connection}} -q "SELECT CURRENT_ACCOUNT()" >/dev/null 2>&1 && echo "✓ Snowflake reachable via '{{connection}}'" || { echo "✗ cannot reach Snowflake via '{{connection}}' (VPN? connection name?)"; exit 1; }
