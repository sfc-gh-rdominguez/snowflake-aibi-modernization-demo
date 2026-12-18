#!/usr/bin/env bash
# Writes a build copy of a .dash file whose queries read <db> instead of ACTIVITY_DEMO_PROD.
#   scripts/render_dash.sh dashboards/user_activity.dash ACTIVITY_DEMO_STAGING   -> build/ACTIVITY_DEMO_STAGING/user_activity.dash
set -euo pipefail
src=$1 db=$2
out=build/$db/$(basename "$src")
mkdir -p "$(dirname "$out")"
sed "s/ACTIVITY_DEMO_PROD\./$db./g" "$src" > "$out"
echo "$out"
