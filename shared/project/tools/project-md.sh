#!/usr/bin/env bash
# project-md.sh — read .tlk/PROJECT.md. Sourced, not run. The one reader for
# every script that runs from the kit, so `tlk config` and the script that uses
# a setting never disagree about its value.
#
#   pm_line LABEL FILE    REPLY = the "- **LABEL:** …" line, without its CR;
#                         status 1 (REPLY empty) when FILE or the line is absent
#   pm_value LABEL FILE   REPLY = that line's value: what the first pair of
#                         backticks holds, else the text after the label.
#                         Status 1 (REPLY empty) when it is absent, empty or
#                         still the template's <placeholder>
#   md_field LABEL FILE   print the text after LABEL on the first line that has
#                         it, wherever it stands ("Test command:")
#   version_in FILE       REPLY = the version bump-version.sh would bump in FILE;
#                         status 1 (REPLY empty) when it holds none
#
# pm_* answer in REPLY rather than on stdout: a $(…) is a fork, and the
# statusline reads a setting on every render (issue #8).
#
# Copies installed into a project (skills/, templates/autoresearch/tools/)
# cannot source this file and carry their own; tests/lint/structure.test.sh
# keeps check-coverage.sh's md_field identical to this one.
# shellcheck shell=bash

pm_line() {
  local want="**$1:**" l
  REPLY=""
  [ -f "$2" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do
    [[ $l =~ ^[[:space:]]*-[[:space:]]+"$want" ]] && { REPLY=${l%$'\r'}; return 0; }
  done < "$2"
  return 1
}

pm_value() {
  pm_line "$1" "$2" || return 1
  if [[ $REPLY =~ \`([^\`]*)\` ]]; then REPLY=${BASH_REMATCH[1]}
  else REPLY=${REPLY#*":**"}; REPLY=${REPLY# }; fi
  case "$REPLY" in ''|'<'*) REPLY=""; return 1 ;; esac
}

# md_field LABEL FILE → the value after "LABEL" on its first line in FILE:
# CR, backticks and the label's closing ** removed, outer blanks trimmed.
# Everything else verbatim — a * in a glob, a quote in prose.
md_field() {
  local line v
  line=$(grep -m1 -F -- "$1" "$2" 2>/dev/null) || return 0
  v=${line#*"$1"}; v=${v//$'\r'/}; v=${v//\`/}
  v="${v#"${v%%[![:space:]]*}"}"; v=${v#\*\*}
  v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
  printf '%s' "$v"
}

# version_in FILE — "version": "X.Y.Z" in JSON, the top-level version = "X.Y.Z"
# in TOML (pyproject.toml, Cargo.toml).
version_in() {
  local find='"version"'
  case "$1" in *.toml) find='^version[[:space:]]*=' ;; esac
  REPLY=$(grep -m1 "$find" "$1" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1) || REPLY=""
  [ -n "$REPLY" ]
}
