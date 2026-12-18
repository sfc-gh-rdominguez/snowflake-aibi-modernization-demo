#!/usr/bin/env python3
"""Refresh the ACTIVITY_DEMO_DEPLOYER network policy with GitHub's current Actions runner IPv4 ranges.

A user-level network policy replaces the account policy for that user only. The deployer's policy allows two sets
of networks: GitHub-hosted runners (GH_ACTIONS_IPV4_<n>, refreshed here, weekly) and the account's own allowed
networks (DEPLOYER_ACCOUNT_NETWORKS, copied from the account policy by `just netpolicy`), so the deployer works
from CI and from builders' machines alike.

Runs under the scoped ACTIVITY_DEMO_NETPOLICY_ADMIN role, which owns the policy and its rules. Uses ALTER, not
CREATE OR REPLACE, because rules can't be replaced while the policy uses them. Prints SQL to stdout:

    python3 scripts/refresh_gh_actions_network_policy.py > np.sql && snow sql -c <connection> -f np.sql

The GitHub ranges are broad (every hosted runner). The deployer is still protected by key-pair auth and
least-privilege roles; a self-hosted runner would allow a narrow list instead.
"""

import json
import urllib.request

CHUNK = 1000  # CIDRs per network rule
SCHEMA = "ACTIVITY_DEMO_PROD.PUBLIC"
RULE_PREFIX = "GH_ACTIONS_IPV4"
ACCOUNT_RULE = f"{SCHEMA}.DEPLOYER_ACCOUNT_NETWORKS"
POLICY = "ACTIVITY_DEMO_DEPLOYER_NETWORKS"
PLACEHOLDER = "192.0.2.0/24"  # TEST-NET-1; harmless value for a freshly created chunk

meta = json.load(urllib.request.urlopen("https://api.github.com/meta", timeout=30))
ipv4 = [c for c in meta["actions"] if ":" not in c]
chunks = [ipv4[i:i + CHUNK] for i in range(0, len(ipv4), CHUNK)]

print("USE ROLE ACTIVITY_DEMO_NETPOLICY_ADMIN;")
rules = [ACCOUNT_RULE]
for i, chunk in enumerate(chunks, 1):
    name = f"{SCHEMA}.{RULE_PREFIX}_{i}"
    rules.append(name)
    values = ", ".join(f"'{c}'" for c in chunk)
    # CREATE IF NOT EXISTS covers a new chunk when GitHub's list grows; ALTER updates values in place while in use
    print(f"CREATE NETWORK RULE IF NOT EXISTS {name}")
    print(f"  MODE = INGRESS TYPE = IPV4 VALUE_LIST = ('{PLACEHOLDER}')")
    print(f"  COMMENT = 'GitHub Actions runner IPv4 ranges (chunk {i})';")
    print(f"ALTER NETWORK RULE {name} SET VALUE_LIST = ({values});")

rule_list = ", ".join(f"'{r}'" for r in rules)
print(f"ALTER NETWORK POLICY {POLICY} SET ALLOWED_NETWORK_RULE_LIST = ({rule_list});")
