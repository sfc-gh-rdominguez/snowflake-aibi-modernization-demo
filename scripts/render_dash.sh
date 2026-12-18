#!/usr/bin/env bash
# Writes the build copy of a .dash file for one environment: queries read <db> instead of ACTIVITY_DEMO_PROD, the
# title names the environment, and any publish identity is stripped (scripts/publish_dash.py tracks artifacts by env).
#   scripts/render_dash.sh dashboards/user_activity.dash ACTIVITY_DEMO_PR_12 "PR 12"   -> build/ACTIVITY_DEMO_PR_12/user_activity.dash
set -euo pipefail
src=$1 db=$2 label=${3:-}
out=build/$db/$(basename "$src")
mkdir -p "$(dirname "$out")"
sed "s/ACTIVITY_DEMO_PROD\./$db./g" "$src" \
  | jq --arg label "$label" 'del(.siArtifactId, .siArtifactIdempotencyKey) | if $label == "" then . else .title += " (\($label))" end' > "$out"
echo "$out"
