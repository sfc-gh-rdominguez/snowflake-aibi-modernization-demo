set dotenv-load := true

# List recipes
default:
  @just --list

# Preflight: local tools and Snowflake reachability
doctor connection="demo":
  @rc=0; for t in snow cortex jq gh openssl; do command -v $t >/dev/null && echo "✓ $t" || { echo "✗ $t missing"; rc=1; }; done; exit $rc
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

# Remove every Snowflake object the demo created
[confirm("Drop ACTIVITY_DEMO_* databases, warehouse, users and roles? [y/N]")]
teardown connection="demo":
  @snow sql -c {{connection}} -f sql/99_teardown/teardown.sql >/dev/null && echo "✓ teardown"
