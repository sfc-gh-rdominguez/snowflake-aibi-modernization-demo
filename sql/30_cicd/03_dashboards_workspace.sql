-- Workspace that holds the rendered .dash file each environment's dashboard artifact is published from.
-- CI PUTs into it and publishes from it; viewers never need access, since an artifact doesn't expose its source.

USE ROLE ACTIVITY_DEMO_ADMIN;

CREATE WORKSPACE IF NOT EXISTS ACTIVITY_DEMO_PROD.PUBLIC.DASHBOARDS COMMENT = 'Published dashboard sources, written by CI';
ALTER WORKSPACE ACTIVITY_DEMO_PROD.PUBLIC.DASHBOARDS ADD LIVE VERSION FROM LAST;
