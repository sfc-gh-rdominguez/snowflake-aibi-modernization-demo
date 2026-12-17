# /// script
# requires-python = ">=3.10"
# dependencies = ["pyjwt[crypto]>=2.8", "requests>=2.31"]
# ///
"""Ask Cortex Analyst questions against a semantic view, signed in as a key-pair user.

  uv run scripts/analyst.py ask   <semantic_view_fqn> "<question>"
  uv run scripts/analyst.py check <semantic_view_fqn> tests/expected_answers.csv

Reads SNOWFLAKE_ACCOUNT (org-account), SNOWFLAKE_USER, and SNOWFLAKE_PRIVATE_KEY (PEM text) or
SNOWFLAKE_PRIVATE_KEY_FILE from the environment. check exits non-zero unless every answer matches.
"""

import base64
import csv
import hashlib
import json
import os
import sys
import time

import jwt
import requests
from cryptography.hazmat.primitives import serialization

ACCOUNT = os.environ["SNOWFLAKE_ACCOUNT"].upper()
USER = os.environ["SNOWFLAKE_USER"].upper()
HOST = f"https://{ACCOUNT.lower().replace('_', '-')}.snowflakecomputing.com"
WAREHOUSE = os.environ.get("SNOWFLAKE_WAREHOUSE", "ACTIVITY_DEMO_WH")
ROLE = os.environ.get("SNOWFLAKE_ROLE", "ACTIVITY_DEMO_ADMIN")


def token() -> str:
    pem = os.environ.get("SNOWFLAKE_PRIVATE_KEY")
    if not pem:
        with open(os.environ["SNOWFLAKE_PRIVATE_KEY_FILE"]) as f:
            pem = f.read()
    key = serialization.load_pem_private_key(pem.encode(), password=None)
    public = key.public_key().public_bytes(
        serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo
    )
    fingerprint = "SHA256:" + base64.b64encode(hashlib.sha256(public).digest()).decode()
    now = int(time.time())
    return jwt.encode(
        {"iss": f"{ACCOUNT}.{USER}.{fingerprint}", "sub": f"{ACCOUNT}.{USER}", "iat": now, "exp": now + 3540},
        key,
        algorithm="RS256",
    )


HEADERS = {
    "Authorization": f"Bearer {token()}",
    "X-Snowflake-Authorization-Token-Type": "KEYPAIR_JWT",
    "Content-Type": "application/json",
    "Accept": "application/json",
}


def ask(view: str, question: str) -> dict:
    """Returns {"text", "sql", "columns", "rows"}; sql and rows are empty when Analyst gives no query."""
    r = requests.post(
        f"{HOST}/api/v2/cortex/analyst/message",
        headers=HEADERS,
        json={
            "messages": [{"role": "user", "content": [{"type": "text", "text": question}]}],
            "semantic_view": view,
        },
        timeout=120,
    )
    r.raise_for_status()
    content = r.json()["message"]["content"]
    text = " ".join(c["text"] for c in content if c["type"] == "text")
    sql = next((c["statement"] for c in content if c["type"] == "sql"), "")
    if not sql:
        return {"text": text, "sql": "", "columns": [], "rows": []}
    database, schema, _ = view.split(".")
    s = requests.post(
        f"{HOST}/api/v2/statements",
        headers=HEADERS,
        json={"statement": sql, "warehouse": WAREHOUSE, "role": ROLE, "database": database, "schema": schema, "timeout": 120},
        timeout=150,
    )
    s.raise_for_status()
    body = s.json()
    columns = [c["name"] for c in body["resultSetMetaData"]["rowType"]]
    return {"text": text, "sql": sql, "columns": columns, "rows": body.get("data", [])}


def matches(expected: str, row: list) -> bool:
    """True when any cell in the first result row equals the expected answer (numbers to within 0.05)."""
    for cell in row:
        if cell is None:
            continue
        try:
            value = float(cell)
            if abs(value - float(expected)) < 0.05 or abs(value * 100 - float(expected)) < 0.05:
                return True
        except ValueError:
            if str(cell).strip().lower() == expected.strip().lower():
                return True
    return False


def main() -> int:
    command, view = sys.argv[1], sys.argv[2]
    if command == "ask":
        result = ask(view, sys.argv[3])
        print(result["text"])
        if result["sql"]:
            print("\n" + result["sql"] + "\n")
            print(" | ".join(result["columns"]))
            for row in result["rows"][:20]:
                print(" | ".join("" if c is None else str(c) for c in row))
        return 0

    failures = 0
    with open(sys.argv[3]) as f:
        for q in csv.DictReader(f):
            result = ask(view, q["question"])
            first = result["rows"][0] if result["rows"] else []
            ok = matches(q["answer"], first)
            failures += not ok
            got = ", ".join("" if c is None else str(c) for c in first) or "(no rows)"
            print(f"{'✓' if ok else '✗'} {q['question_id']}: expected {q['answer']}, Cortex Analyst returned {got}")
            if not ok:
                print("    " + (result["sql"] or result["text"]).replace("\n", "\n    "))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
