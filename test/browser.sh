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
for path in /rooms/7812500 /rooms/7812500?view=live /source; do
ab open "http://127.0.0.1:4042$path"
if [[ $path == /source ]]; then
  ab eval 'const files = [...document.querySelectorAll("pre code.language-elixir")];
    files.length === 4 && files.every(code =>
      code.textContent.startsWith("defmodule Beats.") &&
      getComputedStyle(code.querySelector(".kd")).color !== getComputedStyle(code.querySelector(".nc")).color
    )' | grep -x true
else
  ab wait '#box-0:enabled'
fi
for width in 320 375 768 1440; do
  ab set viewport "$width" 920
  ab eval "innerWidth === $width && document.documentElement.scrollWidth <= innerWidth" | grep -x true
  echo "Grid fits at $width px"
done
done
ab open "$base/43"
ab wait '#box-0:enabled'
ab tab new "$base/42"
ab wait '#box-0:enabled'
ab tab new "$base/42?view=live"
ab wait '#box-0:enabled'
ab tab new "$base/42"
ab wait '#box-0:enabled'
ab click '#box-71'
ab wait '#box-71[aria-checked=true]'
ab click '#play'
ab wait '#play[data-playing=true]'
ab wait '.steps .beat'
ab click '#play'
ab wait '#play[data-playing=false]'
ab tab close
ab wait '#box-71[aria-checked=true]'
ab click '#box-71'
ab wait '#box-71[aria-checked=false]'
ab tab close
ab wait '#box-71[aria-checked=false]'
ab eval 'document.querySelector("#revision").textContent !== "0"' | grep -x true
ab tab close
ab eval 'location.pathname === "/rooms/43" && document.querySelector("#count").textContent === "0"' | grep -x true
