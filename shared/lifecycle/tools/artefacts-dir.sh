#!/usr/bin/env bash
# artefacts-dir.sh — where this project's kit state lives. Sourced, not run.
#
# Resolution: $ARTEFACTS_DIR if set, else the location chosen at install time
# (init.sh --artefacts-dir=NAME saves it as "ARTEFACTS_DIR" in the "env" block of
# .claude/settings.local.json), else .tlk.
#
# Claude Code passes that env block to every agent tool call, hook and the
# statusline, so tools that only read ${ARTEFACTS_DIR:-.tlk} follow it in a
# session started after the install. This file covers the rest: a person at a
# terminal, and the session that ran the install (its env predates the save).
#
#   kit_saved_artefacts_dir ROOT   print the saved name, or nothing
#   kit_resolve_artefacts_dir ROOT export ARTEFACTS_DIR from the saved name when
#                                  it is unset (no-op when nothing is saved)
#   kit_saved_env ROOT NAME        print NAME from the "env" block of
#                                  .claude/settings.local.json, else of
#                                  .claude/settings.json; status 1 when neither has it
#   kit_env_from_settings ROOT NAME…
#                                  export each NAME that is unset here from those
#                                  files — so a script run from a terminal sees
#                                  the value agents and hooks get (#120). An
#                                  export in the shell still wins.
#
#   kit_join_artefacts ROOT NAME   REPLY = NAME as an absolute path under ROOT
#   kit_nearest_artefacts NAME     REPLY = NAME, or the one in the nearest folder
#                                  above when it is relative and not here
#   (REPLY, not stdout: lib.sh and log.sh call these on every start, and a $(…)
#   is a fork — issue #8)
#
# grep, not jq: this runs on every tool start and jq is optional.

# The folders under .tlk/ that hold work, one <date>-<slug>/ each; finished work
# moves to archive/<same name>/. PIPELINE.md → "Artefact folders" says who
# creates and who archives each. tests/lint/structure.test.sh keeps that table,
# the dashboard and the tools copied into projects in step with this list.
# shellcheck disable=SC2034
KIT_WORK_ROOTS="features side-tasks goals debug audits maps research"

kit_saved_env_in() {   # kit_saved_env_in FILE NAME — the same, for one file
  local line
  [ -f "$1" ] || return 1
  line=$(grep -m1 -E "\"$2\"[[:space:]]*:[[:space:]]*(\"[^\"]*\"|-?[0-9.]+)" "$1" 2>/dev/null) || return 1
  line=${line#*\"$2\"}; line=${line#*:}
  line=${line#"${line%%[![:space:]]*}"}
  if [ "${line#\"}" != "$line" ]; then line=${line#\"}; line=${line%%\"*}
  else line=${line%%[!0-9.-]*}; fi
  printf '%s' "$line"
}

kit_saved_env() {
  kit_saved_env_in "$1/.claude/settings.local.json" "$2" || kit_saved_env_in "$1/.claude/settings.json" "$2"
}

kit_env_from_settings() {
  local root="$1" name v; shift
  for name in "$@"; do
    [ -z "${!name+x}" ] || continue
    v=$(kit_saved_env "$root" "$name") || continue
    printf -v "$name" '%s' "$v"
    export "${name?}"
  done
  return 0
}

kit_saved_artefacts_dir() {
  local f="$1/.claude/settings.local.json" line
  [ -f "$f" ] || return 0
  line=$(grep -m1 -E '"ARTEFACTS_DIR"[[:space:]]*:[[:space:]]*"[^"]*"' "$f" 2>/dev/null) || return 0
  line=${line#*\"ARTEFACTS_DIR\"}; line=${line#*:}; line=${line#*\"}
  printf '%s' "${line%%\"*}"
}

# ARTEFACTS_DIR is normally a bare relative name (default ".tlk"). But several
# callers export it already resolved to an absolute path, so child tools land in
# the same place regardless of cwd. Joining an absolute value onto ROOT would
# double it — and on Windows/Git Bash (where pwd yields "D:/proj") the mid-path
# drive colon in "D:/proj/D:/proj/.tlk" is illegal, so the OS silently drops it
# and creates a stray "D/proj/.tlk" tree. Only join when it is relative.
kit_join_artefacts() {
  case "$2" in
    /*|?:*) REPLY="$2" ;;      # POSIX absolute · Windows drive (X:/… or X:\…)
    *)      REPLY="$1/$2" ;;
  esac
}

# Run from a subfolder, a relative name must still mean the project's (issue
# #84): walk up to the nearest directory that has it. Nothing found → keep it
# relative to cwd (a fresh project gets its .tlk/ here).
# On Windows $PWD can be D:\proj or D:/proj: the walk ends at the drive, where
# ${d%/*} changes nothing, not at "/" (issue #145).
kit_nearest_artefacts() {
  local name="$1" d="$PWD" up
  REPLY="$name"
  case "$name" in /*|[A-Za-z]:[/\\]*) return 0 ;; esac
  if [ ! -d "$name" ]; then
    case "$d" in /*) ;; *) d="${d//\\//}" ;; esac
    while [ -n "$d" ]; do
      up="${d%/*}"; [ "$up" != "$d" ] || break
      d="$up"
      if [ -d "${d:-/}/$name" ]; then REPLY="$d/$name"; return 0; fi
    done
  fi
}

kit_resolve_artefacts_dir() {
  [ -z "${ARTEFACTS_DIR:-}" ] || return 0
  local saved; saved=$(kit_saved_artefacts_dir "$1")
  if [ -n "$saved" ]; then ARTEFACTS_DIR="$saved"; export ARTEFACTS_DIR; fi
  return 0
}
