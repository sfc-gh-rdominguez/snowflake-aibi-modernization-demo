"""Key-pair JWT auth for Snowflake REST APIs, shared by analyst.py and mcp.py.

Reads SNOWFLAKE_ACCOUNT (org-account), SNOWFLAKE_USER, and SNOWFLAKE_PRIVATE_KEY (PEM text) or
SNOWFLAKE_PRIVATE_KEY_FILE from the environment.
"""

import base64
import hashlib
import os
import time

import jwt
from cryptography.hazmat.primitives import serialization

ACCOUNT = os.environ["SNOWFLAKE_ACCOUNT"].upper()
USER = os.environ["SNOWFLAKE_USER"].upper()
# Hostnames take hyphens, never underscores
HOST = f"https://{ACCOUNT.lower().replace('_', '-')}.snowflakecomputing.com"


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


def headers() -> dict:
    return {
        "Authorization": f"Bearer {token()}",
        "X-Snowflake-Authorization-Token-Type": "KEYPAIR_JWT",
        "Content-Type": "application/json",
        "Accept": "application/json",
    }
