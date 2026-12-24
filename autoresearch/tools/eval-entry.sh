#!/usr/bin/env bash
# eval-entry.sh — the sections of an eval entry. Sourced, not run, by ratchet.sh
# and by a skill's own run-evals.sh.
#
# "## Requirements" runs to "## Reference output". The task given to the agent
# sits between the tlk:input markers (build-eval-set.sh writes the full spec
# there). Markers rather than headings: a spec and a handoff-log entry both
# contain "## " lines of their own.
# shellcheck shell=bash

entry_requirements() {
  awk '/^## Requirements/,/^## Reference output/' "$1" \
    | sed '/^## Requirements/d;/^## Reference output/d'
}
entry_input() {
  awk '/^<!-- tlk:input:end -->/ {cap=0} cap {print} /^<!-- tlk:input:begin -->/ {cap=1}' "$1"
}
