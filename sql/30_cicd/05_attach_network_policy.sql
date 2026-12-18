-- Attach the deployer's network policy, after the first refresh has added the GitHub Actions ranges. Idempotent.

USE ROLE ACCOUNTADMIN;
ALTER USER ACTIVITY_DEMO_DEPLOYER SET NETWORK_POLICY = ACTIVITY_DEMO_DEPLOYER_NETWORKS;
