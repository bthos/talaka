#!/usr/bin/env bash
# Runs the project test command and extracts a coverage summary.
# Usage: bash .claude/skills/architecture-planning/check-coverage.sh [--expect-red] [feature-path]
# Run from project root.
#
# --expect-red: the tests were written to fail before the build (red-first — a
# bug-fix pass, or any invocation that asks for tests that fail until Cmok
# builds). A red suite is then the expected result: it is logged as "red as
# designed" and exits 0. A green suite exits 1 instead — tests that already pass
# cannot tell the missing behaviour from the built one (issue #40).
#
# With a feature path it appends a *progress* entry to handoff-log.md — the
# PIPELINE.md format for "a verification produced results" (issue #12). It never
# writes the return entry: that is architecture-planning's own, written once,
# addressed to the Coordinator, with Recommend/Why/Blockers. A script that
# returned on the worker's behalf would log a second return for one run, and a
# header addressed to Bagnik would be a worker-to-worker handoff the pipeline's
# routing rule forbids.

set -euo pipefail

EXPECT_RED=0
FEATURE_PATH=""
for arg in "$@"; do
  case "$arg" in
    --expect-red) EXPECT_RED=1 ;;
    -*) echo "Error: unknown option $arg" >&2; exit 2 ;;
    *)  FEATURE_PATH="$arg" ;;
  esac
done
PROJECT_MD="${PROJECT_MD:-${ARTEFACTS_DIR:-.tlk}/PROJECT.md}"

if [ ! -f "$PROJECT_MD" ]; then
  echo "Error: $PROJECT_MD not found. Run from project root." >&2
  exit 1
fi

# Read test command from PROJECT.md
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
TEST_CMD=$(md_field "Test command:" "$PROJECT_MD")

if [ -z "$TEST_CMD" ] || [[ "$TEST_CMD" == *"<"* ]]; then
  echo "Error: Test command not configured in PROJECT.md (still has placeholder)." >&2
  exit 1
fi

echo "Running: $TEST_CMD"
echo "---"

# Run tests and capture output (exit code captured separately so set -e doesn't abort us)
OUTPUT=$(eval "$TEST_CMD" 2>&1) && EXIT_CODE=0 || EXIT_CODE=$?

echo "$OUTPUT"
echo "---"

# Write summary to feature handoff-log if feature path provided
if [ -n "$FEATURE_PATH" ] && [ -d "$FEATURE_PATH" ]; then
  TIMESTAMP=$(date '+%Y-%m-%d %H:%M')     # PIPELINE.md: every header carries the date
  LOG="$FEATURE_PATH/handoff-log.md"
  # The runner's own count lines, nothing else — a stack frame or an assertion
  # dump mentions "error" too, and does not belong in the log. Jest/vitest
  # ("Tests: 3 passed"), node --test / TAP ("# pass 4"), pytest ("== 1 failed,
  # 2 passed in 0.1s =="), mocha ("2 passing"), cargo ("test result: ok. 3 passed").
  SUMMARY=$(printf '%s\n' "$OUTPUT" | tr -d '\r' \
    | grep -E '^[[:space:]]*(Tests?( Suites| Files)?:?[[:space:]]+[0-9]|# (tests|suites|pass|fail|cancelled|skipped|todo) [0-9]|=+ .*[0-9]+ (passed|failed|errors?|skipped)|[0-9]+ (passing|failing|pending)|test result:)' \
    | grep -v FAIL | cut -c1-160 | tail -6 || true)
  {
    echo ""
    echo "## $TIMESTAMP architecture-planning [arch + tests] progress"
    if [ "$EXPECT_RED" -eq 1 ] && [ "$EXIT_CODE" -ne 0 ]; then
      echo "Result: test command ran, exit $EXIT_CODE — suite red as designed (--expect-red)."
    elif [ "$EXPECT_RED" -eq 1 ]; then
      echo "Result: test command ran, exit 0 — suite green, but the tests were meant to fail before the build (--expect-red)."
    elif [ "$EXIT_CODE" -eq 0 ]; then
      echo "Result: test command ran, exit 0 — suite green."
    else
      echo "Result: test command ran, exit $EXIT_CODE — suite red."
    fi
    if [ -n "$SUMMARY" ]; then
      echo "$SUMMARY" | sed 's/^/  /'
    fi
    echo "Artifacts: $FEATURE_PATH/tech-plan.md"
    if [ "$EXPECT_RED" -eq 1 ] && [ "$EXIT_CODE" -ne 0 ]; then
      echo "Next: confirm each red test fails for the missing behaviour, then write the return entry with the Expected red: list."
    elif [ "$EXPECT_RED" -eq 1 ]; then
      echo "Next: make the new tests fail on the current code, then re-run check-coverage.sh --expect-red."
    elif [ "$EXIT_CODE" -eq 0 ]; then
      echo "Next: write the return entry to the Coordinator (arch + tests, done)."
    else
      echo "Next: fix the failures and re-run check-coverage.sh before returning."
    fi
  } >> "$LOG"
  echo "Appended a progress entry to $LOG — the return entry is still yours to write."
fi

if [ "$EXPECT_RED" -eq 1 ]; then
  echo ""
  if [ "$EXIT_CODE" -ne 0 ]; then
    echo "Red as designed (exit $EXIT_CODE). Check every failure before returning: each red test must fail because the"
    echo "behaviour it pins is not built yet — an assertion on the missing result, or an import of the module still to"
    echo "be written. A typo, a broken fixture, or a pre-existing test going red is a real failure: fix it and re-run."
    echo "List the red tests under Expected red: in your return (Recommend: @bagnik, test gate)."
  else
    echo "Suite green, but --expect-red says these tests should fail before the build. Tests that already pass do not"
    echo "catch the missing behaviour — make them fail on the current code, then re-run."
    exit 1
  fi
elif [ $EXIT_CODE -ne 0 ]; then
  echo ""
  echo "Tests failed (exit $EXIT_CODE). Fix them before returning — do not recommend the test gate on a red suite."
  echo "Only if your invocation asked for tests that fail before the build: re-run with --expect-red."
  exit $EXIT_CODE
else
  echo ""
  echo "Tests passed. Write your return entry to the Coordinator (Recommend: @bagnik, test gate)."
fi
