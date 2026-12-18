#!/usr/bin/env bash
# Writes a Snowflake CLI connection named "ci" for the deployer service user, from the same environment the
# analyst/MCP scripts read: SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PRIVATE_KEY (PEM text).
# Everything goes under $SNOWFLAKE_HOME so it never touches a developer's ~/.snowflake.
set -euo pipefail
: "${SNOWFLAKE_HOME:?set SNOWFLAKE_HOME to a scratch directory}"
mkdir -p "$SNOWFLAKE_HOME"
umask 077
printf '%s\n' "$SNOWFLAKE_PRIVATE_KEY" > "$SNOWFLAKE_HOME/deployer.p8"
cat > "$SNOWFLAKE_HOME/config.toml" <<EOF
default_connection_name = "ci"

[connections.ci]
account = "$SNOWFLAKE_ACCOUNT"
user = "$SNOWFLAKE_USER"
authenticator = "SNOWFLAKE_JWT"
private_key_file = "$SNOWFLAKE_HOME/deployer.p8"
role = "${SNOWFLAKE_ROLE:-ACTIVITY_DEMO_ADMIN}"
warehouse = "ACTIVITY_DEMO_WH"
EOF
chmod 600 "$SNOWFLAKE_HOME/config.toml"
echo "✓ snow connection 'ci' in $SNOWFLAKE_HOME"
