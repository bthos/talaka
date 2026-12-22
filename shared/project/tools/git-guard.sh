#!/usr/bin/env bash
# PreToolUse hook (Bash) for the commit agent: refuses git commands that throw
# away uncommitted work. A commit step once answered an index.lock error with
# `git reset --hard` and destroyed 52 QA-passed files (issue #130).
#
# Wired in agents/zlydni.md → frontmatter `hooks`, so it runs only while Zlydni
# does — and only in a folder whose workspace trust dialog was accepted; Claude
# Code skips agent hooks elsewhere, and then the prompt rule is all there is.
# Reads the hook JSON on stdin; exit 2 blocks the call and shows stderr to
# the agent, exit 0 lets it through. Needs neither jq nor python. Input it cannot
# read is let through: this is a seat belt for an agent in a hurry, not a sandbox
# — a command assembled from variables or an alias gets past it.
#
# Blocked:  reset --hard|--merge · checkout -f, checkout <path>, checkout .
#           restore (unless only --staged) · switch -f|--discard-changes
#           clean (unless -n) · stash drop|clear · rm -f (unless --cached)
#           deleting .git/index.lock
# shellcheck shell=bash

set -uo pipefail

input=$(cat)
re='"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
[[ $input =~ $re ]] || exit 0
cmd="${BASH_REMATCH[1]}"

nl=$'\n'
# Undo the JSON escapes that matter; quotes and backslashes go, words stay.
cmd="${cmd//\\\\n/ }"            # a literal backslash-n in the command
cmd="${cmd//\\n/$nl}"
cmd="${cmd//\\t/ }"
cmd="${cmd//\\r/ }"
cmd="${cmd//\\u0026/&}"
cmd="${cmd//\\\"/}"
cmd="${cmd//\'/}"
cmd="${cmd//\`/$nl}"

block() {
  cat >&2 <<MSG
Blocked: \`$1\` can destroy uncommitted work, which git cannot bring back.
Do not look for another way to do the same. Leave the working tree and the index
as they are, and return \`blocked\` with the output of \`git status\` and the error
that led here. The user decides what happens next.
MSG
  exit 2
}

# has_flag LETTER LONG ARGS… → 0 when -LETTER (alone or in a cluster) or LONG is given.
has_flag() {
  local letter="$1" long="$2" a; shift 2
  for a in "$@"; do
    case "$a" in
      --) return 1 ;;
      "$long") return 0 ;;
      --*) ;;
      -*"$letter"*) return 0 ;;
    esac
  done
  return 1
}

check_git() {  # subcommand args…
  local sub="$1" a; shift
  case "$sub" in
    reset)
      for a in "$@"; do case "$a" in --hard|--merge) block "git reset $a" ;; esac; done ;;
    checkout)
      has_flag f --force "$@" && block "git checkout --force"
      # -b/-B/--orphan name a new branch, not a path.
      if has_flag b --orphan "$@" || has_flag B --orphan "$@"; then return; fi
      for a in "$@"; do
        case "$a" in
          --|.|./*|:*) block "git checkout $a" ;;
          -*) ;;
          *) [ -e "$a" ] && block "git checkout $a" ;;
        esac
      done ;;
    switch)
      has_flag f --force "$@" && block "git switch --force"
      has_flag f --discard-changes "$@" && block "git switch --discard-changes" ;;
    restore)
      if ! has_flag S --staged "$@" || has_flag W --worktree "$@"; then block "git restore"; fi ;;
    clean)
      has_flag n --dry-run "$@" || block "git clean" ;;
    stash)
      case "${1:-}" in drop|clear) block "git stash $1" ;; esac ;;
    rm)
      if has_flag f --force "$@"; then
        for a in "$@"; do [ "$a" = --cached ] && return; done
        block "git rm --force"
      fi ;;
  esac
}

# One simple command per line, then the words of each.
for sep in ';' '&' '|' '(' ')' '{' '}'; do cmd="${cmd//"$sep"/$nl}"; done

while IFS= read -r line; do
  read -ra w <<< "$line" || true
  n=${#w[@]}
  [ "$n" -gt 0 ] || continue
  case "${w[0]}" in
    rm|unlink|mv|del) case "$line" in *index.lock*) block "${w[0]} index.lock" ;; esac ;;
  esac
  for (( i = 0; i < n; i++ )); do
    case "${w[i]}" in git|git.exe|*/git|*/git.exe) ;; *) continue ;; esac
    # Global options come before the subcommand; some take a value.
    for (( i++; i < n; i++ )); do
      case "${w[i]}" in
        -C|-c|--git-dir|--work-tree|--namespace) i=$((i + 1)) ;;
        -*) ;;
        *) break ;;
      esac
    done
    [ "$i" -lt "$n" ] && check_git "${w[@]:i}"
    break   # the first git owns the line: later words are its arguments
  done
done <<< "$cmd"
exit 0
