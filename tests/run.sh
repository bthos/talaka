#!/usr/bin/env bash
# Test runner for talaka. Discovers and executes every *.test.sh under
# tests/ (each in its own bash process for isolation) plus the legacy
# memory/tools/test-search-parity.sh smoke test.
#
# Usage:
#   tests/run.sh                 # run everything
#   tests/run.sh memory          # only files whose path matches "memory"
#   tests/run.sh promote rollover
#   tests/run.sh -j 1            # one file at a time, output as it happens
#   tests/run.sh -j 4 memory     # four at a time
#
# By default one file per CPU core runs at a time; each file's output is printed
# whole, in the same order as a serial run.
#
# Exit status is non-zero if any test file fails.

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
KIT_ROOT="$(cd "$TESTS_DIR/.." && pwd)"

if [ -t 1 ]; then
  C_GREEN=$'\033[32m'; C_RED=$'\033[31m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'; C_RESET=$'\033[0m'
else
  C_GREEN=''; C_RED=''; C_BOLD=''; C_DIM=''; C_RESET=''
fi

# -j N, -jN: how many files run at once (default, and a bare -j: one per CPU
# core). Anything else is a filter.
jobs=""
filters=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    -j)  if [[ "${2:-}" =~ ^[0-9]+$ ]]; then jobs=$2; shift
         else jobs=""; fi ;;
    -j*) jobs=${1#-j} ;;
    -*)  echo "run.sh: unknown option: $1" >&2; exit 2 ;;
    *)   filters+=( "$1" ) ;;
  esac
  shift
done
[ -n "$jobs" ] || jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || echo 4)
if ! [[ "$jobs" =~ ^[1-9][0-9]*$ ]]; then
  echo "run.sh: -j takes a number from 1 up (got: $jobs)" >&2; exit 2
fi

# Collect test files (sorted, stable).
mapfile -t all_files < <(find "$TESTS_DIR" -name '*.test.sh' -type f | LC_ALL=C sort)

# Legacy standalone smoke test — run it too.
parity="$KIT_ROOT/memory/tools/test-search-parity.sh"
[ -f "$parity" ] && all_files+=( "$parity" )

# Optional filter args.
files=()
if [ "${#filters[@]}" -gt 0 ]; then
  for f in "${all_files[@]}"; do
    for pat in "${filters[@]}"; do
      case "$f" in *"$pat"*) files+=( "$f" ); break;; esac
    done
  done
else
  files=( "${all_files[@]}" )
fi

if [ "${#files[@]}" -eq 0 ]; then
  echo "No test files matched." >&2
  exit 1
fi

[ "${#files[@]}" -gt 1 ] || jobs=1   # nothing to run beside it: show its output live

files_passed=0
files_failed=0
failed_files=()

printf '%s%stalaka test suite%s  (%d file(s))\n' "$C_BOLD" "" "$C_RESET" "${#files[@]}"
printf '%sbash %s · %s%s\n\n' "$C_DIM" "${BASH_VERSION%%(*}" "$(uname -s 2>/dev/null || echo unknown)" "$C_RESET"

# report FILE STATUS — count one finished file.
report() {
  if [ "$2" -eq 0 ]; then
    files_passed=$((files_passed + 1))
  else
    files_failed=$((files_failed + 1))
    failed_files+=( "${1#"$KIT_ROOT"/}" )
  fi
  echo
}
heading() { printf '%s▸ %s%s\n' "$C_BOLD" "${1#"$KIT_ROOT"/}" "$C_RESET"; }

if [ "$jobs" -le 1 ]; then
  for f in "${files[@]}"; do
    heading "$f"
    rc=0; bash "$f" || rc=$?
    report "$f" "$rc"
  done
else
  # Each file writes to its own log and leaves its status in N.rc when done.
  # Logs are printed whole and in file order, so the output reads like a
  # serial run's.
  LOGS=$(mktemp -d "${TMPDIR:-/tmp}/tlk-run.XXXXXX") || exit 1
  trap 'rm -rf "$LOGS"' EXIT
  trap 'trap - INT TERM; kill $(jobs -p) 2>/dev/null; wait; exit 130' INT TERM

  # A worker takes the next unclaimed file until none is left. Creating the
  # claim under noclobber is atomic, so no file runs twice.
  worker() {
    local n rc cur=""
    trap - EXIT
    trap '[ -z "$cur" ] || kill "$cur" 2>/dev/null; exit 130' INT TERM
    for n in "${!files[@]}"; do
      [ ! -e "$LOGS/$n.claim" ] && ( set -C; : > "$LOGS/$n.claim" ) 2>/dev/null || continue
      rc=0
      bash "${files[$n]}" > "$LOGS/$n.log" 2>&1 < /dev/null & cur=$!
      wait "$cur" || rc=$?
      cur=""
      echo "$rc" > "$LOGS/$n.tmp" && mv "$LOGS/$n.tmp" "$LOGS/$n.rc"
    done
  }
  next=0
  print_finished() {  # print every finished file up to the first still running
    local rc
    while [ -f "$LOGS/$next.rc" ]; do
      read -r rc < "$LOGS/$next.rc"
      heading "${files[$next]}"
      cat "$LOGS/$next.log"
      report "${files[$next]}" "$rc"
      next=$((next + 1))
    done
  }

  for ((w = 0; w < jobs && w < ${#files[@]}; w++)); do worker & done
  while [ -n "$(jobs -rp)" ]; do
    print_finished
    sleep 0.2
  done
  print_finished
  # A file that left no status (its process was killed) must not pass unseen.
  while [ "$next" -lt "${#files[@]}" ]; do
    [ -f "$LOGS/$next.rc" ] || { echo "killed before it finished" >> "$LOGS/$next.log"; echo 1 > "$LOGS/$next.rc"; }
    print_finished
  done
fi

printf '%s════════════════════════════════════════%s\n' "$C_DIM" "$C_RESET"
if [ "$files_failed" -eq 0 ]; then
  printf '%sAll %d test file(s) passed.%s\n' "$C_GREEN" "$files_passed" "$C_RESET"
  exit 0
else
  printf '%s%d file(s) failed:%s\n' "$C_RED" "$files_failed" "$C_RESET"
  for f in "${failed_files[@]}"; do printf '  %s✗ %s%s\n' "$C_RED" "$f" "$C_RESET"; done
  printf '%s%d file(s) passed.%s\n' "$C_GREEN" "$files_passed" "$C_RESET"
  exit 1
fi
