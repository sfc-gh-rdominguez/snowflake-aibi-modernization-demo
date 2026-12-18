#!/usr/bin/env python3
"""Print the .env lines that let the REST scripts (analyst.py, mcp.py, publish_dash.py) sign in as *you*.

Reads account, user and private_key_file for one Snowflake CLI connection from connections.toml (or config.toml),
under $SNOWFLAKE_HOME or ~/.snowflake. The connection must use key-pair auth. CI never uses this: it signs in as
ACTIVITY_DEMO_DEPLOYER from repository secrets, and that key exists nowhere else.

    python3 scripts/local_env.py <connection> > .env
"""

import os
import sys
import tomllib

name = sys.argv[1]
home = os.environ.get("SNOWFLAKE_HOME", os.path.expanduser("~/.snowflake"))
conn = None
for file, section in (("connections.toml", None), ("config.toml", "connections")):
    path = os.path.join(home, file)
    if os.path.exists(path):
        with open(path, "rb") as f:
            data = tomllib.load(f)
        conn = (data.get(section, {}) if section else data).get(name)
        if conn:
            break
if not conn:
    sys.exit(f"connection '{name}' not found under {home}")
key = conn.get("private_key_file") or conn.get("private_key_path")
if not key:
    sys.exit(f"connection '{name}' doesn't use key-pair auth (no private_key_file); the REST scripts need one")
print(f"SNOWFLAKE_ACCOUNT={conn['account']}")
print(f"SNOWFLAKE_USER={conn['user']}")
print(f"SNOWFLAKE_PRIVATE_KEY_FILE={os.path.expanduser(key)}")
