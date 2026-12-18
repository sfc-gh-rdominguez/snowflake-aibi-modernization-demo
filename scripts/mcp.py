# /// script
# requires-python = ">=3.10"
# dependencies = ["pyjwt[crypto]>=2.8", "requests>=2.31"]
# ///
"""Talk to a Snowflake-managed MCP server over JSON-RPC, signed in as a key-pair user (see sf_auth.py).

  uv run scripts/mcp.py tools <db>                 # tools/list
  uv run scripts/mcp.py ask   <db> "<question>"    # tools/call activity-metrics
"""

import json
import sys

import requests

from sf_auth import HOST, headers


def rpc(db: str, method: str, params: dict | None = None) -> requests.Response:
    url = f"{HOST}/api/v2/databases/{db}/schemas/ANALYTICS/mcp-servers/USER_ACTIVITY_MCP"
    return requests.post(url, headers=headers(), json={"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}, timeout=120)


def result(r: requests.Response) -> dict:
    """The JSON-RPC result, or exit 1 with the server's error (for example, a role without USAGE)."""
    body = r.json() if r.content else {}
    if r.ok and "result" in body:
        return body["result"]
    print(f"✗ refused ({r.status_code}): {body.get('error', {}).get('message') or body.get('message') or r.text[:300]}")
    sys.exit(1)


def main() -> int:
    command, db = sys.argv[1], sys.argv[2]
    if command == "tools":
        for tool in result(rpc(db, "tools/list"))["tools"]:
            print(f"{tool['name']}: {tool.get('title', '')}")
        return 0
    out = result(rpc(db, "tools/call", {"name": "activity-metrics", "arguments": {"message": sys.argv[3]}}))
    print(json.dumps(out, indent=2)[:4000])
    return 0


if __name__ == "__main__":
    sys.exit(main())
