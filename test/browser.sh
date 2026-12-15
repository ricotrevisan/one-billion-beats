#!/usr/bin/env bash
# Run against an empty local server. Use a single leased browser on basement2.
set -euo pipefail
if command -v browserq >/dev/null; then
  job=$(browserq --agent beats-fit start --engine chrome --wait 2m)
  trap 'browserq --agent beats-fit close "$job"' EXIT
  ab() { browserq --agent beats-fit exec "$job" -- "$@"; }
else
  ab() { agent-browser --session beats-fit "$@"; }
  trap 'ab close' EXIT
fi
base=http://127.0.0.1:4042/rooms
ab open "$base/7812500"
ab wait '#box-0:enabled'
for width in 320 375 768 1440; do
  ab set viewport "$width" 920
  ab eval "innerWidth === $width && document.documentElement.scrollWidth <= innerWidth" | grep -x true
  echo "Grid fits at $width px"
done
ab open "$base/43"
ab wait '#box-0:enabled'
ab tab new "$base/42"
ab wait '#box-0:enabled'
ab tab new "$base/42"
ab wait '#box-0:enabled'
ab click '#box-71'
ab wait '#box-71[aria-checked=true]'
ab tab close
ab wait '#box-71[aria-checked=true]'
ab click '#box-71'
ab wait '#box-71[aria-checked=false]'
ab tab close
ab eval 'location.pathname === "/rooms/43" && document.querySelector("#count").textContent === "0"' | grep -x true
