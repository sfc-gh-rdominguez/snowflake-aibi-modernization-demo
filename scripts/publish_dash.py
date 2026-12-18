# /// script
# requires-python = ">=3.10"
# dependencies = ["pyjwt[crypto]>=2.8", "requests>=2.31"]
# ///
"""Publish or delete a dashboard artifact for one environment, headlessly, as a key-pair service user.

  uv run scripts/publish_dash.py publish <key> <local_dash> <workspace_fqn> <source_file> [viewer_role]
  uv run scripts/publish_dash.py delete  <key>

The .dash must already be in the workspace (just dash-publish PUTs it there). Each environment has a stable client
key, activity-demo-<key> (prod, staging, pr-<n>, or dev-<user>), so the first publish creates the artifact and every
later publish replaces its content in place: same artifact ID, same link, same grants. Whoever publishes first owns
the artifact: CI (ACTIVITY_DEMO_DEPLOYER) for shared environments, the builder for their dev dashboard. Uses the Snowflake artifacts REST API that `cortex artifact publish`
calls; auth comes from sf_auth.py. Prints the artifact link.
"""

import json
import os
import sys

import requests

from sf_auth import HOST, headers

BASE = f"{HOST}/api/v2/si/artifacts"


def client_key(env: str) -> str:
    return f"activity-demo-{env.lower()}"


def existing(env: str) -> str | None:
    r = requests.get(f"{BASE}/byClientKey/{client_key(env)}", headers=headers(), timeout=60)
    if r.status_code == 404:
        return None
    r.raise_for_status()
    return r.json()["artifact"]["id"]


def link(artifact_id: str) -> str:
    org, account = os.environ["SNOWFLAKE_ACCOUNT"].lower().split("-", 1)
    return f"https://app.snowflake.com/{org}/{account}/#/artifacts/{artifact_id}"


def publish(env: str, title: str, workspace: str, source_file: str, viewer_role: str) -> str:
    source = {"type": "workspace", "name": workspace, "source_file": source_file}
    artifact_id = existing(env)
    if artifact_id:
        r = requests.post(f"{BASE}/{artifact_id}:replaceDashboardContent", headers=headers(), json={"source": source}, timeout=120)
        r.raise_for_status()
    else:
        body = {"artifact": {"type": "dashboard", "title": title, "source_tool_use_id": client_key(env)}, "source": source}
        r = requests.post(BASE, headers=headers(), json=body, timeout=120)
        r.raise_for_status()
        artifact_id = r.json()["artifact"]["id"]
    r = requests.post(f"{BASE}/{artifact_id}:grant", headers=headers(), json={"roles": [viewer_role], "privileges": ["READ"]}, timeout=60)
    r.raise_for_status()
    return artifact_id


def main() -> int:
    command, env = sys.argv[1], sys.argv[2]
    if command == "publish":
        local_dash, workspace, source_file = sys.argv[3:6]
        viewer_role = sys.argv[6] if len(sys.argv) > 6 else "ACTIVITY_DEMO_VIEWER"
        with open(local_dash) as f:
            title = json.load(f)["title"]
        print(link(publish(env, title, workspace, source_file, viewer_role)))
        return 0
    artifact_id = existing(env)
    if artifact_id:
        requests.delete(f"{BASE}/{artifact_id}", headers=headers(), timeout=60).raise_for_status()
        print(f"✓ deleted dashboard for {env}")
    else:
        print(f"• no dashboard for {env}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
